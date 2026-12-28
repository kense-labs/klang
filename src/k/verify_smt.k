// Self-closing Platinum formal verification backend (`k verify`):
// Fuses Rattle-style mathematical specifications (`spec fn`, `forall`/`exists`,
// `old(...)`, `distinct(...)`, slice array theory) with dmoka-style fail-closed
// verification discipline:
//   1. Vacuity / witness check (`K_WITNESS`): contradictory `requires` -> `Vacuous` (fail-closed)
//   2. Planted-mutant able-to-fail check (`K_MUTANT`): tautological `ensures` -> `Weak-Spec` (fail-closed)
//   3. Overflow + bounds + postcondition VC (`K_PROOF`): `SMT-Verified` or `Counterexample`
//   4. Per-VC SHA-256 proof cache under `$K_HOME/verify-cache/`
//   5. Contract freeze & escape-hatch guard (`--freeze` / `--check-freeze`)
//   6. Counterexample -> runnable `.k` repro generation & runtime replay (`--emit-repro` / `--replay`)

import os;
import .strutil;
import .fsutil;
import .sha256;
import .def_store;
import .verify_native;
import .compiler.token;
import .compiler.ast;
import .compiler.builtins;
import .compiler.tc_state;
import .compiler.tc_types;
import .compiler.program;
import .compiler.bce_domain;
import .compiler.bce_terms;
import .compiler.bce;

const VSMT_COMPILER_PROVED: u8 = 0;
const VSMT_SMT_VERIFIED:    u8 = 1;
const VSMT_COUNTEREXAMPLE:  u8 = 2;
const VSMT_UNKNOWN:         u8 = 3;
const VSMT_FAILED:          u8 = 4;
const VSMT_VACUOUS:         u8 = 5;
const VSMT_WEAK_SPEC:       u8 = 6;
const VSMT_BOUNDED_CHECKED: u8 = 7;

const VSMT_SYN_SLICE_BASE: u32 = 0xF0000000;
const VSMT_SYN_LEN_BASE:   u32 = 0xE0000000;
const VSMT_SYN_SOA_BASE:   u32 = 0xD0000000;

struct VsmtOpts {
    timeout_ms:   i64  = 5000,
    json_mode:    bool = false,
    no_cache:     bool = false,
    replay:       bool = false,
    no_mutant:    bool = false,
    bmc_mode:     bool = false,
    bmc_unwind:   i64  = 16,
    cross_check:  bool = false,
    show_stats:   bool = false,
    show_profile: bool = false,
}

struct VsmtBind {
    vid: u32 = NO_ID,
    off: i64 = 0,
    len: i64 = 0,
}

struct VsmtQBind {
    vid:  u32     = NO_ID,
    name: AstSpan = AstSpan {},
    qid:  i64     = 0,
}

// Arena-backed context: recursive translation functions hold zero resizable locals (K §7.8).
root struct VsmtCtx {
    fn_id:            u32              = NO_ID,
    sp_id:            u32              = NO_ID,
    root_fn_id:       u32              = NO_ID,
    root_sp_id:       u32              = NO_ID,
    in_spec:          bool             = false,
    in_old:           bool             = false,
    in_broadcast:     bool             = false,
    has_ovf:          bool             = false,
    has_loop_vc:      bool             = false,
    bv_shadow_locked: bool             = false,
    ok:               bool             = true,
    bv_shadow_mask:   u64              = 0,
    loop_depth:       i32              = 0,
    next_qid:         i64              = 0,
    next_lv:          i64              = 0,
    path_o:           i64              = 0,
    path_l:           i64              = 0,
    res_o:            i64              = 0,
    res_l:            i64              = 0,
    ens_expr_nid:     u32              = NO_ID,
    struct_inv_sval:  i32              = -1,
    cur_inv_off:      u32              = 0,
    cur_inv_len:      u32              = 0,
    cur_dec_nid:      u32              = NO_ID,
    cur_dec_bo:       i64              = 0,
    cur_dec_bl:       i64              = 0,
    cur_for_vid:      u32              = NO_ID,
    cur_for_iao:      i64              = 0,
    cur_for_ial:      i64              = 0,
    cur_sa_mark:      i64              = 0,
    cur_loop_d:       i64              = 0,
    defer_base:       i64              = 0,
    cont_base:        i64              = 0,
    cur_has_break:    bool             = false,
    fn_dec_eo:        i64              = 0,
    fn_dec_el:        i64              = 0,
    active_enum_id:   u32              = NO_ID,
    fail_why:         u8[>..]          = [],
    binds:            VsmtBind[>..]    = [],
    snap_stack:       VsmtBind[>..]    = [],
    defer_stack:      u32[>..]         = [],
    defer_stash:      u32[>..]         = [],
    cont_blk:         u32[>..]         = [],
    cont_idx:         u32[>..]         = [],
    cont_saved_d:     i64[>..]         = [],
    param_ov:         VsmtBind[>..]    = [], // modular call param overrides (vid=1 for slice spi in off, vid=0 for scalar off/len)
    call_old_ov:      VsmtBind[>..]    = [], // pre-call param values for modular call `old(p)`
    call_old_arrs:    VsmtBind[>..]    = [], // pre-call slice arrays for modular call `old(xs[i])`
    call_old_lens:    VsmtBind[>..]    = [], // pre-call container lens for modular call `old(buf.len)`
    call_arg_nids:    u32[>..]         = [], // caller argument AST nodes for modular call `distinct(a, b)`
    local_arr_vids:   u32[>..]         = [], // local fixed-size array VarIds
    local_arr_spis:   i64[>..]         = [], // synthetic slice slot indices for local fixed-size arrays
    local_arr_etys:   u32[>..]         = [], // element TypeIds for local fixed-size arrays
    local_arr_caps:   i64[>..]         = [], // container caps (>0 AK_LIMITED/FIXED, -1 AK_GROW, 0 slice)
    sub_spis:         i64[>..]         = [], // synthetic slice slot indices for sub-slices
    sub_parents:      i64[>..]         = [], // underlying root slice slot for each sub-slice
    sub_boffs:        VsmtBind[>..]    = [], // base offset SMT term for each sub-slice
    sub_slens:        VsmtBind[>..]    = [], // length SMT term for each sub-slice
    param_svals:      i32[>..]         = [], // per-param struct sval index (or -1)
    svals:            VnStructVal[>..] = [],
    sval_foff:        i64[>..]         = [],
    sval_flen:        i64[>..]         = [],
    scope_assumps:    VsmtBind[>..]    = [],
    revealed_fns:     u32[>..]         = [],
    broadcast_fns:    u32[>..]         = [],
    uf_app_fids:      u32[>..]         = [],
    uf_app_args:      VsmtBind[>..]    = [],
    uf_arg_cnt:       u32[>..]         = [],
    uf_arg_o0:        i64[>..]         = [],
    uf_arg_l0:        i64[>..]         = [],
    uf_arg_o1:        i64[>..]         = [],
    uf_arg_l1:        i64[>..]         = [],
    uf_arg_o2:        i64[>..]         = [],
    uf_arg_l2:        i64[>..]         = [],
    qbinds:           VsmtQBind[>..]   = [],
    arm_binds:        VsmtQBind[>..]   = [],
    mod_scratch:      u32[>..]         = [],
    tmp_buf:          u8[>..]          = [],
    ovf_buf:          u8[>..]          = [],
    decls_buf:        u8[>..]          = [],
    bv_decls_buf:     u8[>..]          = [],
    exit_buf:         u8[>..]          = [],
    loop_vc_buf:      u8[>..]          = [],
}

struct VsmtClauseRes {
    name_o:    i64  = 0, name_l: i64 = 0,
    expr_o:    i64  = 0, expr_l: i64 = 0,
    detail_o:  i64  = 0, detail_l: i64 = 0,
    repro_o:   i64  = 0, repro_l: i64 = 0,
    line:      u32  = 0,
    status:    u8   = VSMT_UNKNOWN,
    cached:    bool = false,
    replay_st: i8   = 0, // 0=not run, 1=reproduced abort, -1=did not abort
}

struct VsmtProfEntry {
    fn_id:      u32  = NO_ID,
    line:       u32  = 0,
    tier:       u8   = VSMT_UNKNOWN,
    cached:     bool = false,
    elapsed_us: i64  = 0,
    cubes:      i64  = 0,
    vars:       i64  = 0,
    fm_rows:    i64  = 0,
    quants:     i64  = 0,
}

var g_vsmt_cur_solver: u8[>..] = [];
var g_vsmt_cur_tmo:    i64     = 5000;
var g_vsmt_ver_solver: u8[>..] = [];
var g_vsmt_ver_str:    u8[>..] = [];

fn vsmt_solver_version(solver_path: const u8[:], out: u8[>..]&) {
    out.clear();
    if solver_path.len == 0 || sh_bytes_eq(solver_path, "builtin") {
        out.append("builtin");
        return;
    }
    if sh_bytes_eq(g_vsmt_ver_solver[..], solver_path) && g_vsmt_ver_str.len > 0 {
        out.append(g_vsmt_ver_str[..]);
        return;
    }
    var argv_nul: u8[>..] = [];
    argv_nul.append(solver_path); argv_nul.push(0);
    argv_nul.append("--version"); argv_nul.push(0);
    var vout: u8[>..] = [];
    let _, rflags = fs_run_proc_capture(argv_nul[..], 5000, 1024, vout);
    if (rflags & 1) != 0 && (rflags & 2) == 0 && vout.len > 0 {
        var end = sh_find_byte(vout[..], 0, '\n');
        if end < 0 { end = vout.len; }
        if end > 0 && vout[end - 1] == '\r' { end -= 1; }
        if end > 0 {
            g_vsmt_ver_solver.clear();
            g_vsmt_ver_solver.append(solver_path);
            g_vsmt_ver_str.clear();
            g_vsmt_ver_str.append(vout[0..end]);
            out.append(g_vsmt_ver_str[..]);
            return;
        }
    }
    out.append("unknown");
}

fn vsmt_find_solver(requested: const u8[:], out_path: u8[>..]&) -> bool {
    out_path.clear();
    let req = if requested.len > 0 { requested } else { "z3" };
    var has_sep = false;
    var i: i64 = 0;
    while i < req.len {
        if fs_is_sep(req[i]) { has_sep = true; break; }
        i += 1;
    }
    if has_sep {
        if file_exists(req) {
            out_path.append(req);
            return true;
        }
        return false;
    }
    if fs_find_on_path(req, out_path) { return true; }
    if sh_bytes_eq(req, "z3") {
        if file_exists("/opt/homebrew/bin/z3") { out_path.append("/opt/homebrew/bin/z3"); return true; }
        if file_exists("/usr/local/bin/z3") { out_path.append("/usr/local/bin/z3"); return true; }
        if file_exists("/usr/bin/z3") { out_path.append("/usr/bin/z3"); return true; }
    }
    return false;
}

fn vsmt_int_lo_str(storage: i8) -> const u8[:] {
    if storage == IS_I8 { return "(- 128)"; }
    if storage == IS_I16 { return "(- 32768)"; }
    if storage == IS_I32 { return "(- 2147483648)"; }
    if storage == IS_I64 { return "(- 9223372036854775808)"; }
    if storage == IS_U8 || storage == IS_U16 || storage == IS_U32 || storage == IS_U64 || storage == IS_MATH_NAT { return "0"; }
    return "";
}

fn vsmt_int_hi_str(storage: i8) -> const u8[:] {
    if storage == IS_I8 { return "127"; }
    if storage == IS_I16 { return "32767"; }
    if storage == IS_I32 { return "2147483647"; }
    if storage == IS_I64 { return "9223372036854775807"; }
    if storage == IS_U8 { return "255"; }
    if storage == IS_U16 { return "65535"; }
    if storage == IS_U32 { return "4294967295"; }
    if storage == IS_U64 { return "18446744073709551615"; }
    return "";
}

fn vsmt_is_signed_storage(st: i8) -> bool {
    return st == IS_I8 || st == IS_I16 || st == IS_I32 || st == IS_I64;
}

fn vsmt_set_fail(ctx: VsmtCtx&, msg: const u8[:]) {
    if ctx.ok {
        ctx.ok = false;
        ctx.fail_why.clear();
        ctx.fail_why.append(msg);
    }
}

fn vsmt_append_slice(buf: u8[>..]&, off: i64, len: i64) {
    var i: i64 = 0;
    while i < len {
        buf.push(buf[off + i]);
        i += 1;
    }
}

fn vsmt_in_spec_fn(ctx: const VsmtCtx&) -> bool {
    if ctx.fn_id == NO_ID || ctx.fn_id >= g_ast_fns.len { return false; }
    let f = g_ast_fns[ctx.fn_id as i64];
    return (f.flags & FNF_SPEC) != 0 && (f.flags2 & FNF2_PROOF) == 0;
}

fn vsmt_ovf_begin(ctx: VsmtCtx&) {
    if ctx.has_ovf { ctx.ovf_buf.push(' '); }
    if ctx.path_l > 0 {
        ctx.ovf_buf.append("(=> ");
        ctx.ovf_buf.append(ctx.tmp_buf[ctx.path_o..(ctx.path_o + ctx.path_l)]);
        ctx.ovf_buf.push(' ');
    }
}

fn vsmt_ovf_end(ctx: VsmtCtx&) {
    if ctx.path_l > 0 { ctx.ovf_buf.push(')'); }
    ctx.has_ovf = true;
}

fn vsmt_add_range_ovf(ctx: VsmtCtx&, tid: u32, eo: i64, el: i64) {
    let utid = vn_unwrap_ref(tid);
    if !ctx.ok || ctx.in_spec || vsmt_in_spec_fn(ctx) || utid == NO_ID || utid >= g_ast_types.len { return; }
    let t = g_ast_types[utid as i64];
    if t.kind != TY_INT { return; }
    if t.storage == IS_MATH_INT { return; }
    if t.storage == IS_MATH_NAT {
        vsmt_ovf_begin(ctx);
        ctx.ovf_buf.append("(<= 0 ");
        ctx.ovf_buf.append(ctx.tmp_buf[eo..(eo + el)]);
        ctx.ovf_buf.push(')');
        vsmt_ovf_end(ctx);
        return;
    }
    let lo = vsmt_int_lo_str(t.storage);
    let hi = vsmt_int_hi_str(t.storage);
    if lo.len == 0 || hi.len == 0 { return; }
    vsmt_ovf_begin(ctx);
    ctx.ovf_buf.append("(and (<= ");
    ctx.ovf_buf.append(lo);
    ctx.ovf_buf.push(' ');
    ctx.ovf_buf.append(ctx.tmp_buf[eo..(eo + el)]);
    ctx.ovf_buf.append(") (<= ");
    ctx.ovf_buf.append(ctx.tmp_buf[eo..(eo + el)]);
    ctx.ovf_buf.push(' ');
    ctx.ovf_buf.append(hi);
    ctx.ovf_buf.append("))");
    vsmt_ovf_end(ctx);
}

fn vsmt_add_div_ovf(ctx: VsmtCtx&, tid: u32, lo_o: i64, lo_l: i64, ro_o: i64, ro_l: i64) {
    if !ctx.ok || ctx.in_spec || vsmt_in_spec_fn(ctx) { return; }
    vsmt_ovf_begin(ctx);
    ctx.ovf_buf.append("(not (= ");
    ctx.ovf_buf.append(ctx.tmp_buf[ro_o..(ro_o + ro_l)]);
    ctx.ovf_buf.append(" 0))");
    vsmt_ovf_end(ctx);
    if tid != NO_ID && tid < g_ast_types.len && g_ast_types[tid as i64].kind == TY_INT &&
       vsmt_is_signed_storage(g_ast_types[tid as i64].storage) {
        let min_s = vsmt_int_lo_str(g_ast_types[tid as i64].storage);
        if min_s.len > 0 {
            vsmt_ovf_begin(ctx);
            ctx.ovf_buf.append("(not (and (= ");
            ctx.ovf_buf.append(ctx.tmp_buf[lo_o..(lo_o + lo_l)]);
            ctx.ovf_buf.push(' ');
            ctx.ovf_buf.append(min_s);
            ctx.ovf_buf.append(") (= ");
            ctx.ovf_buf.append(ctx.tmp_buf[ro_o..(ro_o + ro_l)]);
            ctx.ovf_buf.append(" (- 1))))");
            vsmt_ovf_end(ctx);
        }
    }
}

fn vsmt_add_bounds_ovf(ctx: VsmtCtx&, pi: i64, io: i64, il: i64) {
    if !ctx.ok || ctx.in_spec || vsmt_in_spec_fn(ctx) { return; }
    let lo, ll = vsmt_get_slice_len(ctx, pi);
    vsmt_ovf_begin(ctx);
    ctx.ovf_buf.append("(and (<= 0 ");
    ctx.ovf_buf.append(ctx.tmp_buf[io..(io + il)]);
    ctx.ovf_buf.append(") (< ");
    ctx.ovf_buf.append(ctx.tmp_buf[io..(io + il)]);
    ctx.ovf_buf.push(' ');
    ctx.ovf_buf.append(ctx.tmp_buf[lo..(lo + ll)]);
    ctx.ovf_buf.append("))");
    vsmt_ovf_end(ctx);
}

fn vsmt_add_cond_ovf(ctx: VsmtCtx&, co: i64, cl: i64) {
    if !ctx.ok || ctx.in_spec || vsmt_in_spec_fn(ctx) || cl <= 0 { return; }
    vsmt_ovf_begin(ctx);
    ctx.ovf_buf.append(ctx.tmp_buf[co..(co + cl)]);
    vsmt_ovf_end(ctx);
}

fn vsmt_add_scope_fact(ctx: VsmtCtx&, fo: i64, fl: i64) {
    if !ctx.ok || fl <= 0 { return; }
    if ctx.path_l > 0 {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(=> ");
        vsmt_append_slice(ctx.tmp_buf, ctx.path_o, ctx.path_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, fo, fl);
        ctx.tmp_buf.push(')');
        ctx.scope_assumps.push(VsmtBind { vid: 0, off: off, len: ctx.tmp_buf.len - off });
        let _, _ = vsmt_push_path(ctx, fo, fl, false);
    } else {
        ctx.scope_assumps.push(VsmtBind { vid: 0, off: fo, len: fl });
        ctx.path_o = fo;
        ctx.path_l = fl;
    }
}

fn vsmt_is_revealed(ctx: const VsmtCtx&, fid: u32) -> bool {
    var ri: i64 = 0;
    while ri < ctx.revealed_fns.len {
        if ctx.revealed_fns[ri] == fid { return true; }
        ri += 1;
    }
    return false;
}

fn vsmt_emit_reveal_eq(ctx: VsmtCtx&, fid: u32, args_o: i64, args_l: i64) {
    let eq_o = ctx.tmp_buf.len;
    if args_l == 0 {
        ctx.tmp_buf.append("(= spec_uf_");
        sh_append_i64(ctx.tmp_buf, fid);
        ctx.tmp_buf.append(" spec_");
        sh_append_i64(ctx.tmp_buf, fid);
        ctx.tmp_buf.push(')');
    } else {
        ctx.tmp_buf.append("(= (spec_uf_");
        sh_append_i64(ctx.tmp_buf, fid);
        vsmt_append_slice(ctx.tmp_buf, args_o, args_l);
        ctx.tmp_buf.append(") (spec_");
        sh_append_i64(ctx.tmp_buf, fid);
        vsmt_append_slice(ctx.tmp_buf, args_o, args_l);
        ctx.tmp_buf.append("))");
    }
    vsmt_add_scope_fact(ctx, eq_o, ctx.tmp_buf.len - eq_o);
}

fn vsmt_reveal_fn(ctx: VsmtCtx&, rfid: u32) {
    if !vsmt_is_revealed(ctx, rfid) {
        ctx.revealed_fns.push(rfid);
    }
    let ulim = ctx.uf_app_fids.len;
    var ui: i64 = 0;
    while ui < ulim {
        if ctx.uf_app_fids[ui] == rfid {
            let ua = ctx.uf_app_args[ui];
            vsmt_emit_reveal_eq(ctx, rfid, ua.off, ua.len);
        }
        ui += 1;
    }
}

fn vsmt_int_bit_width(tid: u32) -> i64 {
    if tid == NO_ID || tid >= g_ast_types.len { return 64; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_INT { return 64; }
    if t.storage == IS_I8 || t.storage == IS_U8 { return 8; }
    if t.storage == IS_I16 || t.storage == IS_U16 { return 16; }
    if t.storage == IS_I32 || t.storage == IS_U32 { return 32; }
    return 64;
}

fn vsmt_is_unsigned_bv_type(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let t = g_ast_types[tid as i64];
    if t.kind != TY_INT { return false; }
    return t.storage == IS_U8 || t.storage == IS_U16 || t.storage == IS_U32 || t.storage == IS_U64;
}

pure fn vsmt_bv_parse_param_idx(s: const u8[:]) -> i32
    ensures in_range: result >= -1 && result < 64
{
    if s.len < 3 || s[0] != 'p' || s[1] != '_' { return -1; }
    if s.len > 3 && s[2] == '0' { return -1; }
    var acc: i32 = 0;
    var i:   i64 = 2;
    while i < s.len
        invariant 2 <= i && i <= s.len && acc >= 0 && acc < 64
    {
        let ch = s[i];
        if ch < '0' || ch > '9' { return -1; }
        let d = (ch - '0') as i32;
        if acc > 6 || (acc == 6 && d >= 4) { return -1; }
        acc = acc * 10 + d;
        i += 1;
    }
    return acc;
}

pure fn vsmt_bv_parse_u64_lit(s: const u8[:], width: i64) -> bool, u64
    requires width == 8 || width == 16 || width == 32 || width == 64
{
    if s.len == 0 || s.len > 20 { return false, 0; }
    if s.len > 1 && s[0] == '0' { return false, 0; }
    let limit = vn_bv_mask(width as u8);
    var acc: u64 = 0;
    var i:   i64 = 0;
    while i < s.len
        invariant 0 <= i && i <= s.len && acc <= limit
    {
        let ch = s[i];
        if ch < '0' || ch > '9' { return false, 0; }
        let d = (ch - '0') as u64;
        if acc > (limit - d) / 10 { return false, 0; }
        acc = acc * 10 + d;
        i += 1;
    }
    return true, acc;
}

fn vsmt_emit_unsigned_bv_arg(ctx: VsmtCtx&, width: i64, off: i64, len: i64) {
    if (width == 8 || width == 16 || width == 32 || width == 64) &&
       off >= 0 && len > 0 && off + len <= ctx.tmp_buf.len {
        let pidx_i = vsmt_bv_parse_param_idx(ctx.tmp_buf[off..(off + len)]);
        if pidx_i >= 0 && ctx.root_sp_id != NO_ID && ctx.root_sp_id < g_tc_specs.len {
            let pidx = pidx_i as u32;
            let rsp = g_tc_specs[ctx.root_sp_id as i64];
            if pidx < rsp.params_len {
                let pv = g_tc_var_ids[(rsp.params_off + pidx) as i64];
                let pt = g_tc_vars[pv as i64].type_id;
                if vsmt_is_unsigned_bv_type(pt) && vsmt_int_bit_width(pt) == width {
                    let bit = (1 as u64) << pidx;
                    if (ctx.bv_shadow_mask & bit) != 0 {
                        ctx.tmp_buf.append("k_bv_p_");
                        sh_append_i64(ctx.tmp_buf, pidx);
                        return;
                    }
                    if !ctx.bv_shadow_locked {
                        ctx.bv_shadow_mask = ctx.bv_shadow_mask | bit;
                        ctx.bv_decls_buf.append("(declare-const k_bv_p_");
                        sh_append_i64(ctx.bv_decls_buf, pidx);
                        ctx.bv_decls_buf.append(" (_ BitVec ");
                        sh_append_i64(ctx.bv_decls_buf, width);
                        ctx.bv_decls_buf.append("))\n(assert (= p_");
                        sh_append_i64(ctx.bv_decls_buf, pidx);
                        ctx.bv_decls_buf.append(" (bv2int k_bv_p_");
                        sh_append_i64(ctx.bv_decls_buf, pidx);
                        ctx.bv_decls_buf.append(")))\n");
                        ctx.tmp_buf.append("k_bv_p_");
                        sh_append_i64(ctx.tmp_buf, pidx);
                        return;
                    }
                }
            }
        }
        let ok_l, lit_v = vsmt_bv_parse_u64_lit(ctx.tmp_buf[off..(off + len)], width);
        if ok_l {
            ctx.tmp_buf.append("(_ bv");
            sh_append_u64(ctx.tmp_buf, lit_v);
            ctx.tmp_buf.push(' ');
            sh_append_i64(ctx.tmp_buf, width);
            ctx.tmp_buf.push(')');
            return;
        }
    }
    ctx.tmp_buf.append("((_ int2bv ");
    sh_append_i64(ctx.tmp_buf, width);
    ctx.tmp_buf.append(") ");
    vsmt_append_slice(ctx.tmp_buf, off, len);
    ctx.tmp_buf.push(')');
}

fn vsmt_emit_unsigned_bv_bin(ctx: VsmtCtx&, op: const u8[:], width: i64,
                             lo: i64, ll: i64, ro: i64, rl: i64) -> i64 {
    // A wrapped bvshl alone cannot establish that no high bits were discarded.
    if op == "bvshl" && !ctx.in_spec {
        let guard_off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(<= ");
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.append(" (bv2int (bvlshr (bvnot (_ bv0 ");
        sh_append_i64(ctx.tmp_buf, width);
        ctx.tmp_buf.append(")) ");
        vsmt_emit_unsigned_bv_arg(ctx, width, ro, rl);
        ctx.tmp_buf.append(")))");
        vsmt_add_cond_ovf(ctx, guard_off, ctx.tmp_buf.len - guard_off);
    }
    let off = ctx.tmp_buf.len;
    ctx.tmp_buf.append("(bv2int (");
    ctx.tmp_buf.append(op);
    ctx.tmp_buf.push(' ');
    vsmt_emit_unsigned_bv_arg(ctx, width, lo, ll);
    ctx.tmp_buf.push(' ');
    vsmt_emit_unsigned_bv_arg(ctx, width, ro, rl);
    ctx.tmp_buf.append("))");
    return off;
}

fn vsmt_ast_const_i64(nid: u32) -> bool, i64 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false, 0; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_INTLIT && (n.flags & NF_FLAG0) == 0 { return true, g_ast_i64s[n.a as i64]; }
    if n.kind == NK_UNARY && n.op == TK_MINUS && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_INTLIT {
        return true, -g_ast_i64s[g_ast_nodes[n.a as i64].a as i64];
    }
    return false, 0;
}

fn vsmt_slice_root_slot(ctx: const VsmtCtx&, spi: i64) -> i64 {
    var i: i64 = 0;
    while i < ctx.sub_spis.len {
        if ctx.sub_spis[i] == spi { return ctx.sub_parents[i]; }
        i += 1;
    }
    return spi;
}

fn vsmt_find_sub_idx(ctx: const VsmtCtx&, spi: i64) -> i64 {
    var i: i64 = 0;
    while i < ctx.sub_spis.len {
        if ctx.sub_spis[i] == spi { return i; }
        i += 1;
    }
    return -1;
}

fn vsmt_slice_eff_idx(ctx: VsmtCtx&, spi: i64, io: i64, il: i64) -> i64, i64 {
    let si = vsmt_find_sub_idx(ctx, spi);
    if si >= 0 && ctx.sub_boffs[si].len > 0 {
        let bo = ctx.sub_boffs[si].off;
        let bl = ctx.sub_boffs[si].len;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(+ ");
        vsmt_append_slice(ctx.tmp_buf, bo, bl);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, io, il);
        ctx.tmp_buf.push(')');
        return off, ctx.tmp_buf.len - off;
    }
    return io, il;
}

fn vsmt_get_slice_arr(ctx: VsmtCtx&, spi0: i64) -> i64, i64 {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    if ctx.in_old {
        if spi >= 0 && spi < ctx.call_old_arrs.len && ctx.call_old_arrs[spi].len > 0 {
            return ctx.call_old_arrs[spi].off, ctx.call_old_arrs[spi].len;
        }
    } else {
        let ok_b, bo, bl = vsmt_lookup_var(ctx, VSMT_SYN_SLICE_BASE | (spi as u32));
        if ok_b { return bo, bl; }
    }
    let off = ctx.tmp_buf.len;
    ctx.tmp_buf.append("p_");
    sh_append_i64(ctx.tmp_buf, spi);
    ctx.tmp_buf.append("_arr");
    return off, ctx.tmp_buf.len - off;
}

fn vsmt_set_slice_arr(ctx: VsmtCtx&, spi0: i64, off: i64, len: i64) {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    vsmt_bind_var(ctx, VSMT_SYN_SLICE_BASE | (spi as u32), off, len);
}

fn vsmt_get_slice_len(ctx: VsmtCtx&, spi0: i64) -> i64, i64 {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    if spi == spi0 {
        if ctx.in_old {
            if spi >= 0 && spi < ctx.call_old_lens.len && ctx.call_old_lens[spi].len > 0 {
                return ctx.call_old_lens[spi].off, ctx.call_old_lens[spi].len;
            }
        } else {
            let ok_l, lo, ll = vsmt_lookup_var(ctx, VSMT_SYN_LEN_BASE | (spi as u32));
            if ok_l { return lo, ll; }
        }
    }
    let off = ctx.tmp_buf.len;
    ctx.tmp_buf.append("p_");
    sh_append_i64(ctx.tmp_buf, spi0);
    ctx.tmp_buf.append("_len");
    return off, ctx.tmp_buf.len - off;
}

fn vsmt_set_slice_len(ctx: VsmtCtx&, spi0: i64, off: i64, len: i64) {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    vsmt_bind_var(ctx, VSMT_SYN_LEN_BASE | (spi as u32), off, len);
}

fn vsmt_slice_cap(ctx: const VsmtCtx&, spi0: i64) -> i64 {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    if spi < 0 { return 0; }
    var li: i64 = 0;
    while li < ctx.local_arr_spis.len {
        if ctx.local_arr_spis[li] == spi { return ctx.local_arr_caps[li]; }
        li += 1;
    }
    let rfn = if ctx.root_fn_id != NO_ID { ctx.root_fn_id } else { ctx.fn_id };
    let rsp = if ctx.root_sp_id != NO_ID { ctx.root_sp_id } else { ctx.sp_id };
    return vn_arr_cap(vsmt_param_type_id(rfn, rsp, spi as u32));
}

fn vsmt_soa_vid(slot: i64, fpos: u32) -> u32 {
    return VSMT_SYN_SOA_BASE | (((slot as u32) << 4) | (fpos & 15));
}

fn vsmt_get_soa_arr(ctx: VsmtCtx&, spi0: i64, fpos: u32) -> i64, i64 {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    if !ctx.in_old {
        let ok_b, bo, bl = vsmt_lookup_var(ctx, vsmt_soa_vid(spi, fpos));
        if ok_b { return bo, bl; }
    }
    let off = ctx.tmp_buf.len;
    ctx.tmp_buf.append("p_");
    sh_append_i64(ctx.tmp_buf, spi);
    ctx.tmp_buf.append("_f");
    sh_append_i64(ctx.tmp_buf, fpos);
    ctx.tmp_buf.append("_arr");
    return off, ctx.tmp_buf.len - off;
}

fn vsmt_set_soa_arr(ctx: VsmtCtx&, spi0: i64, fpos: u32, off: i64, len: i64) {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    vsmt_bind_var(ctx, vsmt_soa_vid(spi, fpos), off, len);
}

recursive fn vsmt_read_soa_elem(ctx: VsmtCtx&, spi: i64, st_id: u32, eio: i64, eil: i64) -> i64, i64 {
    let st = g_ast_structs[st_id as i64];
    var fo_arr: i64[8] = [0; 8];
    var fl_arr: i64[8] = [0; 8];
    var fpos:   u32    = 0;
    var fi:     u32    = 0;
    while fi < st.fields_len && fpos < 8 {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad {
            let ao, al = vsmt_get_soa_arr(ctx, spi, fpos);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(select ");
            vsmt_append_slice(ctx.tmp_buf, ao, al);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, eio, eil);
            ctx.tmp_buf.push(')');
            fo_arr[fpos as i64] = off;
            fl_arr[fpos as i64] = ctx.tmp_buf.len - off;
            fpos += 1;
        }
        fi += 1;
    }
    let f_off = ctx.sval_foff.len as u32;
    fi = 0;
    while fi < fpos { ctx.sval_foff.push(fo_arr[fi as i64]); ctx.sval_flen.push(fl_arr[fi as i64]); fi += 1; }
    let so, sl = vsmt_mk_struct_val(ctx, st_id, f_off, fpos);
    if !ctx.in_spec && !vsmt_in_spec_fn(ctx) && st.invs_len > 0 {
        let _ = vsmt_emit_struct_invs(ctx, st_id, so, 2);
    }
    return so, sl;
}

fn vsmt_write_soa_elem(ctx: VsmtCtx&, spi: i64, st_id: u32, eio: i64, eil: i64, so: i64) -> bool {
    if so >= 0 {
        vsmt_set_fail(ctx, "struct slice element write requires scalar struct value");
        return false;
    }
    if !vsmt_emit_struct_invs(ctx, st_id, so, 1) { return false; }
    let sv = ctx.svals[((-so) - 1) as i64];
    let st = g_ast_structs[st_id as i64];
    var fpos: u32 = 0;
    var fi:   u32 = 0;
    while fi < st.fields_len && fpos < sv.f_len {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad {
            let fo = ctx.sval_foff[(sv.f_off + fpos) as i64];
            let flen = ctx.sval_flen[(sv.f_off + fpos) as i64];
            if g_ast_types[fl.type_id as i64].kind == TY_INT { vsmt_add_range_ovf(ctx, fl.type_id, fo, flen); }
            let ao, al = vsmt_get_soa_arr(ctx, spi, fpos);
            let soff = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(store ");
            vsmt_append_slice(ctx.tmp_buf, ao, al);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, eio, eil);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, fo, flen);
            ctx.tmp_buf.push(')');
            vsmt_set_soa_arr(ctx, spi, fpos, soff, ctx.tmp_buf.len - soff);
            fpos += 1;
        }
        fi += 1;
    }
    return true;
}

fn vsmt_slice_elem_ty(ctx: const VsmtCtx&, spi0: i64) -> u32 {
    let spi = vsmt_slice_root_slot(ctx, spi0);
    if spi < 0 { return NO_ID; }
    var li: i64 = 0;
    while li < ctx.local_arr_spis.len {
        if ctx.local_arr_spis[li] == spi { return ctx.local_arr_etys[li]; }
        li += 1;
    }
    let rfn = if ctx.root_fn_id != NO_ID { ctx.root_fn_id } else { ctx.fn_id };
    let rsp = if ctx.root_sp_id != NO_ID { ctx.root_sp_id } else { ctx.sp_id };
    let pt = vsmt_param_type_id(rfn, rsp, spi as u32);
    let ok_a, et, _ = vn_is_array_like(pt);
    if ok_a { return et; }
    return NO_ID;
}

recursive fn vsmt_mk_fresh_ty(ctx: VsmtCtx&, tid: u32) -> bool, i64, i64 {
    let ok_o, sub_t = vn_is_opt_ref(tid);
    if ok_o {
        let id_s = ctx.next_lv;
        ctx.next_lv += 1;
        let soff = ctx.tmp_buf.len;
        ctx.tmp_buf.append("lv_");
        sh_append_i64(ctx.tmp_buf, id_s);
        let slen = ctx.tmp_buf.len - soff;
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id_s);
        ctx.decls_buf.append(" Bool)\n");
        let ok_v, vo, vl = vsmt_mk_fresh_ty(ctx, sub_t);
        if !ok_v { return false, 0, 0; }
        let f_off = ctx.sval_foff.len as u32;
        ctx.sval_foff.push(soff); ctx.sval_flen.push(slen);
        ctx.sval_foff.push(vo);   ctx.sval_flen.push(vl);
        let so, sl = vsmt_mk_struct_val(ctx, VN_OPT_TAG_BASE | (sub_t & 0x0FFFFFFF), f_off, 2);
        return true, so, sl;
    }
    let utid = vn_unwrap_ref(tid);
    if utid == NO_ID || utid >= g_ast_types.len { return false, 0, 0; }
    let tk = g_ast_types[utid as i64].kind;
    if tk == TY_SPEC_SEQ {
        let id_a = ctx.next_lv; ctx.next_lv += 1;
        let id_l = ctx.next_lv; ctx.next_lv += 1;
        let ao = ctx.tmp_buf.len; ctx.tmp_buf.append("lv_"); sh_append_i64(ctx.tmp_buf, id_a); let al = ctx.tmp_buf.len - ao;
        let lo = ctx.tmp_buf.len; ctx.tmp_buf.append("lv_"); sh_append_i64(ctx.tmp_buf, id_l); let ll = ctx.tmp_buf.len - lo;
        ctx.decls_buf.append("(declare-const lv_"); sh_append_i64(ctx.decls_buf, id_a); ctx.decls_buf.append(" (Array Int Int))\n");
        ctx.decls_buf.append("(declare-const lv_"); sh_append_i64(ctx.decls_buf, id_l); ctx.decls_buf.append(" Int)\n(assert (<= 0 lv_");
        sh_append_i64(ctx.decls_buf, id_l); ctx.decls_buf.append("))\n");
        let f_off = ctx.sval_foff.len as u32;
        ctx.sval_foff.push(ao); ctx.sval_flen.push(al);
        ctx.sval_foff.push(lo); ctx.sval_flen.push(ll);
        let so, sl = vsmt_mk_struct_val(ctx, VN_SEQ_TAG_BASE, f_off, 2);
        return true, so, sl;
    }
    if tk == TY_SPEC_MAP {
        let id_d = ctx.next_lv; ctx.next_lv += 1;
        let id_v = ctx.next_lv; ctx.next_lv += 1;
        let d_o = ctx.tmp_buf.len; ctx.tmp_buf.append("lv_"); sh_append_i64(ctx.tmp_buf, id_d); let d_l = ctx.tmp_buf.len - d_o;
        let v_o = ctx.tmp_buf.len; ctx.tmp_buf.append("lv_"); sh_append_i64(ctx.tmp_buf, id_v); let v_l = ctx.tmp_buf.len - v_o;
        ctx.decls_buf.append("(declare-const lv_"); sh_append_i64(ctx.decls_buf, id_d); ctx.decls_buf.append(" (Array Int Bool))\n");
        ctx.decls_buf.append("(declare-const lv_"); sh_append_i64(ctx.decls_buf, id_v); ctx.decls_buf.append(" (Array Int Int))\n");
        let f_off = ctx.sval_foff.len as u32;
        ctx.sval_foff.push(d_o); ctx.sval_flen.push(d_l);
        ctx.sval_foff.push(v_o); ctx.sval_flen.push(v_l);
        let so, sl = vsmt_mk_struct_val(ctx, VN_MAP_TAG_BASE, f_off, 2);
        return true, so, sl;
    }
    let ok_fa, fa_et, fa_sz = vn_fixed_arr_info(utid);
    if ok_fa {
        let id = ctx.next_lv;
        ctx.next_lv += 1;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("lv_");
        sh_append_i64(ctx.tmp_buf, id);
        let len = ctx.tmp_buf.len - off;
        let etk = g_ast_types[fa_et as i64].kind;
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(if etk == TY_BOOL { " (Array Int Bool))\n" } else { " (Array Int Int))\n" });
        if etk == TY_INT {
            let elo = vsmt_int_lo_str(g_ast_types[fa_et as i64].storage);
            let ehi = vsmt_int_hi_str(g_ast_types[fa_et as i64].storage);
            if elo.len > 0 && ehi.len > 0 {
                ctx.decls_buf.append("(assert (forall ((__e Int)) (=> (and (<= 0 __e) (< __e ");
                sh_append_i64(ctx.decls_buf, fa_sz);
                ctx.decls_buf.append(")) (and (<= ");
                ctx.decls_buf.append(elo);
                ctx.decls_buf.append(" (select lv_");
                sh_append_i64(ctx.decls_buf, id);
                ctx.decls_buf.append(" __e)) (<= (select lv_");
                sh_append_i64(ctx.decls_buf, id);
                ctx.decls_buf.append(" __e) ");
                ctx.decls_buf.append(ehi);
                ctx.decls_buf.append(")))))\n");
            }
        }
        return true, off, len;
    }
    let ok_st, st_id = vn_is_scalar_struct(utid);
    if ok_st {
        let st = g_ast_structs[st_id as i64];
        var fo_arr: i64[8] = [0; 8];
        var fl_arr: i64[8] = [0; 8];
        var f_len:  u32    = 0;
        var fi:     u32    = 0;
        while fi < st.fields_len && f_len < 8 {
            let fl = g_ast_fields[(st.fields_off + fi) as i64];
            if !fl.is_pad {
                let ok_f, fo, flen = vsmt_mk_fresh_ty(ctx, fl.type_id);
                if !ok_f { return false, 0, 0; }
                fo_arr[f_len as i64] = fo;
                fl_arr[f_len as i64] = flen;
                f_len += 1;
            }
            fi += 1;
        }
        let f_off = ctx.sval_foff.len as u32;
        fi = 0;
        while fi < f_len {
            ctx.sval_foff.push(fo_arr[fi as i64]);
            ctx.sval_flen.push(fl_arr[fi as i64]);
            fi += 1;
        }
        let so, sl = vsmt_mk_struct_val(ctx, st_id, f_off, f_len);
        return true, so, sl;
    }
    let ok_adt, adt_en = vn_is_scalar_adt_enum(utid);
    if ok_adt {
        let en = g_ast_enums[adt_en as i64];
        let id_t = ctx.next_lv;
        ctx.next_lv += 1;
        let toff = ctx.tmp_buf.len;
        ctx.tmp_buf.append("lv_");
        sh_append_i64(ctx.tmp_buf, id_t);
        let tlen = ctx.tmp_buf.len - toff;
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id_t);
        ctx.decls_buf.append(" Int)\n(assert (and (<= 0 lv_");
        sh_append_i64(ctx.decls_buf, id_t);
        ctx.decls_buf.append(") (<= lv_");
        sh_append_i64(ctx.decls_buf, id_t);
        ctx.decls_buf.push(' ');
        sh_append_i64(ctx.decls_buf, (en.vars_len as i64) - 1);
        ctx.decls_buf.append(")))\n");
        var fo_arr: i64[16] = [0; 16];
        var fl_arr: i64[16] = [0; 16];
        fo_arr[0] = toff;
        fl_arr[0] = tlen;
        var f_len: u32 = 1;
        var vi:    u32 = 0;
        while vi < en.vars_len && f_len < 16 {
            let vd = g_ast_variants[(en.vars_off + vi) as i64];
            if vd.has_payload {
                var fi: u32 = 0;
                while fi < vd.fields_len && f_len < 16 {
                    let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                    if !fl.is_pad {
                        let ok_f, fo, flen = vsmt_mk_fresh_ty(ctx, fl.type_id);
                        if !ok_f { return false, 0, 0; }
                        fo_arr[f_len as i64] = fo;
                        fl_arr[f_len as i64] = flen;
                        f_len += 1;
                    }
                    fi += 1;
                }
            }
            vi += 1;
        }
        let f_off = ctx.sval_foff.len as u32;
        var ci_a: u32 = 0;
        while ci_a < f_len {
            ctx.sval_foff.push(fo_arr[ci_a as i64]);
            ctx.sval_flen.push(fl_arr[ci_a as i64]);
            ci_a += 1;
        }
        let so, sl = vsmt_mk_struct_val(ctx, VN_ADT_TAG_BASE | adt_en, f_off, f_len);
        return true, so, sl;
    }
    let id = ctx.next_lv;
    ctx.next_lv += 1;
    let off = ctx.tmp_buf.len;
    ctx.tmp_buf.append("lv_");
    sh_append_i64(ctx.tmp_buf, id);
    let len = ctx.tmp_buf.len - off;
    if tk == TY_INT {
        let st_i = g_ast_types[utid as i64].storage;
        let lo = vsmt_int_lo_str(st_i);
        let hi = vsmt_int_hi_str(st_i);
        if ast_int_is_math(st_i) {
            ctx.decls_buf.append("(declare-const lv_");
            sh_append_i64(ctx.decls_buf, id);
            ctx.decls_buf.append(" Int)\n");
            if st_i == IS_MATH_NAT {
                ctx.decls_buf.append("(assert (<= 0 lv_");
                sh_append_i64(ctx.decls_buf, id);
                ctx.decls_buf.append("))\n");
            }
            return true, off, len;
        }
        if lo.len == 0 || hi.len == 0 { return false, 0, 0; }
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(" Int)\n(assert (and (<= ");
        ctx.decls_buf.append(lo);
        ctx.decls_buf.append(" lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(") (<= lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.push(' ');
        ctx.decls_buf.append(hi);
        ctx.decls_buf.append(")))\n");
        return true, off, len;
    }
    if tk == TY_BOOL {
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(" Bool)\n");
        return true, off, len;
    }
    if tk == TY_FLT {
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(" Real)\n");
        return true, off, len;
    }
    let ok_en, en_id = vn_is_fieldless_enum(utid);
    if ok_en {
        let en = g_ast_enums[en_id as i64];
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(" Int)\n(assert (and (<= 0 lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(") (<= lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.push(' ');
        sh_append_i64(ctx.decls_buf, (en.vars_len as i64) - 1);
        ctx.decls_buf.append(")))\n");
        return true, off, len;
    }
    return false, 0, 0;
}

fn vsmt_mk_fresh_tuple_ret(ctx: VsmtCtx&, fn_id: u32, sp_id: u32, nrets: u32) -> bool, i64, i64 {
    if nrets > 8 { return false, 0, 0; }
    var offs: i64[8] = [0; 8];
    var lens: i64[8] = [0; 8];
    var ri:   u32    = 0;
    while ri < nrets {
        let rti = vn_ret_slot_ty(fn_id, sp_id, ri);
        let ok_s, so, sl = vsmt_mk_fresh_ty(ctx, rti);
        if !ok_s { return false, 0, 0; }
        offs[ri as i64] = so; lens[ri as i64] = sl;
        ri += 1;
    }
    let f_off = ctx.sval_foff.len as u32;
    ri = 0;
    while ri < nrets { ctx.sval_foff.push(offs[ri as i64]); ctx.sval_flen.push(lens[ri as i64]); ri += 1; }
    let to, tl = vsmt_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | nrets, f_off, nrets);
    return true, to, tl;
}

fn vsmt_is_opt_val(ctx: const VsmtCtx&, off: i64) -> bool {
    if off >= 0 { return false; }
    let idx = (-off) - 1;
    if idx < 0 || idx >= ctx.svals.len { return false; }
    return (ctx.svals[idx].st_id & VN_OPT_TAG_BASE) != 0;
}

fn vsmt_opt_is_some(ctx: const VsmtCtx&, off: i64) -> i64, i64 {
    let sv = ctx.svals[((-off) - 1) as i64];
    return ctx.sval_foff[sv.f_off as i64], ctx.sval_flen[sv.f_off as i64];
}

fn vsmt_opt_cond(ctx: const VsmtCtx&, off: i64, len: i64) -> i64, i64 {
    if vsmt_is_opt_val(ctx, off) { return vsmt_opt_is_some(ctx, off); }
    return off, len;
}

fn vsmt_opt_deref(ctx: VsmtCtx&, off: i64, len: i64) -> i64, i64 {
    if !vsmt_is_opt_val(ctx, off) { return off, len; }
    let sv = ctx.svals[((-off) - 1) as i64];
    let iso = ctx.sval_foff[sv.f_off as i64];
    let isl = ctx.sval_flen[sv.f_off as i64];
    if !ctx.in_spec && !vsmt_in_spec_fn(ctx) { vsmt_add_cond_ovf(ctx, iso, isl); }
    return ctx.sval_foff[(sv.f_off + 1) as i64], ctx.sval_flen[(sv.f_off + 1) as i64];
}

fn vsmt_mk_opt_val(ctx: VsmtCtx&, sub_tid: u32, iso: i64, isl: i64, vo: i64, vl: i64) -> i64, i64 {
    let f_off = ctx.sval_foff.len as u32;
    ctx.sval_foff.push(iso); ctx.sval_flen.push(isl);
    ctx.sval_foff.push(vo);  ctx.sval_flen.push(vl);
    let stag = if sub_tid == NO_ID { VN_OPT_TAG_BASE } else { VN_OPT_TAG_BASE | (sub_tid & 0x0FFFFFFF) };
    return vsmt_mk_struct_val(ctx, stag, f_off, 2);
}

recursive fn vsmt_struct_default_val(ctx: VsmtCtx&, tid: u32) -> i64, i64 {
    if tid == NO_ID || tid >= g_ast_types.len {
        let zo = ctx.tmp_buf.len; ctx.tmp_buf.push('0'); return zo, 1;
    }
    let tk = g_ast_types[tid as i64].kind;
    if tk == TY_BOOL {
        let fo = ctx.tmp_buf.len; ctx.tmp_buf.append("false"); return fo, 5;
    }
    if tk == TY_FLT {
        let fo = ctx.tmp_buf.len; ctx.tmp_buf.append("0.0"); return fo, 3;
    }
    let ok_fa, fa_et, _ = vn_fixed_arr_info(tid);
    if ok_fa {
        let fo = ctx.tmp_buf.len;
        if g_ast_types[fa_et as i64].kind == TY_BOOL {
            ctx.tmp_buf.append("((as const (Array Int Bool)) false)");
        } else {
            ctx.tmp_buf.append("((as const (Array Int Int)) 0)");
        }
        return fo, ctx.tmp_buf.len - fo;
    }
    let ok_st, st_id = vn_is_scalar_struct(tid);
    if ok_st {
        let st = g_ast_structs[st_id as i64];
        var fo_arr: i64[8] = [0; 8];
        var fl_arr: i64[8] = [0; 8];
        var f_len:  u32    = 0;
        var fi:     u32    = 0;
        while fi < st.fields_len && f_len < 8 {
            let fl = g_ast_fields[(st.fields_off + fi) as i64];
            if !fl.is_pad {
                let dvo, dvl = vsmt_struct_default_val(ctx, fl.type_id);
                fo_arr[f_len as i64] = dvo; fl_arr[f_len as i64] = dvl;
                f_len += 1;
            }
            fi += 1;
        }
        let sf_off = ctx.sval_foff.len as u32;
        fi = 0;
        while fi < f_len { ctx.sval_foff.push(fo_arr[fi as i64]); ctx.sval_flen.push(fl_arr[fi as i64]); fi += 1; }
        return vsmt_mk_struct_val(ctx, st_id, sf_off, f_len);
    }
    let ok_adt, adt_en = vn_is_scalar_adt_enum(tid);
    if ok_adt { return vsmt_mk_adt_unit(ctx, adt_en, 0); }
    let zo = ctx.tmp_buf.len; ctx.tmp_buf.push('0'); return zo, 1;
}

// Recursively inject or check struct invariants for nested & outer structs.
// mode: 0 = append `(assert ...)` to ctx.decls_buf, 1 = vsmt_add_cond_ovf, 2 = vsmt_add_scope_fact
recursive fn vsmt_emit_struct_invs(ctx: VsmtCtx&, st_id: u32, s_o: i64, mode: u8) -> bool {
    if st_id == NO_ID || st_id >= g_ast_structs.len || s_o >= 0 { return true; }
    let sidx = (-s_o) - 1;
    if sidx < 0 || sidx >= ctx.svals.len { return true; }
    let sv = ctx.svals[sidx];
    let st = g_ast_structs[st_id as i64];
    var fpos: u32 = 0;
    var fi:   u32 = 0;
    while fi < st.fields_len && fpos < sv.f_len {
        let fl = g_ast_fields[(st.fields_off + fi) as i64];
        if !fl.is_pad {
            let ok_ns, nst_id = vn_is_scalar_struct(fl.type_id);
            if ok_ns {
                if !vsmt_emit_struct_invs(ctx, nst_id, ctx.sval_foff[(sv.f_off + fpos) as i64], mode) {
                    return false;
                }
            }
            fpos += 1;
        }
        fi += 1;
    }
    if st.invs_len > 0 {
        let saved_siv = ctx.struct_inv_sval;
        let saved_sp = ctx.in_spec;
        ctx.struct_inv_sval = sidx as i32;
        ctx.in_spec = true;
        var ici: u32 = 0;
        while ici < st.invs_len && ctx.ok {
            let ok_iv, ivo, ivl = vsmt_expr(ctx, g_ast_contracts[(st.invs_off + ici) as i64].expr);
            if !ok_iv {
                ctx.in_spec = saved_sp;
                ctx.struct_inv_sval = saved_siv;
                return false;
            }
            if mode == 0 {
                ctx.decls_buf.append("(assert ");
                ctx.decls_buf.append(ctx.tmp_buf[ivo..(ivo + ivl)]);
                ctx.decls_buf.append(")\n");
            } else if mode == 1 {
                ctx.in_spec = false;
                vsmt_add_cond_ovf(ctx, ivo, ivl);
                ctx.in_spec = true;
            } else {
                vsmt_add_scope_fact(ctx, ivo, ivl);
            }
            ici += 1;
        }
        ctx.in_spec = saved_sp;
        ctx.struct_inv_sval = saved_siv;
    }
    return ctx.ok;
}

recursive fn vsmt_resolve_or_mk_subslice(ctx: VsmtCtx&, nid: u32) -> i64 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_SLICEEXPR && (n.b != NO_ID || n.c != NO_ID) {
        let base_spi = vsmt_resolve_or_mk_subslice(ctx, n.a);
        if base_spi < 0 { return -1; }
        var lo_o: i64 = 0; var lo_l: i64 = 0;
        if n.b != NO_ID {
            let ok_l, o0, l0 = vsmt_expr(ctx, n.b);
            if !ok_l { return -1; }
            lo_o, lo_l = vsmt_opt_deref(ctx, o0, l0);
        } else {
            lo_o = ctx.tmp_buf.len; ctx.tmp_buf.push('0'); lo_l = 1;
        }
        let blen_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("p_");
        sh_append_i64(ctx.tmp_buf, base_spi);
        ctx.tmp_buf.append("_len");
        let blen_l = ctx.tmp_buf.len - blen_o;
        var hi_o = blen_o; var hi_l = blen_l;
        if n.c != NO_ID {
            let ok_h, o0, l0 = vsmt_expr(ctx, n.c);
            if !ok_h { return -1; }
            hi_o, hi_l = vsmt_opt_deref(ctx, o0, l0);
        }
        if !ctx.in_spec && !vsmt_in_spec_fn(ctx) {
            let bco = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
            ctx.tmp_buf.append(") (<= ");
            vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, hi_o, hi_l);
            ctx.tmp_buf.append(") (<= ");
            vsmt_append_slice(ctx.tmp_buf, hi_o, hi_l);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, blen_o, blen_l);
            ctx.tmp_buf.append("))");
            vsmt_add_cond_ovf(ctx, bco, ctx.tmp_buf.len - bco);
        }
        let root_spi = vsmt_slice_root_slot(ctx, base_spi);
        let bsi = vsmt_find_sub_idx(ctx, base_spi);
        var eff_oo = lo_o; var eff_ol = lo_l;
        if bsi >= 0 && ctx.sub_boffs[bsi].len > 0 {
            eff_oo = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(+ ");
            vsmt_append_slice(ctx.tmp_buf, ctx.sub_boffs[bsi].off, ctx.sub_boffs[bsi].len);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
            ctx.tmp_buf.push(')');
            eff_ol = ctx.tmp_buf.len - eff_oo;
        }
        let elen_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(- ");
        vsmt_append_slice(ctx.tmp_buf, hi_o, hi_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
        ctx.tmp_buf.push(')');
        let elen_l = ctx.tmp_buf.len - elen_o;
        let base_sp = if ctx.root_sp_id != NO_ID && ctx.root_sp_id < g_tc_specs.len {
            g_tc_specs[ctx.root_sp_id as i64].params_len as i64
        } else { 0 };
        let sub_spi = base_sp + ctx.local_arr_spis.len + ctx.sub_spis.len + 1000;
        ctx.decls_buf.append("(declare-const p_");
        sh_append_i64(ctx.decls_buf, sub_spi);
        ctx.decls_buf.append("_len Int)\n");
        let ldef_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(= p_");
        sh_append_i64(ctx.tmp_buf, sub_spi);
        ctx.tmp_buf.append("_len ");
        vsmt_append_slice(ctx.tmp_buf, elen_o, elen_l);
        ctx.tmp_buf.push(')');
        vsmt_add_scope_fact(ctx, ldef_o, ctx.tmp_buf.len - ldef_o);
        ctx.sub_spis.push(sub_spi);
        ctx.sub_parents.push(root_spi);
        ctx.sub_boffs.push(VsmtBind { vid: 0, off: eff_oo, len: eff_ol });
        ctx.sub_slens.push(VsmtBind { vid: 0, off: elen_o, len: elen_l });
        return sub_spi;
    }
    return vsmt_ident_slice_param(ctx, nid);
}

fn vsmt_mk_opt_null(ctx: VsmtCtx&, sub_tid: u32) -> i64, i64 {
    let fo = ctx.tmp_buf.len;
    ctx.tmp_buf.append("false");
    let dvo, dvl = vsmt_struct_default_val(ctx, sub_tid);
    return vsmt_mk_opt_val(ctx, sub_tid, fo, 5, dvo, dvl);
}

fn vsmt_coerce_opt(ctx: VsmtCtx&, vo: i64, vl: i64, target_ty: u32) -> i64, i64 {
    if target_ty == NO_ID || target_ty >= g_ast_types.len { return vo, vl; }
    let ok_o, sub_t = vn_is_opt_ref(target_ty);
    if ok_o {
        if vsmt_is_opt_val(ctx, vo) { return vo, vl; }
        let to = ctx.tmp_buf.len;
        ctx.tmp_buf.append("true");
        return vsmt_mk_opt_val(ctx, sub_t, to, 4, vo, vl);
    }
    return vsmt_opt_deref(ctx, vo, vl);
}

fn vsmt_wrap_cast_int(ctx: VsmtCtx&, so: i64, sl: i64, src_ty: u32, dst_ty: u32) -> bool, i64, i64 {
    let dst_st = g_ast_types[dst_ty as i64].storage;
    let ok_d, dlo, dhi = vn_storage_bounds(dst_st);
    if !ok_d { return false, 0, 0; }
    let dst_bw = vn_int_bit_width(dst_ty);
    let dst_unsigned = dst_st == IS_U8 || dst_st == IS_U16 || dst_st == IS_U32 || dst_st == IS_U64;
    let mod_n = if dst_bw == 64 { I128 { lo: 0, hi: 1, neg: false } }
                else { i128_from_u64((1 as u64) << (dst_bw as u64)) };
    var src_known_in_w = false;
    if src_ty != NO_ID && src_ty < g_ast_types.len && g_ast_types[src_ty as i64].kind == TY_INT {
        let ok_s, slo, shi = vn_storage_bounds(g_ast_types[src_ty as i64].storage);
        if ok_s {
            if !i128_lt(slo, dlo) && !i128_gt(shi, dhi) { return true, so, sl; }
            if vn_int_bit_width(src_ty) <= dst_bw { src_known_in_w = true; }
        }
    }
    let off = ctx.tmp_buf.len;
    if src_known_in_w {
        if dst_unsigned {
            ctx.tmp_buf.append("(ite (>= ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.append(" 0) ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.append(" (+ ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.push(' ');
            i128_append(ctx.tmp_buf, mod_n);
            ctx.tmp_buf.append("))");
        } else {
            ctx.tmp_buf.append("(ite (<= ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.push(' ');
            i128_append(ctx.tmp_buf, dhi);
            ctx.tmp_buf.append(") ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.append(" (- ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.push(' ');
            i128_append(ctx.tmp_buf, mod_n);
            ctx.tmp_buf.append("))");
        }
        return true, off, ctx.tmp_buf.len - off;
    }
    if dst_unsigned {
        ctx.tmp_buf.append("(mod ");
        vsmt_append_slice(ctx.tmp_buf, so, sl);
        ctx.tmp_buf.push(' ');
        i128_append(ctx.tmp_buf, mod_n);
        ctx.tmp_buf.push(')');
    } else {
        let half_n = i128_from_u64((1 as u64) << ((dst_bw - 1) as u64));
        ctx.tmp_buf.append("(- (mod (+ ");
        vsmt_append_slice(ctx.tmp_buf, so, sl);
        ctx.tmp_buf.push(' ');
        i128_append(ctx.tmp_buf, half_n);
        ctx.tmp_buf.append(") ");
        i128_append(ctx.tmp_buf, mod_n);
        ctx.tmp_buf.append(") ");
        i128_append(ctx.tmp_buf, half_n);
        ctx.tmp_buf.push(')');
    }
    return true, off, ctx.tmp_buf.len - off;
}

recursive fn vsmt_append_sval_getvals(ctx: const VsmtCtx&, smt: u8[>..]&, s_idx: i64, gv_cnt: i64&) {
    if s_idx < 0 || s_idx >= ctx.svals.len { return; }
    let psv = ctx.svals[s_idx];
    var pfi: u32 = 0;
    while pfi < psv.f_len {
        let fo = ctx.sval_foff[(psv.f_off + pfi) as i64];
        let fl = ctx.sval_flen[(psv.f_off + pfi) as i64];
        if fo < 0 {
            vsmt_append_sval_getvals(ctx, smt, (-fo) - 1, gv_cnt);
        } else if fl > 0 {
            if gv_cnt > 0 { smt.push(' '); }
            smt.append(ctx.tmp_buf[fo..(fo + fl)]);
            gv_cnt += 1;
        }
        pfi += 1;
    }
}

fn vsmt_param_type_id(fn_id: u32, sp_id: u32, pi: u32) -> u32 {
    if sp_id != NO_ID && sp_id < g_tc_specs.len {
        let sp = g_tc_specs[sp_id as i64];
        if pi < sp.params_len {
            let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
            if pv != NO_ID && pv < g_tc_vars.len { return g_tc_vars[pv as i64].type_id; }
        }
    }
    let f = g_ast_fns[fn_id as i64];
    if pi < f.params_len { return g_ast_params[(f.params_off + pi) as i64].type_id; }
    return NO_ID;
}

fn vsmt_is_supported_slice(tid: u32) -> bool {
    let ok_a, _, _ = vn_is_array_like(tid);
    return ok_a;
}

fn vsmt_ident_slice_param(ctx: VsmtCtx&, nid: u32) -> i64 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    var cur = nid;
    let cn0 = g_ast_nodes[cur as i64];
    if cn0.kind == NK_SLICEEXPR && cn0.b == NO_ID && cn0.c == NO_ID { cur = cn0.a; }
    if cur == NO_ID || cur >= g_ast_nodes.len { return -1; }
    let n = g_ast_nodes[cur as i64];
    if n.kind != NK_IDENT { return -1; }
    let f = g_ast_fns[ctx.fn_id as i64];
    if !ctx.in_spec && cur < g_tc_nsym.len && g_tc_nsym[cur as i64] != NO_ID {
        let vid = g_tc_nsym[cur as i64];
        var li = ctx.local_arr_vids.len;
        while li > 0 {
            li -= 1;
            if ctx.local_arr_vids[li] == vid { return ctx.local_arr_spis[li]; }
        }
        if ctx.sp_id != NO_ID {
            let sp = g_tc_specs[ctx.sp_id as i64];
            var pi: u32 = 0;
            while pi < sp.params_len {
                if g_tc_var_ids[(sp.params_off + pi) as i64] == vid {
                    if pi < ctx.param_ov.len {
                        if ctx.param_ov[pi as i64].vid == 1 { return ctx.param_ov[pi as i64].off; }
                        return -1;
                    }
                    if vsmt_is_supported_slice(vsmt_param_type_id(ctx.fn_id, ctx.sp_id, pi)) { return pi as i64; }
                    return -1;
                }
                pi += 1;
            }
        }
    }
    let nm = ast_str(n.text);
    var pi2: u32 = 0;
    while pi2 < f.params_len {
        if ast_span_eq_str(g_ast_params[(f.params_off + pi2) as i64].name, nm) {
            if pi2 < ctx.param_ov.len {
                if ctx.param_ov[pi2 as i64].vid == 1 { return ctx.param_ov[pi2 as i64].off; }
                return -1;
            }
            if vsmt_is_supported_slice(vsmt_param_type_id(ctx.fn_id, ctx.sp_id, pi2)) { return pi2 as i64; }
            return -1;
        }
        pi2 += 1;
    }
    return -1;
}

fn vsmt_bind_var(ctx: VsmtCtx&, vid: u32, off: i64, len: i64) {
    var i = ctx.binds.len;
    while i > 0 {
        i -= 1;
        if ctx.binds[i].vid == vid {
            ctx.binds[i].off = off;
            ctx.binds[i].len = len;
            return;
        }
    }
    ctx.binds.push(VsmtBind { vid: vid, off: off, len: len });
}

fn vsmt_lookup_qbind(ctx: VsmtCtx&, vid: u32, name: const u8[:]) -> bool, i64, i64 {
    var i = ctx.qbinds.len;
    while i > 0 {
        i -= 1;
        let qb = ctx.qbinds[i];
        if (vid != NO_ID && qb.vid == vid) || ast_span_eq_str(qb.name, name) {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("q_");
            sh_append_i64(ctx.tmp_buf, qb.qid);
            return true, off, ctx.tmp_buf.len - off;
        }
    }
    return false, 0, 0;
}

fn vsmt_lookup_var(ctx: VsmtCtx&, vid: u32) -> bool, i64, i64 {
    var i = ctx.binds.len;
    while i > 0 {
        i -= 1;
        if ctx.binds[i].vid == vid {
            return true, ctx.binds[i].off, ctx.binds[i].len;
        }
    }
    if ctx.sp_id != NO_ID && ctx.sp_id < g_tc_specs.len {
        let sp = g_tc_specs[ctx.sp_id as i64];
        var pi: u32 = 0;
        while pi < sp.params_len {
            if g_tc_var_ids[(sp.params_off + pi) as i64] == vid {
                if pi < ctx.param_svals.len && ctx.param_svals[pi as i64] >= 0 {
                    return true, -(ctx.param_svals[pi as i64] as i64 + 1), 0;
                }
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append("p_");
                sh_append_i64(ctx.tmp_buf, pi);
                return true, off, ctx.tmp_buf.len - off;
            }
            pi += 1;
        }
    }
    return false, 0, 0;
}

fn vsmt_mk_struct_val(ctx: VsmtCtx&, st_id: u32, f_off: u32, f_len: u32) -> i64, i64 {
    let idx = ctx.svals.len;
    ctx.svals.push(VnStructVal { st_id: st_id, f_off: f_off, f_len: f_len });
    return -(idx + 1), 0;
}

fn vsmt_struct_get_field(ctx: const VsmtCtx&, so: i64, fname: AstSpan) -> bool, i64, i64 {
    if so >= 0 { return false, 0, 0; }
    let idx = (-so) - 1;
    if idx < 0 || idx >= ctx.svals.len { return false, 0, 0; }
    let sv = ctx.svals[idx];
    if (sv.st_id & VN_VAR_TAG_BASE) != 0 {
        let en_id = (sv.st_id & 0x3FFFFFFF) >> 12;
        let vi = sv.st_id & 0xFFF;
        let fi = vn_adt_variant_field_idx(en_id, vi, fname);
        if fi >= 0 && (fi as u32) < sv.f_len {
            let pos = (sv.f_off + (fi as u32)) as i64;
            return true, ctx.sval_foff[pos], ctx.sval_flen[pos];
        }
        return false, 0, 0;
    }
    let fi = vn_struct_field_idx(sv.st_id, fname);
    if fi >= 0 && (fi as u32) < sv.f_len {
        let pos = (sv.f_off + (fi as u32)) as i64;
        return true, ctx.sval_foff[pos], ctx.sval_flen[pos];
    }
    return false, 0, 0;
}

recursive fn vsmt_mk_adt_unit(ctx: VsmtCtx&, en_id: u32, ev_idx: i64) -> i64, i64 {
    let en = g_ast_enums[en_id as i64];
    var fo_arr: i64[16] = [0; 16];
    var fl_arr: i64[16] = [0; 16];
    let toff = ctx.tmp_buf.len;
    sh_append_i64(ctx.tmp_buf, ev_idx);
    fo_arr[0] = toff;
    fl_arr[0] = ctx.tmp_buf.len - toff;
    var f_len: u32 = 1;
    var vi:    u32 = 0;
    while vi < en.vars_len && f_len < 16 {
        let vd = g_ast_variants[(en.vars_off + vi) as i64];
        if vd.has_payload {
            var fi: u32 = 0;
            while fi < vd.fields_len && f_len < 16 {
                let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                if !fl.is_pad {
                    let dvo, dvl = vsmt_struct_default_val(ctx, fl.type_id);
                    fo_arr[f_len as i64] = dvo;
                    fl_arr[f_len as i64] = dvl;
                    f_len += 1;
                }
                fi += 1;
            }
        }
        vi += 1;
    }
    let f_off = ctx.sval_foff.len as u32;
    var ci: u32 = 0;
    while ci < f_len {
        ctx.sval_foff.push(fo_arr[ci as i64]);
        ctx.sval_flen.push(fl_arr[ci as i64]);
        ci += 1;
    }
    return vsmt_mk_struct_val(ctx, VN_ADT_TAG_BASE | en_id, f_off, f_len);
}

recursive fn vsmt_mk_struct_eq(ctx: VsmtCtx&, lo: i64, ro: i64, is_neq: bool) -> bool, i64, i64 {
    if lo >= 0 || ro >= 0 { return false, 0, 0; }
    let i1 = (-lo) - 1;
    let i2 = (-ro) - 1;
    if i1 < 0 || i1 >= ctx.svals.len || i2 < 0 || i2 >= ctx.svals.len { return false, 0, 0; }
    let sv1 = ctx.svals[i1];
    let sv2 = ctx.svals[i2];
    let both_opt = (sv1.st_id & VN_OPT_TAG_BASE) != 0 && (sv2.st_id & VN_OPT_TAG_BASE) != 0;
    if (!both_opt && sv1.st_id != sv2.st_id) || sv1.f_len != sv2.f_len { return false, 0, 0; }
    var eq_o: i64 = 0; var eq_l: i64 = 0;
    if sv1.st_id == VN_SEQ_TAG_BASE && sv1.f_len == 2 {
        let a1o = ctx.sval_foff[sv1.f_off as i64]; let a1l = ctx.sval_flen[sv1.f_off as i64];
        let l1o = ctx.sval_foff[(sv1.f_off + 1) as i64]; let l1l = ctx.sval_flen[(sv1.f_off + 1) as i64];
        let a2o = ctx.sval_foff[sv2.f_off as i64]; let a2l = ctx.sval_flen[sv2.f_off as i64];
        let l2o = ctx.sval_foff[(sv2.f_off + 1) as i64]; let l2l = ctx.sval_flen[(sv2.f_off + 1) as i64];
        let qid = ctx.next_qid; ctx.next_qid += 1;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and (= ");
        vsmt_append_slice(ctx.tmp_buf, l1o, l1l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, l2o, l2l);
        ctx.tmp_buf.append(") (forall ((__sq");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(" Int)) (=> (and (<= 0 __sq");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(") (< __sq");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, l1o, l1l);
        ctx.tmp_buf.append(")) (= (select ");
        vsmt_append_slice(ctx.tmp_buf, a1o, a1l);
        ctx.tmp_buf.append(" __sq");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(") (select ");
        vsmt_append_slice(ctx.tmp_buf, a2o, a2l);
        ctx.tmp_buf.append(" __sq");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(")))))");
        eq_o = off; eq_l = ctx.tmp_buf.len - off;
    } else if sv1.st_id == VN_MAP_TAG_BASE && sv1.f_len == 2 {
        let d1o = ctx.sval_foff[sv1.f_off as i64]; let d1l = ctx.sval_flen[sv1.f_off as i64];
        let v1o = ctx.sval_foff[(sv1.f_off + 1) as i64]; let v1l = ctx.sval_flen[(sv1.f_off + 1) as i64];
        let d2o = ctx.sval_foff[sv2.f_off as i64]; let d2l = ctx.sval_flen[sv2.f_off as i64];
        let v2o = ctx.sval_foff[(sv2.f_off + 1) as i64]; let v2l = ctx.sval_flen[(sv2.f_off + 1) as i64];
        let qid = ctx.next_qid; ctx.next_qid += 1;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(forall ((__mk");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(" Int)) (and (= (select ");
        vsmt_append_slice(ctx.tmp_buf, d1o, d1l);
        ctx.tmp_buf.append(" __mk");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(") (select ");
        vsmt_append_slice(ctx.tmp_buf, d2o, d2l);
        ctx.tmp_buf.append(" __mk");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(")) (=> (select ");
        vsmt_append_slice(ctx.tmp_buf, d1o, d1l);
        ctx.tmp_buf.append(" __mk");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(") (= (select ");
        vsmt_append_slice(ctx.tmp_buf, v1o, v1l);
        ctx.tmp_buf.append(" __mk");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(") (select ");
        vsmt_append_slice(ctx.tmp_buf, v2o, v2l);
        ctx.tmp_buf.append(" __mk");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(")))))");
        eq_o = off; eq_l = ctx.tmp_buf.len - off;
    } else if both_opt && sv1.f_len == 2 {
        let s1o = ctx.sval_foff[sv1.f_off as i64]; let s1l = ctx.sval_flen[sv1.f_off as i64];
        let s2o = ctx.sval_foff[sv2.f_off as i64]; let s2l = ctx.sval_flen[sv2.f_off as i64];
        let v1o = ctx.sval_foff[(sv1.f_off + 1) as i64]; let v1l = ctx.sval_flen[(sv1.f_off + 1) as i64];
        let v2o = ctx.sval_foff[(sv2.f_off + 1) as i64]; let v2l = ctx.sval_flen[(sv2.f_off + 1) as i64];
        var veqo: i64 = 0; var veql: i64 = 0;
        if v1o < 0 && v2o < 0 {
            let ok_v, vo2, vl2 = vsmt_mk_struct_eq(ctx, v1o, v2o, false);
            if !ok_v { return false, 0, 0; }
            veqo = vo2; veql = vl2;
        } else {
            veqo = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(= ");
            vsmt_append_slice(ctx.tmp_buf, v1o, v1l);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, v2o, v2l);
            ctx.tmp_buf.push(')');
            veql = ctx.tmp_buf.len - veqo;
        }
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and (= ");
        vsmt_append_slice(ctx.tmp_buf, s1o, s1l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, s2o, s2l);
        ctx.tmp_buf.append(") (=> ");
        vsmt_append_slice(ctx.tmp_buf, s1o, s1l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, veqo, veql);
        ctx.tmp_buf.append("))");
        eq_o = off; eq_l = ctx.tmp_buf.len - off;
    } else if (sv1.st_id & VN_ADT_TAG_BASE) != 0 {
        let en_id = sv1.st_id & 0x7FFFFFFF;
        let en = g_ast_enums[en_id as i64];
        let t1o = ctx.sval_foff[sv1.f_off as i64]; let t1l = ctx.sval_flen[sv1.f_off as i64];
        let t2o = ctx.sval_foff[sv2.f_off as i64]; let t2l = ctx.sval_flen[sv2.f_off as i64];
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and (= ");
        vsmt_append_slice(ctx.tmp_buf, t1o, t1l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, t2o, t2l);
        ctx.tmp_buf.push(')');
        var slot: u32 = 1;
        var vi:   u32 = 0;
        while vi < en.vars_len {
            let vd = g_ast_variants[(en.vars_off + vi) as i64];
            if vd.has_payload {
                var fi: u32 = 0;
                while fi < vd.fields_len {
                    let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                    if !fl.is_pad && slot < sv1.f_len {
                        let o1 = ctx.sval_foff[(sv1.f_off + slot) as i64];
                        let l1 = ctx.sval_flen[(sv1.f_off + slot) as i64];
                        let o2 = ctx.sval_foff[(sv2.f_off + slot) as i64];
                        let l2 = ctx.sval_flen[(sv2.f_off + slot) as i64];
                        ctx.tmp_buf.append(" (=> (= ");
                        vsmt_append_slice(ctx.tmp_buf, t1o, t1l);
                        ctx.tmp_buf.push(' ');
                        sh_append_i64(ctx.tmp_buf, vi);
                        ctx.tmp_buf.append(") (= ");
                        vsmt_append_slice(ctx.tmp_buf, o1, l1);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, o2, l2);
                        ctx.tmp_buf.append("))");
                        slot += 1;
                    }
                    fi += 1;
                }
            }
            vi += 1;
        }
        ctx.tmp_buf.push(')');
        eq_o = off; eq_l = ctx.tmp_buf.len - off;
    } else if sv1.f_len == 0 {
        eq_o = ctx.tmp_buf.len; ctx.tmp_buf.append("true"); eq_l = 4;
    } else if sv1.f_len <= 16 {
        var feq_o: i64[16] = [0; 16];
        var feq_l: i64[16] = [0; 16];
        var fi:    u32     = 0;
        while fi < sv1.f_len {
            let o1 = ctx.sval_foff[(sv1.f_off + fi) as i64]; let l1 = ctx.sval_flen[(sv1.f_off + fi) as i64];
            let o2 = ctx.sval_foff[(sv2.f_off + fi) as i64]; let l2 = ctx.sval_flen[(sv2.f_off + fi) as i64];
            if o1 < 0 && o2 < 0 {
                let ok_fe, fo2, fl2 = vsmt_mk_struct_eq(ctx, o1, o2, false);
                if !ok_fe { return false, 0, 0; }
                feq_o[fi as i64] = fo2; feq_l[fi as i64] = fl2;
            } else {
                let fo2 = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(= ");
                vsmt_append_slice(ctx.tmp_buf, o1, l1);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, o2, l2);
                ctx.tmp_buf.push(')');
                feq_o[fi as i64] = fo2; feq_l[fi as i64] = ctx.tmp_buf.len - fo2;
            }
            fi += 1;
        }
        if sv1.f_len == 1 {
            eq_o = feq_o[0]; eq_l = feq_l[0];
        } else {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and");
            var ei: u32 = 0;
            while ei < sv1.f_len {
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, feq_o[ei as i64], feq_l[ei as i64]);
                ei += 1;
            }
            ctx.tmp_buf.push(')');
            eq_o = off; eq_l = ctx.tmp_buf.len - off;
        }
    } else {
        return false, 0, 0;
    }
    if is_neq {
        let no = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(not ");
        vsmt_append_slice(ctx.tmp_buf, eq_o, eq_l);
        ctx.tmp_buf.push(')');
        return true, no, ctx.tmp_buf.len - no;
    }
    return true, eq_o, eq_l;
}

recursive fn vsmt_mk_ite_val(ctx: VsmtCtx&, co: i64, cl: i64, to: i64, tl: i64, eo: i64, el: i64) -> i64, i64 {
    if to == eo && tl == el { return to, tl; }
    if to < 0 && eo < 0 {
        let i1 = (-to) - 1;
        let i2 = (-eo) - 1;
        if i1 >= 0 && i1 < ctx.svals.len && i2 >= 0 && i2 < ctx.svals.len {
            let sv1 = ctx.svals[i1];
            let sv2 = ctx.svals[i2];
            let both_opt = (sv1.st_id & VN_OPT_TAG_BASE) != 0 && (sv2.st_id & VN_OPT_TAG_BASE) != 0;
            if (sv1.st_id == sv2.st_id || both_opt) && sv1.f_len == sv2.f_len && sv1.f_len <= 16 {
                let out_st = if both_opt && (sv1.st_id & 0x0FFFFFFF) == 0 { sv2.st_id } else { sv1.st_id };
                var mo_list: i64[16] = [0; 16];
                var ml_list: i64[16] = [0; 16];
                var fi:      u32     = 0;
                while fi < sv1.f_len {
                    let p1 = (sv1.f_off + fi) as i64;
                    let p2 = (sv2.f_off + fi) as i64;
                    let mo, ml = vsmt_mk_ite_val(ctx, co, cl, ctx.sval_foff[p1], ctx.sval_flen[p1],
                                                 ctx.sval_foff[p2], ctx.sval_flen[p2]);
                    mo_list[fi as i64] = mo; ml_list[fi as i64] = ml;
                    fi += 1;
                }
                let f_off = ctx.sval_foff.len as u32;
                fi = 0;
                while fi < sv1.f_len {
                    ctx.sval_foff.push(mo_list[fi as i64]); ctx.sval_flen.push(ml_list[fi as i64]);
                    fi += 1;
                }
                return vsmt_mk_struct_val(ctx, out_st, f_off, sv1.f_len);
            }
        }
    }
    let off = ctx.tmp_buf.len;
    ctx.tmp_buf.append("(ite ");
    vsmt_append_slice(ctx.tmp_buf, co, cl);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, to, tl);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, eo, el);
    ctx.tmp_buf.push(')');
    return off, ctx.tmp_buf.len - off;
}

fn vsmt_lookup_param_name(ctx: VsmtCtx&, name: const u8[:]) -> bool, i64, i64 {
    if sh_bytes_eq(name, "result") {
        if ctx.res_o < 0 { return true, ctx.res_o, 0; }
        if ctx.res_l > 0 { return true, ctx.res_o, ctx.res_l; }
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("k_result");
        return true, off, ctx.tmp_buf.len - off;
    }
    if name.len == 8 && name[0] == 'r' && name[1] == 'e' && name[2] == 's' && name[3] == 'u' &&
       name[4] == 'l' && name[5] == 't' && name[6] == '_' && name[7] >= '0' && name[7] <= '7' &&
       ctx.res_o < 0 {
        let ridx = (-ctx.res_o) - 1;
        if ridx >= 0 && ridx < ctx.svals.len {
            let rsv = ctx.svals[ridx];
            let ri = (name[7] - '0') as u32;
            if (rsv.st_id & VN_TUPLE_TAG_BASE) != 0 && ri < rsv.f_len {
                let pos = (rsv.f_off + ri) as i64;
                return true, ctx.sval_foff[pos], ctx.sval_flen[pos];
            }
        }
    }
    let f = g_ast_fns[ctx.fn_id as i64];
    var pi: u32 = 0;
    while pi < f.params_len {
        let p = g_ast_params[(f.params_off + pi) as i64];
        if ast_span_eq_str(p.name, name) {
            if ctx.in_old && pi < ctx.call_old_ov.len {
                let oov = ctx.call_old_ov[pi as i64];
                if oov.vid == 0 { return true, oov.off, oov.len; }
            }
            if pi < ctx.param_ov.len {
                let ov = ctx.param_ov[pi as i64];
                if ov.vid == 0 { return true, ov.off, ov.len; }
                return false, 0, 0;
            }
            if !ctx.in_old && ctx.sp_id != NO_ID && ctx.sp_id < g_tc_specs.len && pi < g_tc_specs[ctx.sp_id as i64].params_len {
                let pv = g_tc_var_ids[(g_tc_specs[ctx.sp_id as i64].params_off + pi) as i64];
                if pv != NO_ID && pv < g_tc_vars.len {
                    let pt_raw = g_tc_vars[pv as i64].type_id;
                    if pt_raw != NO_ID && pt_raw < g_ast_types.len && g_ast_types[pt_raw as i64].kind == TY_REF {
                        let ok_b, bo, bl = vsmt_lookup_var(ctx, pv);
                        if ok_b { return true, bo, bl; }
                    }
                }
            }
            if pi < ctx.param_svals.len && ctx.param_svals[pi as i64] >= 0 {
                return true, -(ctx.param_svals[pi as i64] as i64 + 1), 0;
            }
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("p_");
            sh_append_i64(ctx.tmp_buf, pi);
            return true, off, ctx.tmp_buf.len - off;
        }
        pi += 1;
    }
    return false, 0, 0;
}

fn vsmt_node_ty(nid: u32) -> u32 {
    if nid == NO_ID || nid >= g_tc_nty.len { return NO_ID; }
    return g_tc_nty[nid as i64];
}

fn vsmt_find_primary_spec(fn_id: u32) -> u32 {
    var best = NO_ID;
    var spi: i64 = 0;
    while spi < g_tc_specs.len {
        let sp = g_tc_specs[spi];
        if sp.fn_id == fn_id && (sp.flags & SPF_STALE) == 0 && sp.body != NO_ID {
            best = spi as u32;
            if (sp.flags & SPF_LIVE) != 0 { return best; }
        }
        spi += 1;
    }
    return best;
}

// V12 (S-018): Collect ALL live specializations of `fn_id` (falling back to all non-stale
// specs when none are marked `SPF_LIVE`, e.g. uncalled library functions).
fn vsmt_collect_fn_specs(fn_id: u32, out: u32[>..]&) {
    var spi: i64 = 0;
    while spi < g_tc_specs.len {
        let sp = g_tc_specs[spi];
        if sp.fn_id == fn_id && (sp.flags & SPF_STALE) == 0 && sp.body != NO_ID && (sp.flags & SPF_LIVE) != 0 {
            out.push(spi as u32);
        }
        spi += 1;
    }
    if out.len == 0 {
        spi = 0;
        while spi < g_tc_specs.len {
            let sp = g_tc_specs[spi];
            if sp.fn_id == fn_id && (sp.flags & SPF_STALE) == 0 && sp.body != NO_ID {
                out.push(spi as u32);
            }
            spi += 1;
        }
    }
}

fn vsmt_append_spec_sig(sp_id: u32, out: u8[>..]&) {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len { return; }
    let sp = g_tc_specs[sp_id as i64];
    out.append("spec:");
    sh_append_i64(out, sp.params_len);
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pt = g_tc_vars[pv as i64].type_id;
        out.push(':');
        if pt != NO_ID && pt < g_ast_types.len {
            let t = g_ast_types[pt as i64];
            sh_append_i64(out, t.kind);
            out.push(',');
            sh_append_i64(out, t.storage);
            out.push(',');
            sh_append_i64(out, t.sub);
            out.push(',');
            sh_append_i64(out, t.detail_id);
        } else {
            out.push('?');
        }
        pi += 1;
    }
    if sp.rets_len > 0 {
        let rt = g_tc_type_ids[sp.rets_off as i64];
        out.append("->");
        if rt != NO_ID && rt < g_ast_types.len {
            let t = g_ast_types[rt as i64];
            sh_append_i64(out, t.kind);
            out.push(',');
            sh_append_i64(out, t.storage);
            out.push(',');
            sh_append_i64(out, t.detail_id);
        }
    }
    out.push(0);
}

fn vsmt_resolve_callee_fn(call_nid: u32) -> u32 {
    if call_nid == NO_ID || call_nid >= g_ast_nodes.len { return NO_ID; }
    if call_nid < g_tc_naux.len && g_tc_naux[call_nid as i64] != NO_ID {
        let cidx = g_tc_naux[call_nid as i64];
        if cidx < g_tc_calls.len {
            let sp_id = g_tc_calls[cidx as i64].spec_id;
            if sp_id != NO_ID && sp_id < g_tc_specs.len { return g_tc_specs[sp_id as i64].fn_id; }
        }
    }
    let n = g_ast_nodes[call_nid as i64];
    if n.kind == NK_CALL && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
        let cn = ast_str(g_ast_nodes[n.a as i64].text);
        var fi: i64 = 0;
        while fi < g_ast_fns.len {
            let f = g_ast_fns[fi];
            if f.body != NO_ID && (f.flags & FNF_EXTERN) == 0 &&
               (ast_span_eq_str(f.name, cn) || ast_span_eq_str(f.qname, cn)) {
                return fi as u32;
            }
            fi += 1;
        }
    }
    if n.kind == NK_CALL && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
        let cn = ast_str(g_ast_nodes[n.a as i64].text);
        var fi: i64 = 0;
        while fi < g_ast_fns.len {
            let f = g_ast_fns[fi];
            if f.body != NO_ID && (f.flags & FNF_EXTERN) == 0 && ast_span_eq_str(f.name, cn) {
                return fi as u32;
            }
            fi += 1;
        }
    }
    return NO_ID;
}

fn vsmt_push_path(ctx: VsmtCtx&, cond_o: i64, cond_l: i64, negate: bool) -> i64, i64 {
    let old_o = ctx.path_o;
    let old_l = ctx.path_l;
    let off = ctx.tmp_buf.len;
    if old_l > 0 {
        ctx.tmp_buf.append("(and ");
        vsmt_append_slice(ctx.tmp_buf, old_o, old_l);
        ctx.tmp_buf.push(' ');
        if negate { ctx.tmp_buf.append("(not "); }
        vsmt_append_slice(ctx.tmp_buf, cond_o, cond_l);
        if negate { ctx.tmp_buf.push(')'); }
        ctx.tmp_buf.push(')');
    } else {
        if negate { ctx.tmp_buf.append("(not "); }
        vsmt_append_slice(ctx.tmp_buf, cond_o, cond_l);
        if negate { ctx.tmp_buf.push(')'); }
    }
    ctx.path_o = off;
    ctx.path_l = ctx.tmp_buf.len - off;
    return old_o, old_l;
}

fn vsmt_snap_binds(ctx: VsmtCtx&) -> i64, i64 {
    let base = ctx.snap_stack.len;
    let cnt = ctx.binds.len;
    var i: i64 = 0;
    while i < cnt {
        ctx.snap_stack.push(ctx.binds[i]);
        i += 1;
    }
    return base, cnt;
}

fn vsmt_restore_binds(ctx: VsmtCtx&, base: i64, cnt: i64, pop_snap: bool) {
    if ctx.binds.len > cnt { ctx.binds.pop_n(ctx.binds.len - cnt); }
    var i: i64 = 0;
    while i < cnt {
        if i < ctx.binds.len { ctx.binds[i] = ctx.snap_stack[base + i]; }
        else { ctx.binds.push(ctx.snap_stack[base + i]); }
        i += 1;
    }
    if pop_snap && ctx.snap_stack.len > base {
        ctx.snap_stack.pop_n(ctx.snap_stack.len - base);
    }
}

fn vsmt_is_flt_ty(tid: u32) -> bool {
    let ut = vn_unwrap_ref(tid);
    return ut != NO_ID && ut < g_ast_types.len && g_ast_types[ut as i64].kind == TY_FLT;
}

recursive fn vsmt_ast_is_flt(ctx: const VsmtCtx&, nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    if vsmt_is_flt_ty(vsmt_node_ty(nid)) { return true; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_FLTLIT { return true; }
    if n.kind == NK_UNARY { return vsmt_ast_is_flt(ctx, n.a); }
    if n.kind == NK_BINARY {
        if n.op == TK_PLUS || n.op == TK_MINUS || n.op == TK_MUL || n.op == TK_DIV {
            return vsmt_ast_is_flt(ctx, n.a) || vsmt_ast_is_flt(ctx, n.b);
        }
    }
    if n.kind == NK_IDENT {
        if nid < g_tc_nsym.len && g_tc_nsym[nid as i64] != NO_ID {
            let vid = g_tc_nsym[nid as i64];
            if vid < g_tc_vars.len && vsmt_is_flt_ty(g_tc_vars[vid as i64].type_id) { return true; }
        }
        if ctx.fn_id != NO_ID && ctx.fn_id < g_ast_fns.len && ctx.sp_id != NO_ID && ctx.sp_id < g_tc_specs.len {
            let f = g_ast_fns[ctx.fn_id as i64];
            let sp = g_tc_specs[ctx.sp_id as i64];
            var pi: u32 = 0;
            while pi < f.params_len && pi < sp.params_len {
                if ast_span_eq(g_ast_params[(f.params_off + pi) as i64].name, n.text) {
                    let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
                    return vsmt_is_flt_ty(g_tc_vars[pv as i64].type_id);
                }
                pi += 1;
            }
            if sh_bytes_eq(ast_str(n.text), "result") && sp.rets_len == 1 {
                return vsmt_is_flt_ty(g_tc_type_ids[sp.rets_off as i64]);
            }
        }
    }
    return false;
}

// Convert a finite K float literal (e.g. `1.5`, `0.0`, `1e-3`, `2.5f64`) to an exact SMT-LIB2 Real term.
fn vsmt_append_flt_lit(dst: u8[>..]&, txt: const u8[:]) -> bool {
    if txt.len == 0 { return false; }
    var end = txt.len;
    if end >= 3 && (txt[end - 3] == 'f' || txt[end - 3] == 'F') &&
       ((txt[end - 2] == '3' && txt[end - 1] == '2') || (txt[end - 2] == '6' && txt[end - 1] == '4')) {
        end -= 3;
    }
    var exp_pos: i64 = -1;
    var has_dot = false;
    var i: i64 = 0;
    while i < end {
        let c = txt[i];
        if c == 'e' || c == 'E' { exp_pos = i; break; }
        if c == '.' { has_dot = true; }
        else if c != '_' && (c < '0' || c > '9') { return false; }
        i += 1;
    }
    let m_end = if exp_pos >= 0 { exp_pos } else { end };
    if m_end == 0 { return false; }
    var exp_val: i64 = 0;
    var exp_neg = false;
    if exp_pos >= 0 {
        var ei = exp_pos + 1;
        if ei >= end { return false; }
        if txt[ei] == '-' { exp_neg = true; ei += 1; }
        else if txt[ei] == '+' { ei += 1; }
        if ei >= end { return false; }
        while ei < end {
            let c = txt[ei];
            if c == '_' { ei += 1; continue; }
            if c < '0' || c > '9' { return false; }
            exp_val = exp_val * 10 + (c - '0');
            if exp_val > 18 { return false; }
            ei += 1;
        }
    }
    if exp_pos >= 0 && exp_val > 0 {
        dst.append(if exp_neg { "(/ " } else { "(* " });
    }
    i = 0;
    while i < m_end {
        if txt[i] != '_' { dst.push(txt[i]); }
        i += 1;
    }
    if !has_dot { dst.append(".0"); }
    if exp_pos >= 0 && exp_val > 0 {
        dst.append(" 1");
        var z: i64 = 0;
        while z < exp_val { dst.push('0'); z += 1; }
        dst.append(".0)");
    }
    return true;
}

recursive fn vsmt_expr_is_finite_lit(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_FLTLIT || n.kind == NK_INTLIT { return true; }
    if n.kind == NK_UNARY && n.op == TK_MINUS { return vsmt_expr_is_finite_lit(n.a); }
    return false;
}

// V16 (S-025): Verify every TY_FLT parameter has explicit finite lower & upper bounds in `requires`
// so NaN and +/-Infinity are excluded before modeling over SMT `Real`.
recursive fn vsmt_expr_bounds_param(nid: u32, pname: const u8[:], has_lo: bool&, has_hi: bool&) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_BINARY && n.op == TK_ANDAND {
        vsmt_expr_bounds_param(n.a, pname, has_lo, has_hi);
        vsmt_expr_bounds_param(n.b, pname, has_lo, has_hi);
        return;
    }
    if n.kind == NK_BINARY && (n.op == TK_LT || n.op == TK_LTEQ || n.op == TK_GT || n.op == TK_GTEQ) {
        let a = g_ast_nodes[n.a as i64];
        let b = g_ast_nodes[n.b as i64];
        let a_is_p = a.kind == NK_IDENT && ast_span_eq_str(a.text, pname);
        let b_is_p = b.kind == NK_IDENT && ast_span_eq_str(b.text, pname);
        if a_is_p && vsmt_expr_is_finite_lit(n.b) {
            if n.op == TK_GT || n.op == TK_GTEQ { has_lo = true; }
            if n.op == TK_LT || n.op == TK_LTEQ { has_hi = true; }
        } else if b_is_p && vsmt_expr_is_finite_lit(n.a) {
            if n.op == TK_LT || n.op == TK_LTEQ { has_lo = true; }
            if n.op == TK_GT || n.op == TK_GTEQ { has_hi = true; }
        }
    }
}

fn vsmt_fn_bounds_flt_param(fn_id: u32, pname: const u8[:]) -> bool {
    let f = g_ast_fns[fn_id as i64];
    var has_lo = false;
    var has_hi = false;
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
        if !ct.is_ensures {
            vsmt_expr_bounds_param(ct.expr, pname, has_lo, has_hi);
        }
        ci += 1;
    }
    return has_lo && has_hi;
}

fn vsmt_tr_container_builtin(ctx: VsmtCtx&, nid: u32, is_stmt: bool) -> bool, bool, i64, i64 {
    let bi, recv_n, arg_n = vn_container_call_info(nid);
    if bi == B_NONE { return false, false, 0, 0; }
    let spi = vsmt_ident_slice_param(ctx, recv_n);
    if spi < 0 { return false, false, 0, 0; }
    let slot = vsmt_slice_root_slot(ctx, spi);
    let cap = vsmt_slice_cap(ctx, slot);
    if bi == B_CAP {
        if cap > 0 {
            let off = ctx.tmp_buf.len;
            sh_append_i64(ctx.tmp_buf, cap);
            return true, true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "cap() on unbounded growable array has non-constant capacity in SMT VC");
        return true, false, 0, 0;
    }
    let lo, ll = vsmt_get_slice_len(ctx, slot);
    let ao, al = vsmt_get_slice_arr(ctx, slot);
    let ety = vsmt_slice_elem_ty(ctx, slot);
    if bi == B_PUSH {
        if arg_n == NO_ID { vsmt_set_fail(ctx, "push requires element argument"); return true, false, 0, 0; }
        let ok_v, vo0, vl0 = vsmt_expr(ctx, arg_n);
        if !ok_v { return true, false, 0, 0; }
        let vo, vl = vsmt_opt_deref(ctx, vo0, vl0);
        let co = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(< ");
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.push(' ');
        sh_append_i64(ctx.tmp_buf, if cap > 0 { cap } else { 9223372036854775807 });
        ctx.tmp_buf.push(')');
        vsmt_add_cond_ovf(ctx, co, ctx.tmp_buf.len - co);
        vsmt_add_range_ovf(ctx, ety, vo, vl);
        let soff = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(store ");
        vsmt_append_slice(ctx.tmp_buf, ao, al);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, vo, vl);
        ctx.tmp_buf.push(')');
        let slen = ctx.tmp_buf.len - soff;
        let nlo = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(+ ");
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.append(" 1)");
        let nll = ctx.tmp_buf.len - nlo;
        vsmt_set_slice_arr(ctx, slot, soff, slen);
        vsmt_set_slice_len(ctx, slot, nlo, nll);
        if is_stmt { return true, true, 0, 0; }
        return true, true, vo, vl;
    }
    if bi == B_POP {
        let co = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(> ");
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.append(" 0)");
        vsmt_add_cond_ovf(ctx, co, ctx.tmp_buf.len - co);
        let nlo = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(- ");
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.append(" 1)");
        let nll = ctx.tmp_buf.len - nlo;
        let ro = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(select ");
        vsmt_append_slice(ctx.tmp_buf, ao, al);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, nlo, nll);
        ctx.tmp_buf.push(')');
        let rl = ctx.tmp_buf.len - ro;
        vsmt_set_slice_len(ctx, slot, nlo, nll);
        if is_stmt { return true, true, 0, 0; }
        return true, true, ro, rl;
    }
    if bi == B_POP_N {
        if arg_n == NO_ID { vsmt_set_fail(ctx, "pop_n requires count argument"); return true, false, 0, 0; }
        let ok_k, ko0, kl0 = vsmt_expr(ctx, arg_n);
        if !ok_k { return true, false, 0, 0; }
        let ko, kl = vsmt_opt_deref(ctx, ko0, kl0);
        let co = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, ko, kl);
        ctx.tmp_buf.append(") (<= ");
        vsmt_append_slice(ctx.tmp_buf, ko, kl);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.append("))");
        vsmt_add_cond_ovf(ctx, co, ctx.tmp_buf.len - co);
        let nlo = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(- ");
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ko, kl);
        ctx.tmp_buf.push(')');
        vsmt_set_slice_len(ctx, slot, nlo, ctx.tmp_buf.len - nlo);
        return true, true, 0, 0;
    }
    if bi == B_CLEAR {
        let zo = ctx.tmp_buf.len;
        ctx.tmp_buf.push('0');
        vsmt_set_slice_len(ctx, slot, zo, 1);
        return true, true, 0, 0;
    }
    return false, false, 0, 0;
}

recursive fn vsmt_expr(ctx: VsmtCtx&, nid: u32) -> bool, i64, i64 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len {
        vsmt_set_fail(ctx, "missing expression in VC translation");
        return false, 0, 0;
    }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT {
        let off = ctx.tmp_buf.len;
        let v = g_ast_i64s[n.a as i64];
        if (n.flags & NF_FLAG0) != 0 {
            sh_append_u64(ctx.tmp_buf, v as u64);
        } else if v < 0 {
            ctx.tmp_buf.append("(- ");
            if v == (-9223372036854775807 - 1) {
                ctx.tmp_buf.append("9223372036854775808");
            } else {
                sh_append_i64(ctx.tmp_buf, -v);
            }
            ctx.tmp_buf.push(')');
        } else {
            sh_append_i64(ctx.tmp_buf, v);
        }
        return true, off, ctx.tmp_buf.len - off;
    }
    if k == NK_BOOLLIT {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append(if (n.flags & NF_FLAG0) != 0 { "true" } else { "false" });
        return true, off, ctx.tmp_buf.len - off;
    }
    if k == NK_FLTLIT {
        let off = ctx.tmp_buf.len;
        if !vsmt_append_flt_lit(ctx.tmp_buf, ast_str(n.text)) {
            vsmt_set_fail(ctx, "unsupported floating-point literal in SMT VC");
            return false, 0, 0;
        }
        return true, off, ctx.tmp_buf.len - off;
    }
    if k == NK_NULLLIT {
        let ok_o, sub_t = vn_is_opt_ref(vsmt_node_ty(nid));
        let no, nl = vsmt_mk_opt_null(ctx, if ok_o { sub_t } else { NO_ID });
        return true, no, nl;
    }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        if ctx.struct_inv_sval >= 0 && ctx.struct_inv_sval < ctx.svals.len {
            let ok_si, sio, sil = vsmt_struct_get_field(ctx, -(ctx.struct_inv_sval as i64 + 1), n.text);
            if ok_si { return true, sio, sil; }
        }
        let ok_q, qo, ql = vsmt_lookup_qbind(ctx, vid, ast_str(n.text));
        if ok_q { return true, qo, ql; }
        var abi = ctx.arm_binds.len;
        while abi > 0 {
            abi -= 1;
            let ab = ctx.arm_binds[abi];
            if (vid != NO_ID && ab.vid == vid) || ast_span_eq(ab.name, n.text) {
                return true, ab.qid, 0;
            }
        }
        if ctx.in_old {
            let ok_op, opo, opl = vsmt_lookup_param_name(ctx, ast_str(n.text));
            if ok_op { return true, opo, opl; }
        }
        if ctx.in_spec {
            if ctx.param_ov.len == 0 && vid != NO_ID {
                let ok_v0, vo0, vl0 = vsmt_lookup_var(ctx, vid);
                if ok_v0 { return true, vo0, vl0; }
            }
            let ok_p, po, pl = vsmt_lookup_param_name(ctx, ast_str(n.text));
            if ok_p { return true, po, pl; }
            let ok_cg, is_cb, cv = vn_lookup_const_global(vid, n.text);
            if ok_cg {
                let off = ctx.tmp_buf.len;
                if is_cb { ctx.tmp_buf.append(if i128_is_zero(cv) { "false" } else { "true" }); }
                else if cv.neg { ctx.tmp_buf.append("(- "); i128_append(ctx.tmp_buf, i128_abs(cv)); ctx.tmp_buf.push(')'); }
                else { i128_append(ctx.tmp_buf, cv); }
                return true, off, ctx.tmp_buf.len - off;
            }
            vsmt_set_fail(ctx, "unknown identifier in contract");
            return false, 0, 0;
        }
        if vid != NO_ID {
            let ok_v, vo, vl = vsmt_lookup_var(ctx, vid);
            if ok_v { return true, vo, vl; }
        }
        let ok_p2, po2, pl2 = vsmt_lookup_param_name(ctx, ast_str(n.text));
        if ok_p2 { return true, po2, pl2; }
        let ok_cg2, is_cb2, cv2 = vn_lookup_const_global(vid, n.text);
        if ok_cg2 {
            let off = ctx.tmp_buf.len;
            if is_cb2 { ctx.tmp_buf.append(if i128_is_zero(cv2) { "false" } else { "true" }); }
            else if cv2.neg { ctx.tmp_buf.append("(- "); i128_append(ctx.tmp_buf, i128_abs(cv2)); ctx.tmp_buf.push(')'); }
            else { i128_append(ctx.tmp_buf, cv2); }
            return true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "unsupported variable reference in SMT VC");
        return false, 0, 0;
    }
    if k == NK_DOT {
        let ok_ev, ev_i = vn_resolve_enum_dot(nid, n, ctx.active_enum_id);
        if ok_ev {
            let ok_adt, adt_en = vn_is_scalar_adt_enum(vsmt_node_ty(nid));
            if ok_adt {
                let ao, al = vsmt_mk_adt_unit(ctx, adt_en, ev_i);
                return true, ao, al;
            }
            if ctx.active_enum_id != NO_ID && ctx.active_enum_id < g_ast_enums.len {
                let en_c = g_ast_enums[ctx.active_enum_id as i64];
                var has_p = false;
                var vi_c: u32 = 0;
                while vi_c < en_c.vars_len {
                    if g_ast_variants[(en_c.vars_off + vi_c) as i64].has_payload { has_p = true; break; }
                    vi_c += 1;
                }
                if has_p {
                    let ao, al = vsmt_mk_adt_unit(ctx, ctx.active_enum_id, ev_i);
                    return true, ao, al;
                }
            }
            let off = ctx.tmp_buf.len;
            sh_append_i64(ctx.tmp_buf, ev_i);
            return true, off, ctx.tmp_buf.len - off;
        }
        if ast_span_eq_str(n.text, "len") {
            let spi = vsmt_resolve_or_mk_subslice(ctx, n.a);
            if spi >= 0 {
                let lo, ll = vsmt_get_slice_len(ctx, spi);
                return true, lo, ll;
            }
            let ok_fa, _, fa_sz = vn_fixed_arr_expr_info(ctx.fn_id, ctx.sp_id, n.a);
            if ok_fa {
                let off = ctx.tmp_buf.len;
                sh_append_i64(ctx.tmp_buf, fa_sz);
                return true, off, ctx.tmp_buf.len - off;
            }
        }
        if ast_span_eq_str(n.text, "cap") {
            let spi = vsmt_resolve_or_mk_subslice(ctx, n.a);
            let cap = vsmt_slice_cap(ctx, spi);
            if cap > 0 {
                let off = ctx.tmp_buf.len;
                sh_append_i64(ctx.tmp_buf, cap);
                return true, off, ctx.tmp_buf.len - off;
            }
        }
        let ok_b, bo0, bl0 = vsmt_expr(ctx, n.a);
        if ok_b {
            let bo, _ = vsmt_opt_deref(ctx, bo0, bl0);
            if bo < 0 {
                let ok_f, fo, fl = vsmt_struct_get_field(ctx, bo, n.text);
                if ok_f { return true, fo, fl; }
            }
        }
        vsmt_set_fail(ctx, "unsupported field access in SMT VC");
        return false, 0, 0;
    }
    if k == NK_STRUCTLIT {
        let st_ty = vsmt_node_ty(nid);
        let ok_adt, adt_en = vn_is_scalar_adt_enum(st_ty);
        if ok_adt {
            let sl = g_ast_slits[n.b as i64];
            let en = g_ast_enums[adt_en as i64];
            var vi: i32 = -1;
            if st_ty != NO_ID && st_ty < g_ast_types.len && g_ast_types[st_ty as i64].kind == TY_VARIANT {
                vi = g_ast_types[st_ty as i64].variant_idx as i32;
            } else if sl.type_id != NO_ID && sl.type_id < g_ast_types.len && g_ast_types[sl.type_id as i64].kind == TY_VARIANT {
                vi = g_ast_types[sl.type_id as i64].variant_idx as i32;
            } else if sl.implicit_variant.len > 0 {
                vi = vn_find_enum_variant(adt_en, sl.implicit_variant);
            }
            if vi < 0 || (vi as u32) >= en.vars_len {
                vsmt_set_fail(ctx, "cannot resolve enum variant literal in SMT VC");
                return false, 0, 0;
            }
            var fo_arr: i64[16] = [0; 16];
            var fl_arr: i64[16] = [0; 16];
            let toff = ctx.tmp_buf.len;
            sh_append_i64(ctx.tmp_buf, vi);
            fo_arr[0] = toff;
            fl_arr[0] = ctx.tmp_buf.len - toff;
            var f_len: u32 = 1;
            var vj:    u32 = 0;
            while vj < en.vars_len && f_len < 16 {
                let vd = g_ast_variants[(en.vars_off + vj) as i64];
                if vd.has_payload {
                    var fi: u32 = 0;
                    while fi < vd.fields_len && f_len < 16 {
                        let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                        if !fl.is_pad {
                            var got = false;
                            var vo: i64 = 0; var vl: i64 = 0;
                            if vj == (vi as u32) {
                                var ii: u32 = 0;
                                while ii < sl.inits_len {
                                    let ini = g_ast_inits[(sl.inits_off + ii) as i64];
                                    if ast_span_eq(ini.name, fl.name) {
                                        let ok_v, o_v, l_v = vsmt_expr(ctx, ini.val);
                                        if !ok_v { return false, 0, 0; }
                                        got = true; vo = o_v; vl = l_v;
                                        break;
                                    }
                                    ii += 1;
                                }
                                if !got && fl.default_val != NO_ID {
                                    let ok_dv, o_dv, l_dv = vsmt_expr(ctx, fl.default_val);
                                    if !ok_dv { return false, 0, 0; }
                                    got = true; vo = o_dv; vl = l_dv;
                                }
                            }
                            if !got {
                                vo, vl = vsmt_struct_default_val(ctx, fl.type_id);
                            }
                            if vj == (vi as u32) && g_ast_types[fl.type_id as i64].kind == TY_INT {
                                vsmt_add_range_ovf(ctx, fl.type_id, vo, vl);
                            }
                            fo_arr[f_len as i64] = vo;
                            fl_arr[f_len as i64] = vl;
                            f_len += 1;
                        }
                        fi += 1;
                    }
                }
                vj += 1;
            }
            let f_off = ctx.sval_foff.len as u32;
            var ci_l: u32 = 0;
            while ci_l < f_len {
                ctx.sval_foff.push(fo_arr[ci_l as i64]);
                ctx.sval_flen.push(fl_arr[ci_l as i64]);
                ci_l += 1;
            }
            let s_o, s_l = vsmt_mk_struct_val(ctx, VN_ADT_TAG_BASE | adt_en, f_off, f_len);
            return true, s_o, s_l;
        }
        let ok_st, st_id = vn_is_scalar_struct(st_ty);
        if !ok_st {
            vsmt_set_fail(ctx, "SMT VC supports scalar-field struct literals");
            return false, 0, 0;
        }
        let sl = g_ast_slits[n.b as i64];
        let st = g_ast_structs[st_id as i64];
        var sp_o: i64 = 0;
        if sl.spread != NO_ID {
            let ok_sp, o_sp, _ = vsmt_expr(ctx, sl.spread);
            if !ok_sp || o_sp >= 0 { return false, 0, 0; }
            sp_o = o_sp;
        }
        var fo_arr: i64[8] = [0; 8];
        var fl_arr: i64[8] = [0; 8];
        var f_len:  u32    = 0;
        var fi:     u32    = 0;
        while fi < st.fields_len && f_len < 8 {
            let fl = g_ast_fields[(st.fields_off + fi) as i64];
            if !fl.is_pad {
                var got = false;
                var vo: i64 = 0; var vl: i64 = 0;
                var ii: u32 = 0;
                while ii < sl.inits_len {
                    let ini = g_ast_inits[(sl.inits_off + ii) as i64];
                    if ast_span_eq(ini.name, fl.name) {
                        let ok_v, o_v, l_v = vsmt_expr(ctx, ini.val);
                        if !ok_v { return false, 0, 0; }
                        got = true; vo, vl = vsmt_coerce_opt(ctx, o_v, l_v, fl.type_id);
                        break;
                    }
                    ii += 1;
                }
                if !got && sp_o < 0 {
                    let ok_sf, o_sf, l_sf = vsmt_struct_get_field(ctx, sp_o, fl.name);
                    if ok_sf { got = true; vo = o_sf; vl = l_sf; }
                }
                if !got && fl.default_val != NO_ID {
                    let ok_dv, o_dv, l_dv = vsmt_expr(ctx, fl.default_val);
                    if !ok_dv { return false, 0, 0; }
                    got = true; vo = o_dv; vl = l_dv;
                }
                if !got {
                    vo, vl = vsmt_struct_default_val(ctx, fl.type_id);
                }
                if g_ast_types[fl.type_id as i64].kind == TY_INT {
                    vsmt_add_range_ovf(ctx, fl.type_id, vo, vl);
                }
                fo_arr[f_len as i64] = vo;
                fl_arr[f_len as i64] = vl;
                f_len += 1;
            }
            fi += 1;
        }
        let f_off = ctx.sval_foff.len as u32;
        fi = 0;
        while fi < f_len { ctx.sval_foff.push(fo_arr[fi as i64]); ctx.sval_flen.push(fl_arr[fi as i64]); fi += 1; }
        let s_o, s_l = vsmt_mk_struct_val(ctx, st_id, f_off, f_len);
        if !ctx.in_spec {
            if !vsmt_emit_struct_invs(ctx, st_id, s_o, 1) { return false, 0, 0; }
        }
        return true, s_o, s_l;
    }
    if k == NK_ARRAYLIT && (n.flags & NF_FLAG1) == 0 {
        let ok_fa, fa_et, fa_sz = vn_fixed_arr_info(vsmt_node_ty(nid));
        if ok_fa && fa_sz > 0 && fa_sz <= 16 {
            let is_b = g_ast_types[fa_et as i64].kind == TY_BOOL;
            if (n.flags & NF_FLAG0) != 0 {
                let ok_e, eo, el = vsmt_expr(ctx, n.a);
                if !ok_e { return false, 0, 0; }
                vsmt_add_range_ovf(ctx, fa_et, eo, el);
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append(if is_b { "((as const (Array Int Bool)) " } else { "((as const (Array Int Int)) " });
                vsmt_append_slice(ctx.tmp_buf, eo, el);
                ctx.tmp_buf.push(')');
                return true, off, ctx.tmp_buf.len - off;
            } else if n.b == fa_sz {
                var cur_o = ctx.tmp_buf.len;
                ctx.tmp_buf.append(if is_b { "((as const (Array Int Bool)) false)" } else { "((as const (Array Int Int)) 0)" });
                var cur_l = ctx.tmp_buf.len - cur_o;
                var ei: i64 = 0;
                while ei < fa_sz {
                    let ok_e, eo, el = vsmt_expr(ctx, g_ast_node_ids[(n.a + (ei as u32)) as i64]);
                    if !ok_e { return false, 0, 0; }
                    vsmt_add_range_ovf(ctx, fa_et, eo, el);
                    let noff = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(store ");
                    vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
                    ctx.tmp_buf.push(' ');
                    sh_append_i64(ctx.tmp_buf, ei);
                    ctx.tmp_buf.push(' ');
                    vsmt_append_slice(ctx.tmp_buf, eo, el);
                    ctx.tmp_buf.push(')');
                    cur_o = noff; cur_l = ctx.tmp_buf.len - noff;
                    ei += 1;
                }
                return true, cur_o, cur_l;
            }
        }
    }
    if k == NK_INDEX {
        let spi = vsmt_resolve_or_mk_subslice(ctx, n.a);
        if spi >= 0 {
            let ok_i, io0, il0 = vsmt_expr(ctx, n.b);
            if !ok_i { return false, 0, 0; }
            let io, il = vsmt_opt_deref(ctx, io0, il0);
            vsmt_add_bounds_ovf(ctx, spi, io, il);
            let eio, eil = vsmt_slice_eff_idx(ctx, spi, io, il);
            let ety = vsmt_slice_elem_ty(ctx, spi);
            let ok_fs, fs_id = vn_is_flat_scalar_struct(ety);
            if ok_fs {
                let so, sl = vsmt_read_soa_elem(ctx, spi, fs_id, eio, eil);
                return true, so, sl;
            }
            let ao, al = vsmt_get_slice_arr(ctx, spi);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(select ");
            vsmt_append_slice(ctx.tmp_buf, ao, al);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, eio, eil);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        let ok_fa, _, fa_sz = vn_fixed_arr_expr_info(ctx.fn_id, ctx.sp_id, n.a);
        if ok_fa {
            let ok_a, ao, al = vsmt_expr(ctx, n.a);
            if !ok_a { return false, 0, 0; }
            let ok_i, io0, il0 = vsmt_expr(ctx, n.b);
            if !ok_i { return false, 0, 0; }
            let io, il = vsmt_opt_deref(ctx, io0, il0);
            let bo = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, io, il);
            ctx.tmp_buf.append(") (< ");
            vsmt_append_slice(ctx.tmp_buf, io, il);
            ctx.tmp_buf.push(' ');
            sh_append_i64(ctx.tmp_buf, fa_sz);
            ctx.tmp_buf.append("))");
            vsmt_add_cond_ovf(ctx, bo, ctx.tmp_buf.len - bo);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(select ");
            vsmt_append_slice(ctx.tmp_buf, ao, al);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, io, il);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "unsupported indexing target in SMT VC");
        return false, 0, 0;
    }
    if k == NK_QUANT {
        let ok_lo, loo, lol = vsmt_expr(ctx, n.a);
        if !ok_lo { return false, 0, 0; }
        let ok_hi, hio, hil = vsmt_expr(ctx, n.b);
        if !ok_hi { return false, 0, 0; }
        let qid = ctx.next_qid;
        ctx.next_qid += 1;
        let qvid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        ctx.qbinds.push(VsmtQBind { vid: qvid, name: n.text, qid: qid });
        let ok_bd, bdo, bdl = vsmt_expr(ctx, n.c);
        ctx.qbinds.pop();
        if !ok_bd { return false, 0, 0; }
        let is_ex = (n.flags & NF_FLAG0) != 0;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append(if is_ex { "(exists ((q_" } else { "(forall ((q_" });
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(if is_ex { " Int)) (and (<= " } else { " Int)) (=> (and (<= " });
        vsmt_append_slice(ctx.tmp_buf, loo, lol);
        ctx.tmp_buf.append(" q_");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.append(") (< q_");
        sh_append_i64(ctx.tmp_buf, qid);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, hio, hil);
        if is_ex {
            ctx.tmp_buf.append(") ");
        } else {
            ctx.tmp_buf.append(")) ");
        }
        vsmt_append_slice(ctx.tmp_buf, bdo, bdl);
        ctx.tmp_buf.append("))");
        return true, off, ctx.tmp_buf.len - off;
    }
    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let cname = ast_str(g_ast_nodes[n.a as i64].text);
            if sh_bytes_eq(cname, "old") && cd.args_len == 1 {
                let saved_in = ctx.in_spec;
                let saved_old = ctx.in_old;
                ctx.in_spec = true;
                ctx.in_old = true;
                let ok_o, oo, ol = vsmt_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
                ctx.in_spec = saved_in;
                ctx.in_old = saved_old;
                return ok_o, oo, ol;
            }
            if sh_bytes_eq(cname, "distinct") && cd.args_len == 2 {
                if ctx.call_arg_nids.len > 0 {
                    let pa_n = g_ast_node_ids[cd.args_off as i64];
                    let pb_n = g_ast_node_ids[(cd.args_off + 1) as i64];
                    let ok_d = vn_check_call_distinct(ctx.root_fn_id, ctx.root_sp_id, ctx.fn_id, ctx.call_arg_nids[..], pa_n, pb_n);
                    if ok_d {
                        let off = ctx.tmp_buf.len; ctx.tmp_buf.append("true"); return true, off, 4;
                    }
                    let sa = vsmt_ident_slice_param(ctx, pa_n);
                    let sb = vsmt_ident_slice_param(ctx, pb_n);
                    if sa >= 0 && sb >= 0 && vsmt_slice_root_slot(ctx, sa) == vsmt_slice_root_slot(ctx, sb) {
                        let sia = vsmt_find_sub_idx(ctx, sa);
                        let sib = vsmt_find_sub_idx(ctx, sb);
                        let oa_o = if sia >= 0 && ctx.sub_boffs[sia].len > 0 { ctx.sub_boffs[sia].off } else { -1 };
                        let oa_l = if sia >= 0 && ctx.sub_boffs[sia].len > 0 { ctx.sub_boffs[sia].len } else { 0 };
                        let ob_o = if sib >= 0 && ctx.sub_boffs[sib].len > 0 { ctx.sub_boffs[sib].off } else { -1 };
                        let ob_l = if sib >= 0 && ctx.sub_boffs[sib].len > 0 { ctx.sub_boffs[sib].len } else { 0 };
                        let off = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(or (<= (+ ");
                        if oa_l > 0 { vsmt_append_slice(ctx.tmp_buf, oa_o, oa_l); } else { ctx.tmp_buf.push('0'); }
                        ctx.tmp_buf.append(" p_"); sh_append_i64(ctx.tmp_buf, sa); ctx.tmp_buf.append("_len) ");
                        if ob_l > 0 { vsmt_append_slice(ctx.tmp_buf, ob_o, ob_l); } else { ctx.tmp_buf.push('0'); }
                        ctx.tmp_buf.append(") (<= (+ ");
                        if ob_l > 0 { vsmt_append_slice(ctx.tmp_buf, ob_o, ob_l); } else { ctx.tmp_buf.push('0'); }
                        ctx.tmp_buf.append(" p_"); sh_append_i64(ctx.tmp_buf, sb); ctx.tmp_buf.append("_len) ");
                        if oa_l > 0 { vsmt_append_slice(ctx.tmp_buf, oa_o, oa_l); } else { ctx.tmp_buf.push('0'); }
                        ctx.tmp_buf.append(") (= p_"); sh_append_i64(ctx.tmp_buf, sa);
                        ctx.tmp_buf.append("_len 0) (= p_"); sh_append_i64(ctx.tmp_buf, sb);
                        ctx.tmp_buf.append("_len 0))");
                        return true, off, ctx.tmp_buf.len - off;
                    }
                    let off = ctx.tmp_buf.len; ctx.tmp_buf.append("false"); return true, off, 5;
                }
                let off = ctx.tmp_buf.len; ctx.tmp_buf.append("true"); return true, off, 4;
            }
            if sh_bytes_eq(cname, "len") && cd.args_len == 1 {
                let spi = vsmt_resolve_or_mk_subslice(ctx, g_ast_node_ids[cd.args_off as i64]);
                if spi >= 0 {
                    let lo, ll = vsmt_get_slice_len(ctx, spi);
                    return true, lo, ll;
                }
            }
            let is_sc, ok_sc, sco, scl = vsmt_tr_spec_coll_call(ctx, cname, cd);
            if is_sc { return ok_sc, sco, scl; }
        }
        let is_cb, ok_cb, cbo, cbl = vsmt_tr_container_builtin(ctx, nid, false);
        if is_cb { return ok_cb, cbo, cbl; }
        let callee_fid = vsmt_resolve_callee_fn(nid);
        if callee_fid != NO_ID {
            let cf = g_ast_fns[callee_fid as i64];
            if vn_is_std_math_fn(cf) {
                let rty = vn_unwrap_ref(vsmt_node_ty(nid));
                if rty != NO_ID && rty < g_ast_types.len {
                    let rk = g_ast_types[rty as i64].kind;
                    let nm = ast_str(cf.name);
                    if (rk == TY_INT || rk == TY_FLT) && cd.args_len == 2 && (sh_bytes_eq(nm, "min") || sh_bytes_eq(nm, "max")) {
                        let ok_a, ao0, al0 = vsmt_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
                        let ok_b, bo0, bl0 = vsmt_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
                        if !ok_a || !ok_b { return false, 0, 0; }
                        let ao, al = vsmt_opt_deref(ctx, ao0, al0);
                        let bo, bl = vsmt_opt_deref(ctx, bo0, bl0);
                        let off = ctx.tmp_buf.len;
                        ctx.tmp_buf.append(if sh_bytes_eq(nm, "min") { "(ite (< " } else { "(ite (> " });
                        vsmt_append_slice(ctx.tmp_buf, bo, bl);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, ao, al);
                        ctx.tmp_buf.append(") ");
                        vsmt_append_slice(ctx.tmp_buf, bo, bl);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, ao, al);
                        ctx.tmp_buf.push(')');
                        return true, off, ctx.tmp_buf.len - off;
                    }
                    if (rk == TY_INT || rk == TY_FLT) && cd.args_len == 1 && sh_bytes_eq(nm, "abs") {
                        let ok_x, xo0, xl0 = vsmt_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
                        if !ok_x { return false, 0, 0; }
                        let xo, xl = vsmt_opt_deref(ctx, xo0, xl0);
                        if rk == TY_INT && vsmt_is_signed_storage(g_ast_types[rty as i64].storage) {
                            let lo_s = vsmt_int_lo_str(g_ast_types[rty as i64].storage);
                            if lo_s.len > 0 {
                                let co = ctx.tmp_buf.len;
                                ctx.tmp_buf.append("(> ");
                                vsmt_append_slice(ctx.tmp_buf, xo, xl);
                                ctx.tmp_buf.push(' ');
                                ctx.tmp_buf.append(lo_s);
                                ctx.tmp_buf.push(')');
                                vsmt_add_cond_ovf(ctx, co, ctx.tmp_buf.len - co);
                            }
                        }
                        let off = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(ite (< ");
                        vsmt_append_slice(ctx.tmp_buf, xo, xl);
                        ctx.tmp_buf.append(if rk == TY_FLT { " 0.0) (- " } else { " 0) (- " });
                        vsmt_append_slice(ctx.tmp_buf, xo, xl);
                        ctx.tmp_buf.append(") ");
                        vsmt_append_slice(ctx.tmp_buf, xo, xl);
                        ctx.tmp_buf.push(')');
                        return true, off, ctx.tmp_buf.len - off;
                    }
                    if (rk == TY_INT || rk == TY_FLT) && cd.args_len == 3 && sh_bytes_eq(nm, "clamp") {
                        let ok_x, xo0, xl0 = vsmt_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
                        let ok_l, lo0, ll0 = vsmt_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
                        let ok_h, ho0, hl0 = vsmt_expr(ctx, g_ast_node_ids[(cd.args_off + 2) as i64]);
                        if !ok_x || !ok_l || !ok_h { return false, 0, 0; }
                        let xo, xl = vsmt_opt_deref(ctx, xo0, xl0);
                        let lo, ll = vsmt_opt_deref(ctx, lo0, ll0);
                        let ho, hl = vsmt_opt_deref(ctx, ho0, hl0);
                        let off = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(ite (< ");
                        vsmt_append_slice(ctx.tmp_buf, xo, xl);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, lo, ll);
                        ctx.tmp_buf.append(") ");
                        vsmt_append_slice(ctx.tmp_buf, lo, ll);
                        ctx.tmp_buf.append(" (ite (< ");
                        vsmt_append_slice(ctx.tmp_buf, ho, hl);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, xo, xl);
                        ctx.tmp_buf.append(") ");
                        vsmt_append_slice(ctx.tmp_buf, ho, hl);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, xo, xl);
                        ctx.tmp_buf.append("))");
                        return true, off, ctx.tmp_buf.len - off;
                    }
                }
            }
            let is_proof_fn = (cf.flags2 & FNF2_PROOF) != 0;
            let is_opaque_fn = (cf.flags2 & FNF2_OPAQUE) != 0;
            let is_spec_inline = ((cf.flags & FNF_SPEC) != 0 && !is_proof_fn) ||
                                 ((cf.flags & FNF_PURE) != 0 && cf.contracts_len == 0 && !is_proof_fn);
            if is_spec_inline && (cf.flags & FNF_EXTERN) == 0 && cf.body != NO_ID {
                let csp = vsmt_find_primary_spec(callee_fid);
                let has_recv = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                               g_ast_nodes[n.a as i64].a != NO_ID && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0 &&
                               (cd.args_len + 1) == cf.params_len;
                let total_a = if has_recv { cd.args_len + 1 } else { cd.args_len };
                if vsmt_spec_fn_needs_inline(callee_fid, csp) {
                    let cbody = if csp != NO_ID { g_tc_specs[csp as i64].body } else { cf.body };
                    let amark = ctx.snap_stack.len;
                    var ai_i: u32 = 0;
                    while ai_i < total_a {
                        let an = if has_recv && ai_i == 0 { g_ast_nodes[n.a as i64].a }
                                 else { g_ast_node_ids[(cd.args_off + (if has_recv { ai_i - 1 } else { ai_i })) as i64] };
                        let pt = vsmt_param_type_id(callee_fid, csp, ai_i);
                        if vsmt_is_supported_slice(pt) {
                            let spi = vsmt_resolve_or_mk_subslice(ctx, an);
                            if spi < 0 {
                                ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                                vsmt_set_fail(ctx, "slice argument to spec fn must be a slice parameter");
                                return false, 0, 0;
                            }
                            ctx.snap_stack.push(VsmtBind { vid: 1, off: spi, len: 0 });
                        } else {
                            let ok_a, ao, al = vsmt_expr(ctx, an);
                            if !ok_a {
                                ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                                return false, 0, 0;
                            }
                            ctx.snap_stack.push(VsmtBind { vid: 0, off: ao, len: al });
                        }
                        ai_i += 1;
                    }
                    let old_fn = ctx.fn_id;
                    let old_sp = ctx.sp_id;
                    let old_in = ctx.in_spec;
                    let old_in_old = ctx.in_old;
                    let old_ov_len = ctx.param_ov.len;
                    let ov_save_mark = ctx.snap_stack.len;
                    var oi0: i64 = 0;
                    while oi0 < old_ov_len { ctx.snap_stack.push(ctx.param_ov[oi0]); oi0 += 1; }
                    ctx.param_ov.clear();
                    var k1: i64 = 0;
                    while k1 < total_a {
                        ctx.param_ov.push(ctx.snap_stack[amark + k1]);
                        k1 += 1;
                    }
                    let b_base, b_cnt = vsmt_snap_binds(ctx);
                    var keep_b: i64 = 0;
                    while keep_b < b_cnt && ((ctx.binds[keep_b].vid & 0xF0000000) == VSMT_SYN_SLICE_BASE ||
                                 (ctx.binds[keep_b].vid & 0xF0000000) == VSMT_SYN_LEN_BASE ||
                                 (ctx.binds[keep_b].vid & 0xF0000000) == VSMT_SYN_SOA_BASE) { keep_b += 1; }
                    if ctx.binds.len > keep_b { ctx.binds.pop_n(ctx.binds.len - keep_b); }
                    ctx.fn_id = callee_fid;
                    ctx.sp_id = csp;
                    ctx.in_spec = true;
                    ctx.in_old = false;
                    let old_db = ctx.defer_base;
                    let old_cb = ctx.cont_base;
                    ctx.defer_base = ctx.defer_stack.len;
                    ctx.cont_base = ctx.cont_blk.len;
                    let ok_cb, has_cb, ro_cb, rl_cb = vsmt_block_value(ctx, cbody, 0);
                    ctx.defer_base = old_db;
                    ctx.cont_base = old_cb;
                    ctx.fn_id = old_fn;
                    ctx.sp_id = old_sp;
                    ctx.in_spec = old_in;
                    ctx.in_old = old_in_old;
                    vsmt_restore_binds(ctx, b_base, b_cnt, true);
                    ctx.param_ov.clear();
                    oi0 = 0;
                    while oi0 < old_ov_len { ctx.param_ov.push(ctx.snap_stack[ov_save_mark + oi0]); oi0 += 1; }
                    ctx.snap_stack.pop_n(ctx.snap_stack.len - amark);
                    if !ok_cb || !has_cb { return false, 0, 0; }
                    return true, ro_cb, rl_cb;
                }
                let check_pure_ok = !ctx.in_spec && (cf.flags & FNF_SPEC) == 0;
                if total_a == 0 {
                    if check_pure_ok {
                        let oko = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("spec_ok_");
                        sh_append_i64(ctx.tmp_buf, callee_fid);
                        vsmt_add_cond_ovf(ctx, oko, ctx.tmp_buf.len - oko);
                    }
                    let off = ctx.tmp_buf.len;
                    let use_uf_0 = is_opaque_fn && !vsmt_is_revealed(ctx, callee_fid);
                    ctx.tmp_buf.append(if use_uf_0 { "spec_uf_" } else { "spec_" });
                    sh_append_i64(ctx.tmp_buf, callee_fid);
                    let rlen_0 = ctx.tmp_buf.len - off;
                    if is_opaque_fn {
                        ctx.uf_app_fids.push(callee_fid);
                        ctx.uf_app_args.push(VsmtBind { vid: 0, off: 0, len: 0 });
                        ctx.uf_arg_cnt.push(0);
                        ctx.uf_arg_o0.push(0); ctx.uf_arg_l0.push(0);
                        ctx.uf_arg_o1.push(0); ctx.uf_arg_l1.push(0);
                        ctx.uf_arg_o2.push(0); ctx.uf_arg_l2.push(0);
                        if !use_uf_0 {
                            vsmt_emit_reveal_eq(ctx, callee_fid, 0, 0);
                        }
                    }
                    return true, off, rlen_0;
                }
                let arg_mark = ctx.snap_stack.len;
                var ai: u32 = 0;
                while ai < total_a {
                    let an = if has_recv && ai == 0 { g_ast_nodes[n.a as i64].a }
                             else { g_ast_node_ids[(cd.args_off + (if has_recv { ai - 1 } else { ai })) as i64] };
                    let pt = vsmt_param_type_id(callee_fid, csp, ai);
                    if vsmt_is_supported_slice(pt) {
                        let spi = vsmt_resolve_or_mk_subslice(ctx, an);
                        if spi < 0 {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - arg_mark);
                            vsmt_set_fail(ctx, "slice argument to spec fn must be a slice parameter");
                            return false, 0, 0;
                        }
                        let ao, al = vsmt_get_slice_arr(ctx, spi);
                        let sub_i = vsmt_find_sub_idx(ctx, spi);
                        var lo_s: i64 = 0; var ll_s: i64 = 0;
                        if sub_i >= 0 && ctx.sub_slens[sub_i].len > 0 {
                            lo_s = ctx.sub_slens[sub_i].off; ll_s = ctx.sub_slens[sub_i].len;
                        } else {
                            lo_s, ll_s = vsmt_get_slice_len(ctx, spi);
                        }
                        let aoff = ctx.tmp_buf.len;
                        vsmt_append_slice(ctx.tmp_buf, ao, al);
                        ctx.tmp_buf.push(' ');
                        if sub_i >= 0 && ctx.sub_boffs[sub_i].len > 0 {
                            vsmt_append_slice(ctx.tmp_buf, ctx.sub_boffs[sub_i].off, ctx.sub_boffs[sub_i].len);
                        } else {
                            ctx.tmp_buf.push('0');
                        }
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, lo_s, ll_s);
                        ctx.snap_stack.push(VsmtBind { vid: ai, off: aoff, len: ctx.tmp_buf.len - aoff });
                    } else {
                        let ok_fs, _ = vn_is_flat_scalar_struct(vn_unwrap_ref(pt));
                        let ok_a, ao, al = vsmt_expr(ctx, an);
                        if !ok_a {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - arg_mark);
                            return false, 0, 0;
                        }
                        if ok_fs && ao < 0 {
                            let sv = ctx.svals[((-ao) - 1) as i64];
                            let aoff = ctx.tmp_buf.len;
                            var fi_s: u32 = 0;
                            while fi_s < sv.f_len {
                                if fi_s > 0 { ctx.tmp_buf.push(' '); }
                                let fpos = (sv.f_off + fi_s) as i64;
                                vsmt_append_slice(ctx.tmp_buf, ctx.sval_foff[fpos], ctx.sval_flen[fpos]);
                                fi_s += 1;
                            }
                            ctx.snap_stack.push(VsmtBind { vid: ai, off: aoff, len: ctx.tmp_buf.len - aoff });
                        } else {
                            ctx.snap_stack.push(VsmtBind { vid: ai, off: ao, len: al });
                        }
                    }
                    ai += 1;
                }
                // S-020: Calling a runtime `pure fn` from a body MUST enforce its overflow/div/bounds safety predicate!
                if check_pure_ok {
                    let oko = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(spec_ok_");
                    sh_append_i64(ctx.tmp_buf, callee_fid);
                    var bi_ok: i64 = arg_mark;
                    while bi_ok < ctx.snap_stack.len {
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, ctx.snap_stack[bi_ok].off, ctx.snap_stack[bi_ok].len);
                        bi_ok += 1;
                    }
                    ctx.tmp_buf.push(')');
                    vsmt_add_cond_ovf(ctx, oko, ctx.tmp_buf.len - oko);
                }
                let args_str_off = ctx.tmp_buf.len;
                var bi_a: i64 = arg_mark;
                while bi_a < ctx.snap_stack.len {
                    ctx.tmp_buf.push(' ');
                    vsmt_append_slice(ctx.tmp_buf, ctx.snap_stack[bi_a].off, ctx.snap_stack[bi_a].len);
                    bi_a += 1;
                }
                let args_str_len = ctx.tmp_buf.len - args_str_off;
                let off = ctx.tmp_buf.len;
                let use_uf_c = is_opaque_fn && !vsmt_is_revealed(ctx, callee_fid);
                ctx.tmp_buf.append(if use_uf_c { "(spec_uf_" } else { "(spec_" });
                sh_append_i64(ctx.tmp_buf, callee_fid);
                vsmt_append_slice(ctx.tmp_buf, args_str_off, args_str_len);
                ctx.tmp_buf.push(')');
                let rlen_c = ctx.tmp_buf.len - off;
                if is_opaque_fn {
                    var ao0: i64 = 0; var al0: i64 = 0;
                    var ao1: i64 = 0; var al1: i64 = 0;
                    var ao2: i64 = 0; var al2: i64 = 0;
                    if cd.args_len >= 1 { ao0 = ctx.snap_stack[arg_mark].off; al0 = ctx.snap_stack[arg_mark].len; }
                    if cd.args_len >= 2 { ao1 = ctx.snap_stack[arg_mark + 1].off; al1 = ctx.snap_stack[arg_mark + 1].len; }
                    if cd.args_len >= 3 { ao2 = ctx.snap_stack[arg_mark + 2].off; al2 = ctx.snap_stack[arg_mark + 2].len; }
                    ctx.uf_app_fids.push(callee_fid);
                    ctx.uf_app_args.push(VsmtBind { vid: cd.args_len, off: args_str_off, len: args_str_len });
                    ctx.uf_arg_cnt.push(cd.args_len);
                    ctx.uf_arg_o0.push(ao0); ctx.uf_arg_l0.push(al0);
                    ctx.uf_arg_o1.push(ao1); ctx.uf_arg_l1.push(al1);
                    ctx.uf_arg_o2.push(ao2); ctx.uf_arg_l2.push(al2);
                    if !use_uf_c {
                        vsmt_emit_reveal_eq(ctx, callee_fid, args_str_off, args_str_len);
                    }
                    let blim_u = ctx.broadcast_fns.len;
                    var bui: i64 = 0;
                    while bui < blim_u {
                        let bfid_u = ctx.broadcast_fns[bui];
                        if bfid_u < g_ast_fns.len && g_ast_fns[bfid_u as i64].params_len == cd.args_len {
                            vsmt_instantiate_broadcast(ctx, bfid_u, cd.args_len, ao0, al0, ao1, al1, ao2, al2);
                        }
                        bui += 1;
                    }
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - arg_mark);
                return true, off, rlen_c;
            }
            // Modular Interprocedural Contract Composition (`requires` + `decreases` + S-017 havoc + `ensures`)
            let ok_mc, mco, mcl = vsmt_tr_modular_call(ctx, nid, false);
            if ok_mc { return true, mco, mcl; }
            if !ctx.ok { return false, 0, 0; }
        }
        vsmt_set_fail(ctx, "unsupported function call in SMT VC");
        return false, 0, 0;
    }
    if k == NK_UNARY {
        let ok_s, so0, sl0 = vsmt_expr(ctx, n.a);
        if !ok_s { return false, 0, 0; }
        if n.op == TK_MINUS {
            let so, sl = vsmt_opt_deref(ctx, so0, sl0);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(- ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.push(')');
            let len = ctx.tmp_buf.len - off;
            if !vsmt_ast_is_flt(ctx, nid) && !vsmt_ast_is_flt(ctx, n.a) {
                vsmt_add_range_ovf(ctx, vsmt_node_ty(nid), off, len);
            }
            return true, off, len;
        }
        if n.op == TK_NOT {
            let so, sl = vsmt_opt_cond(ctx, so0, sl0);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(not ");
            vsmt_append_slice(ctx.tmp_buf, so, sl);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        if n.op == TK_BITNOT {
            let so, sl = vsmt_opt_deref(ctx, so0, sl0);
            var ut0 = vsmt_node_ty(nid);
            if ut0 == NO_ID { ut0 = vsmt_node_ty(n.a); }
            if ut0 == NO_ID { ut0 = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a); }
            let ut = vn_unwrap_ref(ut0);
            if ut != NO_ID && ut < g_ast_types.len && g_ast_types[ut as i64].kind == TY_INT {
                let st = g_ast_types[ut as i64].storage;
                let off = ctx.tmp_buf.len;
                if vsmt_is_signed_storage(st) {
                    ctx.tmp_buf.append("(- (- 1) ");
                } else {
                    if vsmt_is_unsigned_bv_type(ut) {
                        let width = vsmt_int_bit_width(ut);
                        ctx.tmp_buf.append("(bv2int (bvnot ");
                        vsmt_emit_unsigned_bv_arg(ctx, width, so, sl);
                        ctx.tmp_buf.append("))");
                        return true, off, ctx.tmp_buf.len - off;
                    }
                    ctx.tmp_buf.append("(- ");
                    ctx.tmp_buf.append(vsmt_int_hi_str(st));
                    ctx.tmp_buf.push(' ');
                }
                vsmt_append_slice(ctx.tmp_buf, so, sl);
                ctx.tmp_buf.push(')');
                return true, off, ctx.tmp_buf.len - off;
            }
        }
        vsmt_set_fail(ctx, "unsupported unary operator in SMT VC");
        return false, 0, 0;
    }
    if k == NK_ASCAST {
        let ok_s, so0, sl0 = vsmt_expr(ctx, n.a);
        if !ok_s { return false, 0, 0; }
        let so, sl = vsmt_opt_deref(ctx, so0, sl0);
        let dt = vn_cast_dst_ty(nid);
        if dt != NO_ID && dt < g_ast_types.len && g_ast_types[dt as i64].kind == TY_INT {
            if (n.flags & NF_FLAG0) != 0 {
                let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
                let ok_w, wo, wl = vsmt_wrap_cast_int(ctx, so, sl, st_ty, dt);
                if ok_w { return true, wo, wl; }
                vsmt_set_fail(ctx, "unsupported wrapping cast in SMT VC");
                return false, 0, 0;
            }
            let d_st = g_ast_types[dt as i64].storage;
            if d_st == IS_MATH_INT {
                return true, so, sl;
            }
            if d_st == IS_MATH_NAT {
                let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
                let s_nonneg = st_ty != NO_ID && st_ty < g_ast_types.len &&
                    g_ast_types[st_ty as i64].kind == TY_INT &&
                    (g_ast_types[st_ty as i64].storage == IS_U8 ||
                     g_ast_types[st_ty as i64].storage == IS_U16 ||
                     g_ast_types[st_ty as i64].storage == IS_U32 ||
                     g_ast_types[st_ty as i64].storage == IS_U64 ||
                     g_ast_types[st_ty as i64].storage == IS_MATH_NAT);
                if !s_nonneg {
                    let nno = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(<= 0 ");
                    vsmt_append_slice(ctx.tmp_buf, so, sl);
                    ctx.tmp_buf.push(')');
                    vsmt_add_loop_vc(ctx, ctx.path_o, ctx.path_l, nno, ctx.tmp_buf.len - nno);
                }
                return true, so, sl;
            }
            if ctx.in_spec {
                let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
                let ok_db, dlo, dhi = vn_storage_bounds(d_st);
                var ok_widen = false;
                if ok_db && st_ty != NO_ID && st_ty < g_ast_types.len && g_ast_types[st_ty as i64].kind == TY_INT {
                    let ok_sb, slo, shi = vn_storage_bounds(g_ast_types[st_ty as i64].storage);
                    if ok_sb && !i128_lt(slo, dlo) && !i128_gt(shi, dhi) { ok_widen = true; }
                }
                if !ok_widen {
                    vsmt_set_fail(ctx, "narrowing or sign-changing cast inside contract spec is unsupported");
                    return false, 0, 0;
                }
            }
            vsmt_add_range_ovf(ctx, dt, so, sl);
            return true, so, sl;
        }
        if dt != NO_ID && dt < g_ast_types.len && g_ast_types[dt as i64].kind == TY_FLT {
            let st_ty = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a);
            if st_ty != NO_ID && st_ty < g_ast_types.len {
                let stk = g_ast_types[st_ty as i64].kind;
                if stk == TY_FLT { return true, so, sl; }
                if stk == TY_INT {
                    let off = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(to_real ");
                    vsmt_append_slice(ctx.tmp_buf, so, sl);
                    ctx.tmp_buf.push(')');
                    return true, off, ctx.tmp_buf.len - off;
                }
            }
        }
        vsmt_set_fail(ctx, "unsupported cast in SMT VC");
        return false, 0, 0;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_QQUESTION {
            let ok_l, lo0, ll0 = vsmt_expr(ctx, n.a);
            if !ok_l { return false, 0, 0; }
            if !vsmt_is_opt_val(ctx, lo0) { return true, lo0, ll0; }
            let sv_l = ctx.svals[((-lo0) - 1) as i64];
            let iso = ctx.sval_foff[sv_l.f_off as i64];
            let isl = ctx.sval_flen[sv_l.f_off as i64];
            let lvo = ctx.sval_foff[(sv_l.f_off + 1) as i64];
            let lvl = ctx.sval_flen[(sv_l.f_off + 1) as i64];
            let old_po, old_pl = vsmt_push_path(ctx, iso, isl, true);
            let ok_r, ro0, rl0 = vsmt_expr(ctx, n.b);
            ctx.path_o = old_po; ctx.path_l = old_pl;
            if !ok_r { return false, 0, 0; }
            if vsmt_is_opt_val(ctx, ro0) {
                let mo, ml = vsmt_mk_ite_val(ctx, iso, isl, lo0, ll0, ro0, rl0);
                return true, mo, ml;
            }
            let mo, ml = vsmt_mk_ite_val(ctx, iso, isl, lvo, lvl, ro0, rl0);
            return true, mo, ml;
        }
        if op == TK_ANDAND || op == TK_OROR {
            let ok_l, lo0, ll0 = vsmt_expr(ctx, n.a);
            if !ok_l { return false, 0, 0; }
            let lo, ll = vsmt_opt_cond(ctx, lo0, ll0);
            let old_po, old_pl = vsmt_push_path(ctx, lo, ll, op == TK_OROR);
            let ok_r, ro0, rl0 = vsmt_expr(ctx, n.b);
            ctx.path_o = old_po; ctx.path_l = old_pl;
            if !ok_r { return false, 0, 0; }
            let ro, rl = vsmt_opt_cond(ctx, ro0, rl0);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.push('(');
            ctx.tmp_buf.append(if op == TK_ANDAND { "and " } else { "or " });
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        if op == TK_EQ || op == TK_NEQ {
            let l_null = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_NULLLIT;
            let r_null = n.b != NO_ID && g_ast_nodes[n.b as i64].kind == NK_NULLLIT;
            if l_null && r_null {
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append(if op == TK_EQ { "true" } else { "false" });
                return true, off, ctx.tmp_buf.len - off;
            }
            if r_null {
                let ok_l, lo0, _ = vsmt_expr(ctx, n.a);
                if !ok_l { return false, 0, 0; }
                if vsmt_is_opt_val(ctx, lo0) {
                    let iso, isl = vsmt_opt_is_some(ctx, lo0);
                    if op == TK_NEQ { return true, iso, isl; }
                    let off = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(not ");
                    vsmt_append_slice(ctx.tmp_buf, iso, isl);
                    ctx.tmp_buf.push(')');
                    return true, off, ctx.tmp_buf.len - off;
                }
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append(if op == TK_NEQ { "true" } else { "false" });
                return true, off, ctx.tmp_buf.len - off;
            }
            if l_null {
                let ok_r, ro0, _ = vsmt_expr(ctx, n.b);
                if !ok_r { return false, 0, 0; }
                if vsmt_is_opt_val(ctx, ro0) {
                    let iso, isl = vsmt_opt_is_some(ctx, ro0);
                    if op == TK_NEQ { return true, iso, isl; }
                    let off = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(not ");
                    vsmt_append_slice(ctx.tmp_buf, iso, isl);
                    ctx.tmp_buf.push(')');
                    return true, off, ctx.tmp_buf.len - off;
                }
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append(if op == TK_NEQ { "true" } else { "false" });
                return true, off, ctx.tmp_buf.len - off;
            }
            let ok_l, lo0, ll0 = vsmt_expr(ctx, n.a);
            if !ok_l { return false, 0, 0; }
            let ok_r, ro0, rl0 = vsmt_expr(ctx, n.b);
            if !ok_r { return false, 0, 0; }
            let l_opt = vsmt_is_opt_val(ctx, lo0);
            let r_opt = vsmt_is_opt_val(ctx, ro0);
            var lo = lo0; var ll = ll0;
            var ro = ro0; var rl = rl0;
            if l_opt && !r_opt { lo, ll = vsmt_opt_deref(ctx, lo0, ll0); }
            else if r_opt && !l_opt { ro, rl = vsmt_opt_deref(ctx, ro0, rl0); }
            if lo < 0 && ro < 0 {
                let ok_eq, eqo, eql = vsmt_mk_struct_eq(ctx, lo, ro, op == TK_NEQ);
                if ok_eq { return true, eqo, eql; }
                vsmt_set_fail(ctx, "unsupported composite equality in SMT VC");
                return false, 0, 0;
            }
            let off = ctx.tmp_buf.len;
            if op == TK_NEQ { ctx.tmp_buf.append("(not "); }
            ctx.tmp_buf.append("(= ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            if op == TK_NEQ { ctx.tmp_buf.push(')'); }
            return true, off, ctx.tmp_buf.len - off;
        }
        let ok_l, lo0, ll0 = vsmt_expr(ctx, n.a);
        if !ok_l { return false, 0, 0; }
        let ok_r, ro0, rl0 = vsmt_expr(ctx, n.b);
        if !ok_r { return false, 0, 0; }
        let lo, ll = vsmt_opt_deref(ctx, lo0, ll0);
        let ro, rl = vsmt_opt_deref(ctx, ro0, rl0);
        if op == TK_PLUS || op == TK_MINUS || op == TK_MUL {
            let is_flt_op = vsmt_ast_is_flt(ctx, nid) || vsmt_ast_is_flt(ctx, n.a) || vsmt_ast_is_flt(ctx, n.b);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.push('(');
            if op == TK_PLUS { ctx.tmp_buf.push('+'); }
            else if op == TK_MINUS { ctx.tmp_buf.push('-'); }
            else { ctx.tmp_buf.push('*'); }
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            let len = ctx.tmp_buf.len - off;
            if !is_flt_op {
                vsmt_add_range_ovf(ctx, vsmt_node_ty(nid), off, len);
            }
            return true, off, len;
        }
        if op == TK_DIV || op == TK_MOD {
            let is_flt_op = vsmt_ast_is_flt(ctx, nid) || vsmt_ast_is_flt(ctx, n.a) || vsmt_ast_is_flt(ctx, n.b);
            if is_flt_op {
                if op == TK_MOD {
                    vsmt_set_fail(ctx, "floating-point modulo is unsupported in SMT VC");
                    return false, 0, 0;
                }
                let nzo = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(not (= ");
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.append(" 0.0))");
                vsmt_add_cond_ovf(ctx, nzo, ctx.tmp_buf.len - nzo);
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(/ ");
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.push(')');
                return true, off, ctx.tmp_buf.len - off;
            }
            vsmt_add_div_ovf(ctx, vsmt_node_ty(nid), lo, ll, ro, rl);
            let off = ctx.tmp_buf.len;
            if op == TK_MOD {
                // SMT-LIB `(mod a b)` is already Euclidean (`0 <= r < |b|`), matching `docs/k_spec.md` and runtime `%`.
                ctx.tmp_buf.append("(mod ");
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.push(')');
                return true, off, ctx.tmp_buf.len - off;
            }
            ctx.tmp_buf.append("(ite (>= ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(" 0) (div ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append(") (- (div (- ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(") ");
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append(")))");
            return true, off, ctx.tmp_buf.len - off;
        }
        if op == TK_SHL || op == TK_SHR {
            var dt0 = vsmt_node_ty(nid);
            if dt0 == NO_ID { dt0 = vsmt_node_ty(n.a); }
            if dt0 == NO_ID { dt0 = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a); }
            let dt = vn_unwrap_ref(dt0);
            let bw = vsmt_int_bit_width(dt);
            let sh_o = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append(") (< ");
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(' ');
            sh_append_i64(ctx.tmp_buf, bw);
            ctx.tmp_buf.append("))");
            vsmt_add_cond_ovf(ctx, sh_o, ctx.tmp_buf.len - sh_o);
            if vsmt_is_unsigned_bv_type(dt) {
                let off = vsmt_emit_unsigned_bv_bin(ctx, if op == TK_SHL { "bvshl" } else { "bvlshr" },
                                                    bw, lo, ll, ro, rl);
                return true, off, ctx.tmp_buf.len - off;
            }
            let is_c, cv = vsmt_ast_const_i64(n.b);
            if is_c && cv >= 0 && cv < bw && cv <= 62 {
                let pow2 = (1 as u64) << (cv as u64);
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append(if op == TK_SHL { "(* " } else { "(div " });
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.push(' ');
                sh_append_u64(ctx.tmp_buf, pow2);
                ctx.tmp_buf.push(')');
                let len = ctx.tmp_buf.len - off;
                if op == TK_SHL { vsmt_add_range_ovf(ctx, dt, off, len); }
                return true, off, len;
            }
            // V19 (S-028): Variable shift with bounded exact case-chain (k in 0..7) + monotone non-negative range axioms!
            let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, dt);
            if !ok_f { return false, 0, 0; }
            let ax_o = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and ");
            if op == TK_SHR {
                ctx.tmp_buf.append("(=> (and (<= 0 ");
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.append(") (<= 0 ");
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.append(")) (and (<= 0 ");
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.append(") (<= ");
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.append(")))");
            } else {
                ctx.tmp_buf.append("(=> (and (<= 0 ");
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.append(") (<= 0 ");
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.append(")) (<= ");
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.append("))");
            }
            var sk: i64 = 0;
            while sk < 8 && sk < bw {
                let p2 = (1 as u64) << (sk as u64);
                ctx.tmp_buf.append(" (=> (= ");
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.push(' ');
                sh_append_i64(ctx.tmp_buf, sk);
                ctx.tmp_buf.append(") (= ");
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.append(if op == TK_SHL { " (* " } else { " (div " });
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.push(' ');
                sh_append_u64(ctx.tmp_buf, p2);
                ctx.tmp_buf.append(")))");
                sk += 1;
            }
            ctx.tmp_buf.push(')');
            vsmt_add_scope_fact(ctx, ax_o, ctx.tmp_buf.len - ax_o);
            if op == TK_SHL { vsmt_add_range_ovf(ctx, dt, fo, fl); }
            return true, fo, fl;
        }
        if op == TK_BITAND {
            let is_c, cv = vsmt_ast_const_i64(n.b);
            if is_c && cv == 0 {
                let off = ctx.tmp_buf.len; ctx.tmp_buf.push('0');
                return true, off, 1;
            }
            var bt0 = vsmt_node_ty(nid);
            if bt0 == NO_ID { bt0 = vsmt_node_ty(n.a); }
            if bt0 == NO_ID { bt0 = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a); }
            let bt = vn_unwrap_ref(bt0);
            if vsmt_is_unsigned_bv_type(bt) {
                let width = vsmt_int_bit_width(bt);
                let off = vsmt_emit_unsigned_bv_bin(ctx, "bvand", width, lo, ll, ro, rl);
                return true, off, ctx.tmp_buf.len - off;
            }
            if is_c && cv > 0 {
                let p = (cv as u64) + 1;
                if p <= ((1 as u64) << 62) && (p & (p - 1)) == 0 {
                    let off = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(mod ");
                    vsmt_append_slice(ctx.tmp_buf, lo, ll);
                    ctx.tmp_buf.push(' ');
                    sh_append_u64(ctx.tmp_buf, p);
                    ctx.tmp_buf.push(')');
                    return true, off, ctx.tmp_buf.len - off;
                }
                let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, vsmt_node_ty(nid));
                if !ok_f { return false, 0, 0; }
                let ax_o = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(and (<= 0 ");
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.append(") (<= ");
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.push(' ');
                sh_append_i64(ctx.tmp_buf, cv);
                ctx.tmp_buf.append(") (=> (<= 0 ");
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.append(") (<= ");
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.append(")))");
                vsmt_add_scope_fact(ctx, ax_o, ctx.tmp_buf.len - ax_o);
                return true, fo, fl;
            }
            // V23 (S-033): Exact bitmask range axioms `m >= 0 => 0 <= (x & m) <= m` (and symmetric)
            let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, vsmt_node_ty(nid));
            if !ok_f { return false, 0, 0; }
            let ax_o = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and (=> (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(") (and (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.append(") (<= ");
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append("))) (=> (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append(") (and (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.append(") (<= ");
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append("))))");
            vsmt_add_scope_fact(ctx, ax_o, ctx.tmp_buf.len - ax_o);
            return true, fo, fl;
        }
        if op == TK_BITOR || op == TK_XOR {
            let is_c, cv = vsmt_ast_const_i64(n.b);
            if is_c && cv == 0 { return true, lo, ll; }
            if op == TK_XOR && ll == rl && sh_bytes_eq(ctx.tmp_buf[lo..(lo + ll)], ctx.tmp_buf[ro..(ro + rl)]) {
                let off = ctx.tmp_buf.len; ctx.tmp_buf.push('0');
                return true, off, 1;
            }
            var bt0 = vsmt_node_ty(nid);
            if bt0 == NO_ID { bt0 = vsmt_node_ty(n.a); }
            if bt0 == NO_ID { bt0 = vn_spec_expr_ty(ctx.fn_id, ctx.sp_id, n.a); }
            let bt = vn_unwrap_ref(bt0);
            if vsmt_is_unsigned_bv_type(bt) {
                let width = vsmt_int_bit_width(bt);
                let off = vsmt_emit_unsigned_bv_bin(ctx, if op == TK_BITOR { "bvor" } else { "bvxor" },
                                                    width, lo, ll, ro, rl);
                return true, off, ctx.tmp_buf.len - off;
            }
            let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, vsmt_node_ty(nid));
            if !ok_f { return false, 0, 0; }
            let ax_o = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(=> (and (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(") (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append(")) (and (<= 0 ");
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.append(") (<= ");
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.append(" (+ ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.append("))");
            if op == TK_BITOR {
                ctx.tmp_buf.append(" (<= ");
                vsmt_append_slice(ctx.tmp_buf, lo, ll);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.append(") (<= ");
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, fo, fl);
                ctx.tmp_buf.push(')');
            }
            ctx.tmp_buf.append("))");
            vsmt_add_scope_fact(ctx, ax_o, ctx.tmp_buf.len - ax_o);
            return true, fo, fl;
        }
        if op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.push('(');
            if op == TK_LT { ctx.tmp_buf.push('<'); }
            else if op == TK_LTEQ { ctx.tmp_buf.append("<="); }
            else if op == TK_GT { ctx.tmp_buf.push('>'); }
            else { ctx.tmp_buf.append(">="); }
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "unsupported binary operator in SMT VC");
        return false, 0, 0;
    }
    if k == NK_IFEXPR && n.c != NO_ID {
        let ok_c, co0, cl0 = vsmt_expr(ctx, n.a);
        if !ok_c { return false, 0, 0; }
        let co, cl = vsmt_opt_cond(ctx, co0, cl0);
        let sbase, scnt = vsmt_snap_binds(ctx);
        let old_po, old_pl = vsmt_push_path(ctx, co, cl, false);
        let ok_t, has_t, to0, tl0 = vsmt_stmt_or_expr(ctx, n.b);
        var to = to0; var tl = tl0;
        if ok_t && has_t { to, tl = vsmt_coerce_opt(ctx, to0, tl0, vsmt_node_ty(nid)); }
        let sb_then, _ = vsmt_snap_binds(ctx);
        vsmt_restore_binds(ctx, sbase, scnt, false);
        ctx.path_o = old_po;
        ctx.path_l = old_pl;
        if !ok_t || !has_t {
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
            vsmt_set_fail(ctx, "unsupported if/else value in SMT VC");
            return false, 0, 0;
        }
        let _, _ = vsmt_push_path(ctx, co, cl, true);
        let ok_e, has_e, eo0, el0 = vsmt_stmt_or_expr(ctx, n.c);
        var eo = eo0; var el = el0;
        if ok_e && has_e { eo, el = vsmt_coerce_opt(ctx, eo0, el0, vsmt_node_ty(nid)); }
        ctx.path_o = old_po;
        ctx.path_l = old_pl;
        if !ok_e || !has_e {
            vsmt_restore_binds(ctx, sbase, scnt, true);
            vsmt_set_fail(ctx, "unsupported if/else value in SMT VC");
            return false, 0, 0;
        }
        var bi_if: i64 = 0;
        while bi_if < scnt {
            let tb = ctx.snap_stack[sb_then + bi_if];
            let eb = ctx.binds[bi_if];
            if tb.off != eb.off || tb.len != eb.len {
                let mo_b, ml_b = vsmt_mk_ite_val(ctx, co, cl, tb.off, tb.len, eb.off, eb.len);
                ctx.binds[bi_if].off = mo_b;
                ctx.binds[bi_if].len = ml_b;
            }
            bi_if += 1;
        }
        ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
        let mo, ml = vsmt_mk_ite_val(ctx, co, cl, to, tl, eo, el);
        return true, mo, ml;
    }
    if k == NK_MATCHEXPR {
        let ok_s, so, sl = vsmt_expr(ctx, n.a);
        if !ok_s || n.c == 0 { return false, 0, 0; }
        let scr_ty = vsmt_node_ty(n.a);
        let scr_is_en, scr_en_id = vn_is_fieldless_enum(scr_ty);
        var is_adt_scr, adt_en_id = vn_is_scalar_adt_enum(scr_ty);
        if !is_adt_scr && so < 0 {
            let s_st = ctx.svals[((-so) - 1) as i64].st_id;
            if (s_st & VN_ADT_TAG_BASE) != 0 {
                is_adt_scr = true;
                adt_en_id = s_st & 0x7FFFFFFF;
            }
        }
        var cmp_o = so; var cmp_l = sl;
        if is_adt_scr && so < 0 {
            let asv = ctx.svals[((-so) - 1) as i64];
            cmp_o = ctx.sval_foff[asv.f_off as i64];
            cmp_l = ctx.sval_flen[asv.f_off as i64];
        }
        let sbase, scnt = vsmt_snap_binds(ctx);
        let old_po = ctx.path_o; let old_pl = ctx.path_l;
        let arm_mark = ctx.snap_stack.len; // pairs of (cond_bind, val_bind)
        var pm_o: i64 = 0; var pm_l: i64 = 0;
        var has_wild = false;
        var wo: i64 = 0; var wl: i64 = 0;
        var ai: u32 = 0;
        while ai < n.c {
            let aidx = (n.b + ai) as i64;
            let arm = g_ast_arms[aidx];
            var ac_o:   i64 = 0; var ac_l: i64 = 0;
            var arm_vi: i32 = -1;
            if arm.is_wildcard {
                has_wild = true;
            } else {
                var pi: u32 = 0;
                while pi < arm.items_len {
                    let pit = g_ast_patitems[(arm.items_off + pi) as i64];
                    var ok_lo = false;
                    var lo_o: i64 = 0; var lo_l: i64 = 0;
                    if (scr_is_en || is_adt_scr) && pit.hi == NO_ID && pit.lo != NO_ID && g_ast_nodes[pit.lo as i64].kind == NK_IDENT {
                        let ev_i = vn_find_enum_variant(if is_adt_scr { adt_en_id } else { scr_en_id }, g_ast_nodes[pit.lo as i64].text);
                        if ev_i >= 0 {
                            if arm_vi < 0 { arm_vi = ev_i; }
                            ok_lo = true;
                            lo_o = ctx.tmp_buf.len;
                            sh_append_i64(ctx.tmp_buf, ev_i);
                            lo_l = ctx.tmp_buf.len - lo_o;
                        }
                    } else if (scr_is_en || is_adt_scr) && pit.hi == NO_ID && pit.lo != NO_ID && g_ast_nodes[pit.lo as i64].kind == NK_DOT {
                        let ok_ed, evi_d = vn_resolve_enum_dot(pit.lo, g_ast_nodes[pit.lo as i64], if is_adt_scr { adt_en_id } else { scr_en_id });
                        if ok_ed && evi_d >= 0 {
                            if arm_vi < 0 { arm_vi = evi_d as i32; }
                            ok_lo = true;
                            lo_o = ctx.tmp_buf.len;
                            sh_append_i64(ctx.tmp_buf, evi_d);
                            lo_l = ctx.tmp_buf.len - lo_o;
                        }
                    }
                    if !ok_lo {
                        ok_lo, lo_o, lo_l = vsmt_expr(ctx, pit.lo);
                    }
                    if !ok_lo {
                        ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
                        ctx.path_o = old_po; ctx.path_l = old_pl;
                        return false, 0, 0;
                    }
                    var ic_o: i64 = 0;
                    if pit.hi != NO_ID {
                        let ok_hi, hi_o, hi_l = vsmt_expr(ctx, pit.hi);
                        if !ok_hi {
                            ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
                            ctx.path_o = old_po; ctx.path_l = old_pl;
                            return false, 0, 0;
                        }
                        ic_o = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(and (<= ");
                        vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, cmp_o, cmp_l);
                        ctx.tmp_buf.append(if pit.incl { ") (<= " } else { ") (< " });
                        vsmt_append_slice(ctx.tmp_buf, cmp_o, cmp_l);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, hi_o, hi_l);
                        ctx.tmp_buf.append("))");
                    } else {
                        ic_o = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(= ");
                        vsmt_append_slice(ctx.tmp_buf, cmp_o, cmp_l);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
                        ctx.tmp_buf.push(')');
                    }
                    let ic_l = ctx.tmp_buf.len - ic_o;
                    if ac_l == 0 {
                        ac_o = ic_o; ac_l = ic_l;
                    } else {
                        let oo = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(or ");
                        vsmt_append_slice(ctx.tmp_buf, ac_o, ac_l);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, ic_o, ic_l);
                        ctx.tmp_buf.push(')');
                        ac_o = oo; ac_l = ctx.tmp_buf.len - oo;
                    }
                    pi += 1;
                }
            }
            vsmt_restore_binds(ctx, sbase, scnt, false);
            let ab_mark = ctx.arm_binds.len;
            if is_adt_scr && so < 0 && arm.binder.len > 0 && arm_vi >= 0 {
                let bvid = if aidx < g_tc_arm_binder.len { g_tc_arm_binder[aidx] } else { NO_ID };
                let asv = ctx.svals[((-so) - 1) as i64];
                let voff, vcnt = vn_adt_variant_slot_off(adt_en_id, arm_vi as u32);
                let packed = VN_VAR_TAG_BASE | (adt_en_id << 12) | ((arm_vi as u32) & 0xFFF);
                let vvo, vvl = vsmt_mk_struct_val(ctx, packed, asv.f_off + voff, vcnt);
                if bvid != NO_ID { vsmt_bind_var(ctx, bvid, vvo, vvl); }
                ctx.arm_binds.push(VsmtQBind { vid: bvid, name: arm.binder, qid: vvo });
            }
            ctx.path_o = old_po; ctx.path_l = old_pl;
            if pm_l > 0 { let _, _ = vsmt_push_path(ctx, pm_o, pm_l, false); }
            if ac_l > 0 { let _, _ = vsmt_push_path(ctx, ac_o, ac_l, false); }
            let ok_a, has_a, avo, avl = vsmt_stmt_or_expr(ctx, arm.body);
            ctx.path_o = old_po; ctx.path_l = old_pl;
            if ctx.arm_binds.len > ab_mark { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark); }
            if !ok_a || !has_a {
                vsmt_restore_binds(ctx, sbase, scnt, false);
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
                vsmt_set_fail(ctx, "unsupported match arm value in SMT VC");
                return false, 0, 0;
            }
            if arm.is_wildcard {
                wo = avo; wl = avl;
                break;
            }
            ctx.snap_stack.push(VsmtBind { vid: 0, off: ac_o, len: ac_l });
            ctx.snap_stack.push(VsmtBind { vid: 1, off: avo, len: avl });
            let n_o = ctx.tmp_buf.len;
            if pm_l == 0 {
                ctx.tmp_buf.append("(not ");
                vsmt_append_slice(ctx.tmp_buf, ac_o, ac_l);
                ctx.tmp_buf.push(')');
            } else {
                ctx.tmp_buf.append("(and ");
                vsmt_append_slice(ctx.tmp_buf, pm_o, pm_l);
                ctx.tmp_buf.append(" (not ");
                vsmt_append_slice(ctx.tmp_buf, ac_o, ac_l);
                ctx.tmp_buf.append("))");
            }
            pm_o = n_o; pm_l = ctx.tmp_buf.len - n_o;
            ai += 1;
        }
        var acc_o = wo; var acc_l = wl;
        var k_idx = ctx.snap_stack.len;
        if !has_wild && k_idx >= arm_mark + 2 {
            k_idx -= 2;
            acc_o = ctx.snap_stack[k_idx + 1].off;
            acc_l = ctx.snap_stack[k_idx + 1].len;
        }
        while k_idx >= arm_mark + 2 {
            k_idx -= 2;
            let cb = ctx.snap_stack[k_idx];
            let vb = ctx.snap_stack[k_idx + 1];
            acc_o, acc_l = vsmt_mk_ite_val(ctx, cb.off, cb.len, vb.off, vb.len, acc_o, acc_l);
        }
        vsmt_restore_binds(ctx, sbase, scnt, false);
        ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
        ctx.path_o = old_po; ctx.path_l = old_pl;
        return true, acc_o, acc_l;
    }
    if k == NK_INLINEBLOCK {
        let ok_b, has_b, bo, bl = vsmt_stmt_or_expr(ctx, n.c);
        if ok_b && has_b { return true, bo, bl; }
        vsmt_set_fail(ctx, "unsupported inline block in SMT VC");
        return false, 0, 0;
    }
    if k == NK_EARLYBLOCK {
        let ok_b, has_b, bo, bl = vsmt_stmt_or_expr(ctx, n.a);
        if ok_b && has_b { return true, bo, bl; }
        vsmt_set_fail(ctx, "unsupported early block in SMT VC");
        return false, 0, 0;
    }
    if k == NK_BLOCK {
        let old_cb = ctx.cont_base;
        ctx.cont_base = ctx.cont_blk.len;
        let ok_b, has_b, bo, bl = vsmt_block_value(ctx, nid, 0);
        ctx.cont_base = old_cb;
        if ok_b && has_b { return true, bo, bl; }
        vsmt_set_fail(ctx, "unsupported block expression in SMT VC");
        return false, 0, 0;
    }
    vsmt_set_fail(ctx, "unsupported expression kind in SMT VC (loops or side effects)");
    return false, 0, 0;
}

fn vsmt_mk_seq_val(ctx: VsmtCtx&, ao: i64, al: i64, lo: i64, ll: i64) -> i64, i64 {
    let f_off = ctx.sval_foff.len as u32;
    ctx.sval_foff.push(ao); ctx.sval_flen.push(al);
    ctx.sval_foff.push(lo); ctx.sval_flen.push(ll);
    return vsmt_mk_struct_val(ctx, VN_SEQ_TAG_BASE, f_off, 2);
}

fn vsmt_mk_map_val(ctx: VsmtCtx&, d_o: i64, d_l: i64, v_o: i64, v_l: i64) -> i64, i64 {
    let f_off = ctx.sval_foff.len as u32;
    ctx.sval_foff.push(d_o); ctx.sval_flen.push(d_l);
    ctx.sval_foff.push(v_o); ctx.sval_flen.push(v_l);
    return vsmt_mk_struct_val(ctx, VN_MAP_TAG_BASE, f_off, 2);
}

fn vsmt_spec_fn_needs_inline(cfid: u32, csp: u32) -> bool {
    if cfid == NO_ID || cfid >= g_ast_fns.len { return false; }
    let cf = g_ast_fns[cfid as i64];
    if (cf.flags & FNF_REC) != 0 || (cf.flags2 & FNF2_OPAQUE) != 0 || (cf.flags2 & FNF2_PROOF) != 0 { return false; }
    if csp != NO_ID && csp < g_tc_specs.len {
        let sp = g_tc_specs[csp as i64];
        if sp.rets_len == 1 {
            let rt = vn_unwrap_ref(g_tc_type_ids[sp.rets_off as i64]);
            if rt != NO_ID && rt < g_ast_types.len {
                let rk = g_ast_types[rt as i64].kind;
                if rk == TY_SPEC_SEQ || rk == TY_SPEC_MAP || rk == TY_STRUCT { return true; }
            }
        }
        var pi: u32 = 0;
        while pi < sp.params_len {
            let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
            let pt = vn_unwrap_ref(g_tc_vars[pv as i64].type_id);
            if pt != NO_ID && pt < g_ast_types.len {
                let pk = g_ast_types[pt as i64].kind;
                if pk == TY_SPEC_SEQ || pk == TY_SPEC_MAP { return true; }
            }
            pi += 1;
        }
    }
    return false;
}

fn vsmt_tr_spec_coll_call(ctx: VsmtCtx&, cname: const u8[:], cd: AstCall) -> bool, bool, i64, i64 {
    let bi = comp_lookup_builtin(cname);
    if bi < B_SEQ_EMPTY || bi > B_MAP_REMOVE { return false, false, 0, 0; }
    if bi == B_SEQ_EMPTY && cd.args_len == 0 {
        let ao = ctx.tmp_buf.len; ctx.tmp_buf.append("((as const (Array Int Int)) 0)"); let al = ctx.tmp_buf.len - ao;
        let lo = ctx.tmp_buf.len; ctx.tmp_buf.push('0'); let ll: i64 = 1;
        let so, sl = vsmt_mk_seq_val(ctx, ao, al, lo, ll);
        return true, true, so, sl;
    }
    if bi == B_MAP_EMPTY && cd.args_len == 0 {
        let d_o = ctx.tmp_buf.len; ctx.tmp_buf.append("((as const (Array Int Bool)) false)"); let d_l = ctx.tmp_buf.len - d_o;
        let v_o = ctx.tmp_buf.len; ctx.tmp_buf.append("((as const (Array Int Int)) 0)"); let v_l = ctx.tmp_buf.len - v_o;
        let so, sl = vsmt_mk_map_val(ctx, d_o, d_l, v_o, v_l);
        return true, true, so, sl;
    }
    if cd.args_len < 1 { vsmt_set_fail(ctx, "invalid spec collection builtin arity"); return true, false, 0, 0; }
    let ok0, s0o, _ = vsmt_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
    if !ok0 || s0o >= 0 {
        vsmt_set_fail(ctx, "spec collection builtin expects Seq or Map value");
        return true, false, 0, 0;
    }
    let sv = ctx.svals[((-s0o) - 1) as i64];
    if bi >= B_SEQ_LEN && bi <= B_SEQ_POP {
        if sv.st_id != VN_SEQ_TAG_BASE || sv.f_len != 2 {
            vsmt_set_fail(ctx, "seq_* builtin requires a Seq value");
            return true, false, 0, 0;
        }
        let ao = ctx.sval_foff[sv.f_off as i64]; let al = ctx.sval_flen[sv.f_off as i64];
        let lo = ctx.sval_foff[(sv.f_off + 1) as i64]; let ll = ctx.sval_flen[(sv.f_off + 1) as i64];
        if bi == B_SEQ_LEN { return true, true, lo, ll; }
        if bi == B_SEQ_POP {
            let nlo = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(ite (> ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(" 0) (- ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(" 1) 0)");
            let nll = ctx.tmp_buf.len - nlo;
            let so, sl = vsmt_mk_seq_val(ctx, ao, al, nlo, nll);
            return true, true, so, sl;
        }
        if cd.args_len < 2 { return true, false, 0, 0; }
        let ok1, a1o, a1l = vsmt_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
        if !ok1 { return true, false, 0, 0; }
        if bi == B_SEQ_GET {
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(select ");
            vsmt_append_slice(ctx.tmp_buf, ao, al);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, a1o, a1l);
            ctx.tmp_buf.push(')');
            return true, true, off, ctx.tmp_buf.len - off;
        }
        if bi == B_SEQ_PUSH {
            let nao = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(store ");
            vsmt_append_slice(ctx.tmp_buf, ao, al);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, a1o, a1l);
            ctx.tmp_buf.push(')');
            let nal = ctx.tmp_buf.len - nao;
            let nlo = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(+ ");
            vsmt_append_slice(ctx.tmp_buf, lo, ll);
            ctx.tmp_buf.append(" 1)");
            let nll = ctx.tmp_buf.len - nlo;
            let so, sl = vsmt_mk_seq_val(ctx, nao, nal, nlo, nll);
            return true, true, so, sl;
        }
        if cd.args_len < 3 { return true, false, 0, 0; }
        let ok2, a2o, a2l = vsmt_expr(ctx, g_ast_node_ids[(cd.args_off + 2) as i64]);
        if !ok2 { return true, false, 0, 0; }
        let nao = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(store ");
        vsmt_append_slice(ctx.tmp_buf, ao, al);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, a1o, a1l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, a2o, a2l);
        ctx.tmp_buf.push(')');
        let nal = ctx.tmp_buf.len - nao;
        let so, sl = vsmt_mk_seq_val(ctx, nao, nal, lo, ll);
        return true, true, so, sl;
    }
    if sv.st_id != VN_MAP_TAG_BASE || sv.f_len != 2 || cd.args_len < 2 {
        vsmt_set_fail(ctx, "map_* builtin requires a Map value");
        return true, false, 0, 0;
    }
    let d_o = ctx.sval_foff[sv.f_off as i64]; let d_l = ctx.sval_flen[sv.f_off as i64];
    let v_o = ctx.sval_foff[(sv.f_off + 1) as i64]; let v_l = ctx.sval_flen[(sv.f_off + 1) as i64];
    let ok1, ko, kl = vsmt_expr(ctx, g_ast_node_ids[(cd.args_off + 1) as i64]);
    if !ok1 { return true, false, 0, 0; }
    if bi == B_MAP_CONTAINS {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(select ");
        vsmt_append_slice(ctx.tmp_buf, d_o, d_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ko, kl);
        ctx.tmp_buf.push(')');
        return true, true, off, ctx.tmp_buf.len - off;
    }
    if bi == B_MAP_GET {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(select ");
        vsmt_append_slice(ctx.tmp_buf, v_o, v_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ko, kl);
        ctx.tmp_buf.push(')');
        return true, true, off, ctx.tmp_buf.len - off;
    }
    if bi == B_MAP_REMOVE {
        let ndo = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(store ");
        vsmt_append_slice(ctx.tmp_buf, d_o, d_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ko, kl);
        ctx.tmp_buf.append(" false)");
        let ndl = ctx.tmp_buf.len - ndo;
        let so, sl = vsmt_mk_map_val(ctx, ndo, ndl, v_o, v_l);
        return true, true, so, sl;
    }
    if cd.args_len < 3 { return true, false, 0, 0; }
    let ok2, vo, vl = vsmt_expr(ctx, g_ast_node_ids[(cd.args_off + 2) as i64]);
    if !ok2 { return true, false, 0, 0; }
    let ndo = ctx.tmp_buf.len;
    ctx.tmp_buf.append("(store ");
    vsmt_append_slice(ctx.tmp_buf, d_o, d_l);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, ko, kl);
    ctx.tmp_buf.append(" true)");
    let ndl = ctx.tmp_buf.len - ndo;
    let nvo = ctx.tmp_buf.len;
    ctx.tmp_buf.append("(store ");
    vsmt_append_slice(ctx.tmp_buf, v_o, v_l);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, ko, kl);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, vo, vl);
    ctx.tmp_buf.push(')');
    let nvl = ctx.tmp_buf.len - nvo;
    let so, sl = vsmt_mk_map_val(ctx, ndo, ndl, nvo, nvl);
    return true, true, so, sl;
}

// ============================================================================
// M2.1b: Isolated Z3 `QF_BV` Bit-Vector Sub-Query (`prove(P) by(bit_vector)`)
// ============================================================================

fn vsmt_bv_append_u64_lit(out: u8[>..]&, val: u64, bits: u8) {
    out.append("(_ bv");
    sh_append_u64(out, val & vn_bv_mask(bits));
    out.push(' ');
    sh_append_i64(out, bits);
    out.push(')');
}

recursive fn vsmt_bv_operand_width(nid0: u32) -> bool, u8, bool {
    let nid = vn_bv_unwrap_expr(nid0);
    if nid == NO_ID || nid >= g_ast_nodes.len { return false, 0, false; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_IDENT && nid < g_tc_nsym.len {
        let vid = g_tc_nsym[nid as i64];
        if vid < g_tc_vars.len {
            let ok_v, wv, sgv = vn_bv_type_width(g_tc_vars[vid as i64].type_id);
            if ok_v { return true, wv, sgv; }
        }
    }
    let ok_t, wt, sgt = vn_bv_type_width(vn_node_ty(nid));
    if ok_t { return true, wt, sgt; }
    if n.kind == NK_INTLIT { return true, 64, false; }
    if n.kind == NK_UNARY && (n.op == TK_MINUS || n.op == TK_BITNOT) {
        return vsmt_bv_operand_width(n.a);
    }
    return false, 0, false;
}

fn vsmt_bv_bin_meta(nid: u32, a: u32, b: u32, op: u8, target_w: u8) -> bool, u8, bool {
    let ok_lw, lw0, lsg0 = vsmt_bv_operand_width(a);
    let ok_rw, rw0, rsg0 = vsmt_bv_operand_width(b);
    let ok_tw, tw0, tsg0 = vn_bv_type_width(vn_node_ty(nid));
    let is_cmp = op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ;
    if is_cmp {
        let cw = vn_bv_common_width(if ok_lw { lw0 } else { 1 }, if ok_rw { rw0 } else { 1 });
        let sg = if ok_lw && lw0 > 1 && ok_rw && rw0 > 1 { lsg0 || rsg0 }
                 else if ok_lw && lw0 > 1 { lsg0 } else { rsg0 };
        return true, cw, sg;
    }
    if op == TK_SHL || op == TK_SHR {
        let cw: u8 = if target_w > 1 { target_w } else if ok_tw && tw0 > 1 { tw0 } else if ok_lw && lw0 > 1 { lw0 } else { 64 };
        let sg = if ok_tw && tw0 > 1 { tsg0 } else { lsg0 };
        return cw > 1, cw, sg;
    }
    let cw: u8 = if target_w > 1 { target_w } else if ok_tw && tw0 > 1 { tw0 } else if ok_lw && lw0 > 1 { lw0 } else if ok_rw && rw0 > 1 { rw0 } else { 64 };
    let sg = if ok_tw && tw0 > 1 { tsg0 } else if ok_lw && lw0 > 1 { lsg0 } else { rsg0 };
    return cw > 1, cw, sg;
}

recursive fn vsmt_bv_emit_expr(nid0: u32, vids: const u32[:], out: u8[>..]&, target_w: u8) -> bool, u8, bool {
    let nid = vn_bv_unwrap_expr(nid0);
    if nid == NO_ID || nid >= g_ast_nodes.len || out.len > 65536 { return false, 0, false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    // Evaluate narrower operands at their own width before widening. This
    // preserves signed values and the width of nested bitwise operations.
    if target_w > 1 {
        // An identifier node may already have the promoted type. Its
        // declaration determines the width of the actual SMT variable.
        let vid = if k == NK_IDENT && nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        let ty = if vid < g_tc_vars.len { g_tc_vars[vid as i64].type_id } else { vn_node_ty(nid) };
        let known, width, signed = vn_bv_type_width(ty);
        if known && width > 1 && width < target_w {
            out.append(if signed { "((_ sign_extend " } else { "((_ zero_extend " });
            sh_append_i64(out, target_w - width);
            out.append(") ");
            let ok, emitted, _ = vsmt_bv_emit_expr(nid, vids, out, width);
            out.push(')');
            return ok && emitted == width, target_w, signed;
        }
    }
    if k == NK_BOOLLIT {
        out.append(if (n.flags & NF_FLAG0) != 0 { "true" } else { "false" });
        return true, 1, false;
    }
    if k == NK_INTLIT {
        let ok_w, w, sg = vn_bv_type_width(vn_node_ty(nid));
        let ew: u8 = if target_w > 1 { target_w } else if ok_w && w > 1 { w } else { 64 };
        vsmt_bv_append_u64_lit(out, vn_intlit_u64(n), ew);
        return true, ew, sg;
    }
    if k == NK_IDENT {
        let vid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        let ok_c, is_bc, vc = vn_compute_lookup_const(vid, n.text);
        if ok_c {
            if is_bc {
                out.append(if i128_is_zero(vc) { "false" } else { "true" });
                return true, 1, false;
            }
            let ok_w, w, sg = vn_bv_type_width(vn_node_ty(nid));
            let ew:  u8  = if target_w > 1 { target_w } else if ok_w && w > 1 { w } else { 64 };
            let raw: u64 = if vc.neg { 0 - vc.lo } else { vc.lo };
            vsmt_bv_append_u64_lit(out, raw, ew);
            return true, ew, sg;
        }
        var i: i64 = 0;
        while i < vids.len {
            if vids[i] == vid {
                let ok_w, w, sg = vn_bv_type_width(g_tc_vars[vid as i64].type_id);
                if !ok_w { return false, 0, false; }
                out.append("bv_");
                sh_append_i64(out, i);
                return true, w, sg;
            }
            i += 1;
        }
        return false, 0, false;
    }
    if k == NK_UNARY {
        if n.op == TK_NOT {
            out.append("(not ");
            let ok_a, aw, _ = vsmt_bv_emit_expr(n.a, vids, out, 1);
            out.push(')');
            return ok_a && aw == 1, 1, false;
        }
        let ok_tw, tw, tsg = vn_bv_type_width(vn_node_ty(nid));
        let ew: u8 = if target_w > 1 { target_w } else if ok_tw && tw > 1 { tw } else { 64 };
        out.append(if n.op == TK_BITNOT { "(bvnot " } else if n.op == TK_MINUS { "(bvneg " } else { "" });
        if n.op != TK_BITNOT && n.op != TK_MINUS { return false, 0, false; }
        let ok_a, aw, asg = vsmt_bv_emit_expr(n.a, vids, out, ew);
        out.push(')');
        return ok_a && aw > 1, aw, if ok_tw { tsg } else { asg };
    }
    if k == NK_ASCAST {
        let ok_dw, dw, dsg = vn_bv_type_width(vn_node_ty(nid));
        let ok_sw, sw, ssg = vsmt_bv_operand_width(n.a);
        if !ok_dw || dw <= 1 || !ok_sw || sw <= 1 { return false, 0, false; }
        if dw == sw {
            let ok_a, _, _ = vsmt_bv_emit_expr(n.a, vids, out, sw);
            return ok_a, dw, dsg;
        }
        if dw < sw {
            out.append("((_ extract ");
            sh_append_i64(out, dw - 1);
            out.append(" 0) ");
            let ok_a, _, _ = vsmt_bv_emit_expr(n.a, vids, out, sw);
            out.push(')');
            return ok_a, dw, dsg;
        }
        out.append(if ssg { "((_ sign_extend " } else { "((_ zero_extend " });
        sh_append_i64(out, dw - sw);
        out.append(") ");
        let ok_a, _, _ = vsmt_bv_emit_expr(n.a, vids, out, sw);
        out.push(')');
        return ok_a, dw, dsg;
    }
    if k == NK_IFEXPR {
        out.append("(ite ");
        let ok_c, cw, _ = vsmt_bv_emit_expr(n.a, vids, out, 1);
        if !ok_c || cw != 1 { return false, 0, false; }
        out.push(' ');
        let ok_t, tw, tsg = vsmt_bv_emit_expr(n.b, vids, out, target_w);
        if !ok_t { return false, 0, false; }
        out.push(' ');
        let ok_e, ew, _ = vsmt_bv_emit_expr(n.c, vids, out, tw);
        out.push(')');
        return ok_e && ew == tw, tw, tsg;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_ANDAND || op == TK_OROR {
            out.append(if op == TK_ANDAND { "(and " } else { "(or " });
            let ok_l, lw, _ = vsmt_bv_emit_expr(n.a, vids, out, 1);
            out.push(' ');
            let ok_r, rw, _ = vsmt_bv_emit_expr(n.b, vids, out, 1);
            out.push(')');
            return ok_l && ok_r && lw == 1 && rw == 1, 1, false;
        }
        let ok_meta, cw, sg = vsmt_bv_bin_meta(nid, n.a, n.b, op, target_w);
        if !ok_meta { return false, 0, false; }
        if op == TK_SHL || op == TK_SHR {
            let ok_rw, rw0, _ = vsmt_bv_operand_width(n.b);
            if !ok_rw || rw0 <= 1 { return false, 0, false; }
            out.append(if op == TK_SHL { "(bvshl " } else if sg { "(bvashr " } else { "(bvlshr " });
            let ok_l, lw, _ = vsmt_bv_emit_expr(n.a, vids, out, cw);
            out.push(' ');
            if rw0 < cw {
                out.append("((_ zero_extend ");
                sh_append_i64(out, cw - rw0);
                out.append(") ");
            } else if rw0 > cw {
                out.append("((_ extract ");
                sh_append_i64(out, cw - 1);
                out.append(" 0) ");
            }
            let ok_r, rw, _ = vsmt_bv_emit_expr(n.b, vids, out, rw0);
            if rw0 != cw { out.push(')'); }
            out.push(')');
            if !ok_l || !ok_r || lw != cw || rw != rw0 { return false, 0, false; }
            return true, lw, sg;
        }
        if op == TK_MOD && sg {
            // K's `%` is Euclidean modulo (non-negative remainder in 0..|b|-1).
            out.append("(let ((k_a ");
            let ok_l, lw, _ = vsmt_bv_emit_expr(n.a, vids, out, cw);
            out.append(") (k_b ");
            let ok_r, rw, _ = vsmt_bv_emit_expr(n.b, vids, out, cw);
            out.append(")) (let ((k_r (bvsrem k_a k_b))) (ite (bvslt k_r (_ bv0 ");
            sh_append_i64(out, cw);
            out.append(")) (ite (bvslt k_b (_ bv0 ");
            sh_append_i64(out, cw);
            out.append(")) (bvsub k_r k_b) (bvadd k_r k_b)) k_r)))");
            if !ok_l || !ok_r || lw != cw || rw != cw { return false, 0, false; }
            return true, lw, true;
        }
        if op == TK_NEQ { out.append("(not (= "); }
        else if op == TK_EQ { out.append("(= "); }
        else if op == TK_LT { out.append(if sg { "(bvslt " } else { "(bvult " }); }
        else if op == TK_LTEQ { out.append(if sg { "(bvsle " } else { "(bvule " }); }
        else if op == TK_GT { out.append(if sg { "(bvsgt " } else { "(bvugt " }); }
        else if op == TK_GTEQ { out.append(if sg { "(bvsge " } else { "(bvuge " }); }
        else if op == TK_BITAND { out.append("(bvand "); }
        else if op == TK_BITOR { out.append("(bvor "); }
        else if op == TK_XOR { out.append("(bvxor "); }
        else if op == TK_PLUS { out.append("(bvadd "); }
        else if op == TK_MINUS { out.append("(bvsub "); }
        else if op == TK_MUL { out.append("(bvmul "); }
        else if op == TK_DIV { out.append(if sg { "(bvsdiv " } else { "(bvudiv " }); }
        else if op == TK_MOD { out.append("(bvurem "); }
        else { return false, 0, false; }
        let ok_l, lw, _ = vsmt_bv_emit_expr(n.a, vids, out, cw);
        out.push(' ');
        let ok_r, rw, _ = vsmt_bv_emit_expr(n.b, vids, out, if cw > 1 { cw } else { lw });
        if op == TK_NEQ { out.append("))"); } else { out.push(')'); }
        if !ok_l || !ok_r || lw != rw { return false, 0, false; }
        let is_cmp = op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ;
        return true, if is_cmp { 1 } else { lw }, if is_cmp { false } else { sg };
    }
    return false, 0, false;
}

// Emit the exact weakest well-definedness precondition along reachable
// evaluation paths so total SMT bit-vector ops cannot prove unsafe expressions.
recursive fn vsmt_bv_emit_domain(nid0: u32, vids: const u32[:], out: u8[>..]&) -> bool {
    let nid = vn_bv_unwrap_expr(nid0);
    if nid == NO_ID || nid >= g_ast_nodes.len || out.len > 65536 { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BOOLLIT || k == NK_INTLIT || k == NK_IDENT {
        out.append("true");
        return true;
    }
    if k == NK_UNARY || k == NK_ASCAST {
        return vsmt_bv_emit_domain(n.a, vids, out);
    }
    if k == NK_IFEXPR {
        out.append("(and ");
        if !vsmt_bv_emit_domain(n.a, vids, out) { return false; }
        out.append(" (ite ");
        let ok_c, cw, _ = vsmt_bv_emit_expr(n.a, vids, out, 1);
        if !ok_c || cw != 1 { return false; }
        out.push(' ');
        if !vsmt_bv_emit_domain(n.b, vids, out) { return false; }
        out.push(' ');
        if !vsmt_bv_emit_domain(n.c, vids, out) { return false; }
        out.append("))");
        return true;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_ANDAND || op == TK_OROR {
            out.append("(and ");
            if !vsmt_bv_emit_domain(n.a, vids, out) { return false; }
            out.append(if op == TK_ANDAND { " (=> " } else { " (=> (not " });
            let ok_l, lw, _ = vsmt_bv_emit_expr(n.a, vids, out, 1);
            if !ok_l || lw != 1 { return false; }
            out.append(if op == TK_ANDAND { " " } else { ") " });
            if !vsmt_bv_emit_domain(n.b, vids, out) { return false; }
            out.append("))");
            return true;
        }
        if op == TK_DIV || op == TK_MOD {
            let ok_meta, cw, sg = vsmt_bv_bin_meta(nid, n.a, n.b, op, 0);
            if !ok_meta || cw <= 1 { return false; }
            out.append("(and ");
            if !vsmt_bv_emit_domain(n.a, vids, out) { return false; }
            out.push(' ');
            if !vsmt_bv_emit_domain(n.b, vids, out) { return false; }
            out.append(" (not (= ");
            let ok_r, rw, _ = vsmt_bv_emit_expr(n.b, vids, out, cw);
            if !ok_r || rw != cw { return false; }
            out.append(" (_ bv0 ");
            sh_append_i64(out, cw);
            out.append(")))");
            if sg {
                if cw != 8 && cw != 16 && cw != 32 && cw != 64 { return false; }
                out.append(" (not (and (= ");
                let ok_la, lwa, _ = vsmt_bv_emit_expr(n.a, vids, out, cw);
                if !ok_la || lwa != cw { return false; }
                out.push(' ');
                vsmt_bv_append_u64_lit(out, vn_bv_sign_bit(cw), cw);
                out.append(") (= ");
                let ok_rb, rwb, _ = vsmt_bv_emit_expr(n.b, vids, out, cw);
                if !ok_rb || rwb != cw { return false; }
                out.append(" (bvnot (_ bv0 ");
                sh_append_i64(out, cw);
                out.append(")))))");
            }
            out.push(')');
            return true;
        }
        if op == TK_SHL || op == TK_SHR {
            let ok_meta, cw, _ = vsmt_bv_bin_meta(nid, n.a, n.b, op, 0);
            let ok_rw, rw0, _ = vsmt_bv_operand_width(n.b);
            if !ok_meta || cw <= 1 || !ok_rw || rw0 <= 1 { return false; }
            out.append("(and ");
            if !vsmt_bv_emit_domain(n.a, vids, out) { return false; }
            out.push(' ');
            if !vsmt_bv_emit_domain(n.b, vids, out) { return false; }
            out.append(" (bvult ");
            let ok_r, rw, _ = vsmt_bv_emit_expr(n.b, vids, out, rw0);
            if !ok_r || rw != rw0 { return false; }
            out.append(" (_ bv");
            sh_append_i64(out, cw);
            out.push(' ');
            sh_append_i64(out, rw0);
            out.append(")))");
            return true;
        }
        out.append("(and ");
        if !vsmt_bv_emit_domain(n.a, vids, out) { return false; }
        out.push(' ');
        if !vsmt_bv_emit_domain(n.b, vids, out) { return false; }
        out.push(')');
        return true;
    }
    return false;
}

fn vsmt_prove_bit_vector_z3(cond_nid: u32, solver_path: const u8[:], timeout_ms: i64) -> u8 {
    if solver_path.len == 0 {
        return vn_prove_bit_vector(cond_nid);
    }
    var vids:    u32[>..] = [];
    var widths:  u8[>..]  = [];
    var signeds: u8[>..]  = [];
    var pure_bw = true;
    var ok = true;
    vn_collect_bv_vars(cond_nid, vids, widths, signeds, pure_bw, ok);
    if !ok { return 3; }

    var q:  u8[>..] = "(set-logic QF_BV)\n";
    var vi: i64     = 0;
    while vi < vids.len {
        q.append("(declare-const bv_");
        sh_append_i64(q, vi);
        if widths[vi] == 1 {
            q.append(" Bool)\n");
        } else {
            q.append(" (_ BitVec ");
            sh_append_i64(q, widths[vi]);
            q.append("))\n");
        }
        vi += 1;
    }
    // Conjoin domain validity with the proposition (never as an assumption) so
    // any reachable div-by-zero, signed MIN/-1 overflow, or bad shift fails closed.
    q.append("(assert (not (and ");
    if !vsmt_bv_emit_domain(cond_nid, vids[..], q) { return 3; }
    q.push(' ');
    let ok_e, ew, _ = vsmt_bv_emit_expr(cond_nid, vids[..], q, 1);
    if !ok_e || ew != 1 { return 3; }
    q.append(")))\n(check-sat)\n");

    var cfile: u8[>..] = [];
    let can_bv_cache = vsmt_cache_path(solver_path, 0, q[..], cfile);
    if can_bv_cache && file_exists(cfile[..]) {
        var cbuf: u8[>..] = [];
        if fs_read_source(cfile[..], cbuf) && cbuf.len > 65 && cbuf[64] == '\n' {
            var digest: u8[>..] = [];
            sh_sha256_hex(cbuf[65..], digest);
            if sh_bytes_eq(digest[..], cbuf[..64]) && sh_bytes_eq(cbuf[65..], "BV_UNSAT") {
                return 1;
            }
        }
    }

    var tdir: u8[>..] = [];
    if !fs_make_temp_dir("k_bv_", tdir) { return 3; }
    defer fs_remove_all(tdir[..]);
    var qpath: u8[>..] = [];
    fs_join_path(tdir[..], "bv.smt2", qpath);
    if !write_file(qpath[..], q[..]) { return 3; }

    var t_sec = (timeout_ms + 999) / 1000;
    if t_sec < 1 { t_sec = 1; }
    var tflag: u8[>..] = "-T:";
    sh_append_i64(tflag, t_sec);
    var argv_nul: u8[>..] = [];
    argv_nul.append(solver_path); argv_nul.push(0);
    argv_nul.append(tflag[..]); argv_nul.push(0);
    argv_nul.append("-smt2"); argv_nul.push(0);
    argv_nul.append(qpath[..]); argv_nul.push(0);
    var out: u8[>..] = [];
    let _, rflags = fs_run_proc_capture(argv_nul[..], timeout_ms + 2000, 16384, out);
    if (rflags & 1) == 0 || (rflags & 2) != 0 { return 3; }
    if sh_find_sub(out[..], 0, "(error") >= 0 { return 3; }
    if sh_starts_with(out[..], "unsat") {
        if can_bv_cache && fs_make_dirs(fs_dir_of(cfile[..])) {
            var body = "BV_UNSAT";
            var digest: u8[>..] = [];
            sh_sha256_hex(body, digest);
            var rec: u8[>..] = [];
            rec.append(digest[..]);
            rec.push('\n');
            rec.append(body);
            let _ = write_file_atomic(cfile[..], rec[..]);
        }
        return 1;
    }
    if sh_starts_with(out[..], "sat") { return 2; }
    return 3;
}

recursive fn vsmt_tr_modular_call(ctx: VsmtCtx&, nid: u32, is_stmt: bool) -> bool, i64, i64 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false, 0, 0; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_CALL { return false, 0, 0; }
    let cd = g_ast_calls[n.b as i64];
    let callee_fid = vsmt_resolve_callee_fn(nid);
    if callee_fid == NO_ID { return false, 0, 0; }
    let cf = g_ast_fns[callee_fid as i64];
    if ctx.in_spec && (cf.flags2 & FNF2_PROOF) == 0 { return false, 0, 0; }
    if (cf.flags & FNF_EXTERN) != 0 || (cf.contracts_len == 0 && cf.fails_res_enum == NO_ID) { return false, 0, 0; }
    let has_recv = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                   g_ast_nodes[n.a as i64].a != NO_ID && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0 &&
                   (cd.args_len + 1) == cf.params_len;
    let total_args = if has_recv { cd.args_len + 1 } else { cd.args_len };
    if total_args != cf.params_len { return false, 0, 0; }
    let csp_exact = vn_resolve_callee_spec(nid);
    let csp = if csp_exact != NO_ID { csp_exact } else { vsmt_find_primary_spec(callee_fid) };
    let crets_len = if csp != NO_ID && csp < g_tc_specs.len { g_tc_specs[csp as i64].rets_len } else { cf.rets_len };
    let is_void_call = crets_len == 0;
    let is_tuple_call = crets_len >= 2 && crets_len <= 8;
    if is_void_call && !is_stmt { return false, 0, 0; }

    let is_rec_cycle = callee_fid == ctx.root_fn_id || vn_fn_can_reach(callee_fid, ctx.root_fn_id);
    if is_rec_cycle && (cf.decreases == NO_ID || ctx.fn_dec_el == 0) {
        vsmt_set_fail(ctx, "recursive or mutually recursive call requires an explicit decreases clause on all functions in the cycle");
        return false, 0, 0;
    }

    var crt = NO_ID;
    var fro: i64 = 0; var frl: i64 = 0;
    if !is_void_call {
        if is_tuple_call {
            let ok_fr, o_fr, l_fr = vsmt_mk_fresh_tuple_ret(ctx, callee_fid, csp, crets_len);
            if !ok_fr {
                vsmt_set_fail(ctx, "modular call unsupported tuple return slot type");
                return false, 0, 0;
            }
            fro = o_fr; frl = l_fr;
        } else {
            if csp != NO_ID && g_tc_specs[csp as i64].rets_len == 1 {
                crt = g_tc_type_ids[g_tc_specs[csp as i64].rets_off as i64];
            } else if cf.rets_len == 1 {
                crt = g_ast_type_ids[cf.rets_off as i64];
            }
            let ok_fr, o_fr, l_fr = vsmt_mk_fresh_ty(ctx, crt);
            if !ok_fr {
                vsmt_set_fail(ctx, "modular call supports integer, bool, enum, optional, and scalar-struct return types");
                return false, 0, 0;
            }
            fro = o_fr; frl = l_fr;
        }
    }

    // snap_stack layout per arg (2 entries each):
    //   [0]: param override (vid=1: slice/array spi in off; vid=0: scalar/struct/ADT off, len)
    //   [1]: havoc target (vid=0: none; vid=1: mut_ref arg_vid in off; vid=2: mut_arr spi in off)
    let arg_mark = ctx.snap_stack.len;
    var ai: u32 = 0;
    while ai < total_args {
        let an = if has_recv && ai == 0 { g_ast_nodes[n.a as i64].a }
                 else { g_ast_node_ids[(cd.args_off + (if has_recv { ai - 1 } else { ai })) as i64] };
        let pt = vsmt_param_type_id(callee_fid, csp, ai);
        if vsmt_is_supported_slice(pt) {
            let spi = vsmt_resolve_or_mk_subslice(ctx, an);
            if spi < 0 {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - arg_mark);
                vsmt_set_fail(ctx, "slice/array argument to modular call must be a slice/array or sub-slice");
                return false, 0, 0;
            }
            let pty = g_ast_types[pt as i64];
            let is_mut_arr = if pty.kind == TY_SLICE { (pty.flags & TYF_CONST) == 0 }
                             else if pty.kind == TY_REF { (pty.flags & TYF_CONST) == 0 }
                             else { false };
            ctx.snap_stack.push(VsmtBind { vid: 1, off: spi, len: 0 });
            ctx.snap_stack.push(VsmtBind { vid: if is_mut_arr { 2 } else { 0 }, off: spi, len: 0 });
        } else {
            let ok_a, ao0, al0 = vsmt_expr(ctx, an);
            if !ok_a {
                ctx.snap_stack.pop_n(ctx.snap_stack.len - arg_mark);
                return false, 0, 0;
            }
            let ao, al = vsmt_coerce_opt(ctx, ao0, al0, pt);
            let is_mut_ref = pt != NO_ID && pt < g_ast_types.len &&
                             g_ast_types[pt as i64].kind == TY_REF && (g_ast_types[pt as i64].flags & TYF_CONST) == 0 &&
                             (g_ast_types[pt as i64].flags & TYF_OPTIONAL) == 0;
            var hvid: i64 = 0;
            if is_mut_ref {
                if an == NO_ID || an >= g_ast_nodes.len || g_ast_nodes[an as i64].kind != NK_IDENT ||
                   an >= g_tc_nsym.len || g_tc_nsym[an as i64] == NO_ID {
                    ctx.snap_stack.pop_n(ctx.snap_stack.len - arg_mark);
                    vsmt_set_fail(ctx, "mutable ref argument to modular call must be a tracked local or parameter variable");
                    return false, 0, 0;
                }
                hvid = g_tc_nsym[an as i64];
            }
            ctx.snap_stack.push(VsmtBind { vid: 0, off: ao, len: al });
            ctx.snap_stack.push(VsmtBind { vid: if is_mut_ref { 1 } else { 0 }, off: hvid, len: 0 });
        }
        ai += 1;
    }

    let old_fn = ctx.fn_id;
    let old_sp = ctx.sp_id;
    let old_in = ctx.in_spec;
    let old_ro = ctx.res_o;
    let old_rl = ctx.res_l;
    let old_en = ctx.active_enum_id;
    let old_ov_len = ctx.param_ov.len;
    let old_cov_len = ctx.call_old_ov.len;
    let old_coa_len = ctx.call_old_arrs.len;
    let old_col_len = ctx.call_old_lens.len;
    let old_can_len = ctx.call_arg_nids.len;
    let ov_save_mark = ctx.snap_stack.len;
    var oi0: i64 = 0;
    while oi0 < old_ov_len { ctx.snap_stack.push(ctx.param_ov[oi0]); oi0 += 1; }
    let cov_save_mark = ctx.snap_stack.len;
    oi0 = 0;
    while oi0 < old_cov_len { ctx.snap_stack.push(ctx.call_old_ov[oi0]); oi0 += 1; }
    let coa_save_mark = ctx.snap_stack.len;
    oi0 = 0;
    while oi0 < old_coa_len { ctx.snap_stack.push(ctx.call_old_arrs[oi0]); oi0 += 1; }
    let col_save_mark = ctx.snap_stack.len;
    oi0 = 0;
    while oi0 < old_col_len { ctx.snap_stack.push(ctx.call_old_lens[oi0]); oi0 += 1; }
    let can_save_mark = ctx.snap_stack.len;
    oi0 = 0;
    while oi0 < old_can_len { ctx.snap_stack.push(VsmtBind { vid: ctx.call_arg_nids[oi0], off: 0, len: 0 }); oi0 += 1; }

    ctx.param_ov.clear();
    ctx.call_old_ov.clear();
    ctx.call_old_arrs.clear();
    ctx.call_old_lens.clear();
    ctx.call_arg_nids.clear();
    let root_sp = if ctx.root_sp_id != NO_ID { ctx.root_sp_id } else { ctx.sp_id };
    let n_root_p = (if root_sp != NO_ID && root_sp < g_tc_specs.len { g_tc_specs[root_sp as i64].params_len as i64 } else { 0 }) + ctx.local_arr_spis.len;
    oi0 = 0;
    while oi0 < n_root_p {
        ctx.call_old_arrs.push(VsmtBind { vid: 0, off: 0, len: 0 });
        ctx.call_old_lens.push(VsmtBind { vid: 0, off: 0, len: 0 });
        oi0 += 1;
    }
    var ai2: i64 = 0;
    while ai2 < total_args {
        let an_c = if has_recv && ai2 == 0 { g_ast_nodes[n.a as i64].a }
                   else { g_ast_node_ids[(cd.args_off + (if has_recv { (ai2 as u32) - 1 } else { ai2 as u32 })) as i64] };
        ctx.call_arg_nids.push(an_c);
        let e0 = ctx.snap_stack[arg_mark + ai2 * 2];
        ctx.param_ov.push(e0);
        ctx.call_old_ov.push(e0);
        ai2 += 1;
    }
    ctx.fn_id = callee_fid;
    ctx.sp_id = csp;
    ctx.res_o = fro;
    ctx.res_l = frl;
    if !is_void_call {
        let c_is_en, c_en_id = vn_is_fieldless_enum(crt);
        let c_is_adt, c_adt_en = vn_is_scalar_adt_enum(crt);
        if c_is_en { ctx.active_enum_id = c_en_id; }
        else if c_is_adt { ctx.active_enum_id = c_adt_en; }
    }

    // Step A: Verify callee `requires` & inductive `decreases` on PRE-CALL values/arrays!
    var ci: u32 = 0;
    while ci < cf.contracts_len && ctx.ok {
        let ct = g_ast_contracts[(cf.contracts_off + ci) as i64];
        if !ct.is_ensures {
            ctx.in_spec = true;
            let ok_r, ro, rl = vsmt_expr(ctx, ct.expr);
            ctx.in_spec = false;
            if !ok_r { break; }
            vsmt_add_loop_vc(ctx, ctx.path_o, ctx.path_l, ro, rl);
        }
        ci += 1;
    }
    if is_rec_cycle && ctx.ok {
        ctx.in_spec = true;
        let ok_dr, dro, drl = vsmt_expr(ctx, cf.decreases);
        ctx.in_spec = false;
        if !ok_dr {
            ctx.ok = false;
        } else {
            let t_off = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and (>= ");
            vsmt_append_slice(ctx.tmp_buf, dro, drl);
            ctx.tmp_buf.append(" 0) (< ");
            vsmt_append_slice(ctx.tmp_buf, dro, drl);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ctx.fn_dec_eo, ctx.fn_dec_el);
            ctx.tmp_buf.append("))");
            vsmt_add_loop_vc(ctx, ctx.path_o, ctx.path_l, t_off, ctx.tmp_buf.len - t_off);
        }
    }

    // Step B (S-017): Havoc EVERY mutable `TY_REF` & mutable slice/array parameter BEFORE assuming `ensures`!
    ai2 = 0;
    while ai2 < total_args && ctx.ok {
        let e1 = ctx.snap_stack[arg_mark + ai2 * 2 + 1];
        if e1.vid == 1 {
            let pt = vsmt_param_type_id(callee_fid, csp, ai2 as u32);
            let ok_hv, hvo, hvl = vsmt_mk_fresh_ty(ctx, pt);
            if !ok_hv {
                vsmt_set_fail(ctx, "unsupported mutable ref parameter type in modular call");
                break;
            }
            ctx.param_ov[ai2] = VsmtBind { vid: 0, off: hvo, len: hvl };
            vsmt_bind_var(ctx, e1.off as u32, hvo, hvl);
            let ok_hst, hst_id = vn_is_scalar_struct(pt);
            if ok_hst && hvo < 0 {
                let _ = vsmt_emit_struct_invs(ctx, hst_id, hvo, 2);
            }
        } else if e1.vid == 2 {
            let sub_spi = e1.off;
            let spi = vsmt_slice_root_slot(ctx, sub_spi);
            let pre_ao, pre_al = vsmt_get_slice_arr(ctx, spi);
            if spi >= 0 && spi < ctx.call_old_arrs.len {
                ctx.call_old_arrs[spi] = VsmtBind { vid: 0, off: pre_ao, len: pre_al };
            }
            let pre_lo, pre_ll = vsmt_get_slice_len(ctx, spi);
            if spi >= 0 && spi < ctx.call_old_lens.len {
                ctx.call_old_lens[spi] = VsmtBind { vid: 0, off: pre_lo, len: pre_ll };
            }
            let ok_ha, hao, hal = vsmt_mk_fresh_lv(ctx, VSMT_SYN_SLICE_BASE | (spi as u32));
            if !ok_ha { break; }
            vsmt_set_slice_arr(ctx, spi, hao, hal);
            let pt_c = vsmt_param_type_id(callee_fid, csp, ai2 as u32);
            let _, _, fsz_c = vn_is_array_like(pt_c);
            if fsz_c <= -2 && spi >= 0 {
                let ok_hl, hlo, hll = vsmt_mk_fresh_lv(ctx, VSMT_SYN_LEN_BASE | (spi as u32));
                if !ok_hl { break; }
                vsmt_set_slice_len(ctx, spi, hlo, hll);
            }
            let sbi = vsmt_find_sub_idx(ctx, sub_spi);
            if sbi >= 0 && ctx.sub_boffs[sbi].len > 0 {
                let fo = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(forall ((__k Int)) (=> (and (<= 0 __k) (< __k p_");
                sh_append_i64(ctx.tmp_buf, spi);
                ctx.tmp_buf.append("_len) (or (< __k ");
                vsmt_append_slice(ctx.tmp_buf, ctx.sub_boffs[sbi].off, ctx.sub_boffs[sbi].len);
                ctx.tmp_buf.append(") (>= __k (+ ");
                vsmt_append_slice(ctx.tmp_buf, ctx.sub_boffs[sbi].off, ctx.sub_boffs[sbi].len);
                ctx.tmp_buf.append(" p_");
                sh_append_i64(ctx.tmp_buf, sub_spi);
                ctx.tmp_buf.append("_len)))) (= (select ");
                vsmt_append_slice(ctx.tmp_buf, hao, hal);
                ctx.tmp_buf.append(" __k) (select ");
                vsmt_append_slice(ctx.tmp_buf, pre_ao, pre_al);
                ctx.tmp_buf.append(" __k))))");
                vsmt_add_scope_fact(ctx, fo, ctx.tmp_buf.len - fo);
            }
        }
        ai2 += 1;
    }

    // Step C: Inject returned scalar struct invariants + assume EVERY callee `ensures`!
    if !is_void_call && ctx.ok {
        let c_is_st, c_st_id = vn_is_scalar_struct(crt);
        if c_is_st && fro < 0 {
            let _ = vsmt_emit_struct_invs(ctx, c_st_id, fro, 2);
        }
    }
    ci = 0;
    while ci < cf.contracts_len && ctx.ok {
        let ct = g_ast_contracts[(cf.contracts_off + ci) as i64];
        if ct.is_ensures {
            ctx.in_spec = true;
            let ok_e, eo, el = vsmt_expr(ctx, ct.expr);
            ctx.in_spec = false;
            if !ok_e { break; }
            vsmt_add_scope_fact(ctx, eo, el);
        }
        ci += 1;
    }

    ctx.fn_id = old_fn;
    ctx.sp_id = old_sp;
    ctx.in_spec = old_in;
    ctx.res_o = old_ro;
    ctx.res_l = old_rl;
    ctx.active_enum_id = old_en;
    ctx.param_ov.clear();
    oi0 = 0;
    while oi0 < old_ov_len { ctx.param_ov.push(ctx.snap_stack[ov_save_mark + oi0]); oi0 += 1; }
    ctx.call_old_ov.clear();
    oi0 = 0;
    while oi0 < old_cov_len { ctx.call_old_ov.push(ctx.snap_stack[cov_save_mark + oi0]); oi0 += 1; }
    ctx.call_old_arrs.clear();
    oi0 = 0;
    while oi0 < old_coa_len { ctx.call_old_arrs.push(ctx.snap_stack[coa_save_mark + oi0]); oi0 += 1; }
    ctx.call_old_lens.clear();
    oi0 = 0;
    while oi0 < old_col_len { ctx.call_old_lens.push(ctx.snap_stack[col_save_mark + oi0]); oi0 += 1; }
    ctx.call_arg_nids.clear();
    oi0 = 0;
    while oi0 < old_can_len { ctx.call_arg_nids.push(ctx.snap_stack[can_save_mark + oi0].vid); oi0 += 1; }
    ctx.snap_stack.pop_n(ctx.snap_stack.len - arg_mark);
    if !ctx.ok { return false, 0, 0; }
    return true, fro, frl;
}

recursive fn vsmt_instantiate_broadcast(ctx: VsmtCtx&, bfid: u32, argc: u32,
                                        ao0: i64, al0: i64, ao1: i64, al1: i64, ao2: i64, al2: i64) {
    if !ctx.ok || ctx.in_broadcast || bfid == NO_ID || bfid >= g_ast_fns.len { return; }
    let bf = g_ast_fns[bfid as i64];
    if bf.params_len != argc || bf.contracts_len == 0 { return; }
    ctx.in_broadcast = true;
    defer { ctx.in_broadcast = false; }
    let bsp = vsmt_find_primary_spec(bfid);
    let old_fn = ctx.fn_id;
    let old_sp = ctx.sp_id;
    let old_in = ctx.in_spec;
    let b_base, b_cnt = vsmt_snap_binds(ctx);
    let pov_mark = ctx.snap_stack.len;
    let old_pov_len = ctx.param_ov.len;
    var oi: i64 = 0;
    while oi < old_pov_len { ctx.snap_stack.push(ctx.param_ov[oi]); oi += 1; }
    ctx.param_ov.clear();
    if argc >= 1 { ctx.param_ov.push(VsmtBind { vid: 0, off: ao0, len: al0 }); }
    if argc >= 2 { ctx.param_ov.push(VsmtBind { vid: 0, off: ao1, len: al1 }); }
    if argc >= 3 { ctx.param_ov.push(VsmtBind { vid: 0, off: ao2, len: al2 }); }
    ctx.fn_id = bfid;
    ctx.sp_id = bsp;
    ctx.in_spec = true;
    var req_o: i64 = 0; var req_l: i64 = 0;
    var ci:    u32 = 0;
    while ci < bf.contracts_len && ctx.ok {
        let ct = g_ast_contracts[(bf.contracts_off + ci) as i64];
        if !ct.is_ensures {
            let ok_r, ro, rl = vsmt_expr(ctx, ct.expr);
            if ok_r && rl > 0 {
                if req_l == 0 {
                    req_o = ro; req_l = rl;
                } else {
                    let no = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(and ");
                    vsmt_append_slice(ctx.tmp_buf, req_o, req_l);
                    ctx.tmp_buf.push(' ');
                    vsmt_append_slice(ctx.tmp_buf, ro, rl);
                    ctx.tmp_buf.push(')');
                    req_o = no; req_l = ctx.tmp_buf.len - no;
                }
            }
        }
        ci += 1;
    }
    ci = 0;
    while ci < bf.contracts_len && ctx.ok {
        let ct = g_ast_contracts[(bf.contracts_off + ci) as i64];
        if ct.is_ensures {
            let ok_e, eo, el = vsmt_expr(ctx, ct.expr);
            if ok_e && el > 0 {
                if req_l == 0 {
                    vsmt_add_scope_fact(ctx, eo, el);
                } else {
                    let imp_o = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(=> ");
                    vsmt_append_slice(ctx.tmp_buf, req_o, req_l);
                    ctx.tmp_buf.push(' ');
                    vsmt_append_slice(ctx.tmp_buf, eo, el);
                    ctx.tmp_buf.push(')');
                    vsmt_add_scope_fact(ctx, imp_o, ctx.tmp_buf.len - imp_o);
                }
            }
        }
        ci += 1;
    }
    ctx.fn_id = old_fn;
    ctx.sp_id = old_sp;
    ctx.in_spec = old_in;
    ctx.param_ov.clear();
    oi = 0;
    while oi < old_pov_len { ctx.param_ov.push(ctx.snap_stack[pov_mark + oi]); oi += 1; }
    ctx.snap_stack.pop_n(ctx.snap_stack.len - pov_mark);
    vsmt_restore_binds(ctx, b_base, b_cnt, true);
}

recursive fn vsmt_fire_broadcast_lemma(ctx: VsmtCtx&, bfid: u32) {
    if !ctx.ok || bfid == NO_ID || bfid >= g_ast_fns.len { return; }
    let bf = g_ast_fns[bfid as i64];
    let pc = bf.params_len;
    if pc == 0 {
        vsmt_instantiate_broadcast(ctx, bfid, 0, 0, 0, 0, 0, 0, 0);
        return;
    }
    let ulim = ctx.uf_app_fids.len;
    var ui: i64 = 0;
    while ui < ulim {
        if ctx.uf_arg_cnt[ui] == pc {
            vsmt_instantiate_broadcast(ctx, bfid, pc,
                                       ctx.uf_arg_o0[ui], ctx.uf_arg_l0[ui],
                                       ctx.uf_arg_o1[ui], ctx.uf_arg_l1[ui],
                                       ctx.uf_arg_o2[ui], ctx.uf_arg_l2[ui]);
        }
        ui += 1;
    }
    if pc == 1 && !vn_fn_ensures_has_opaque(bfid) && ctx.fn_id != NO_ID && ctx.fn_id < g_ast_fns.len {
        let cf = g_ast_fns[ctx.fn_id as i64];
        var pi: u32 = 0;
        while pi < cf.params_len {
            let pt = vsmt_param_type_id(ctx.fn_id, ctx.sp_id, pi);
            if pt != NO_ID && pt < g_ast_types.len && g_ast_types[vn_unwrap_ref(pt) as i64].kind == TY_INT {
                let po = ctx.tmp_buf.len;
                ctx.tmp_buf.append("p_");
                sh_append_i64(ctx.tmp_buf, pi);
                vsmt_instantiate_broadcast(ctx, bfid, 1, po, ctx.tmp_buf.len - po, 0, 0, 0, 0);
            }
            pi += 1;
        }
    }
}

recursive fn vsmt_stmt_or_expr(ctx: VsmtCtx&, nid: u32) -> bool, bool, i64, i64 {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false, false, 0, 0; }
    let n = g_ast_nodes[nid as i64];
    if vsmt_is_contract_call(nid) { return true, false, 0, 0; }
    let is_ap, ok_ap = vsmt_tr_assert_or_prove_stmt(ctx, nid);
    if is_ap { return ok_ap, false, 0, 0; }
    if n.kind == NK_INLINEBLOCK { return vsmt_stmt_or_expr(ctx, n.c); }
    if n.kind == NK_EARLYBLOCK { return vsmt_stmt_or_expr(ctx, n.a); }
    if n.kind == NK_BLOCK { return vsmt_block_value(ctx, nid, 0); }
    if n.kind == NK_ASSIGN { return vsmt_tr_assign_stmt(ctx, n), false, 0, 0; }
    if n.kind == NK_INCDEC { return vsmt_tr_incdec_stmt(ctx, n), false, 0, 0; }
    if n.kind == NK_WHILE { return vsmt_tr_while_loop(ctx, nid), false, 0, 0; }
    if n.kind == NK_FORLOOP { return vsmt_tr_for_loop(ctx, nid), false, 0, 0; }
    if n.kind == NK_CALL {
        let is_cb, ok_cb, cbo, cbl = vsmt_tr_container_builtin(ctx, nid, true);
        if is_cb { return ok_cb, false, cbo, cbl; }
        let ok_mc, mco, mcl = vsmt_tr_modular_call(ctx, nid, true);
        if ok_mc { return true, mco < 0 || mcl > 0, mco, mcl; }
        if !ctx.ok { return false, false, 0, 0; }
    }
    if n.kind == NK_RETURN {
        let is_err_ret = n.text.len > 0 || (n.flags & NF_FLAG1) != 0;
        var ro_r: i64 = 0; var rl_r: i64 = 0;
        if n.b == 0 {
            ro_r = 0; rl_r = 0;
        } else if n.b == 1 {
            let ok_r, ro0, rl0 = vsmt_expr(ctx, g_ast_node_ids[n.a as i64]);
            if !ok_r { return false, false, 0, 0; }
            ro_r, rl_r = vsmt_coerce_opt(ctx, ro0, rl0, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, 0));
        } else if n.b >= 2 && n.b <= 8 {
            var roffs: i64[8] = [0; 8];
            var rlens: i64[8] = [0; 8];
            var ri:    u32    = 0;
            while ri < n.b {
                let ok_r, ro0, rl0 = vsmt_expr(ctx, g_ast_node_ids[(n.a + ri) as i64]);
                if !ok_r { return false, false, 0, 0; }
                let ro, rl = vsmt_coerce_opt(ctx, ro0, rl0, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, ri));
                roffs[ri as i64] = ro; rlens[ri as i64] = rl;
                ri += 1;
            }
            let f_off = ctx.sval_foff.len as u32;
            ri = 0;
            while ri < n.b { ctx.sval_foff.push(roffs[ri as i64]); ctx.sval_flen.push(rlens[ri as i64]); ri += 1; }
            ro_r, rl_r = vsmt_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | n.b, f_off, n.b);
        } else {
            vsmt_set_fail(ctx, "SMT VC supports 0 to 8 return values");
            return false, false, 0, 0;
        }
        if !vsmt_run_defers(ctx, ctx.defer_base, is_err_ret) { return false, false, 0, 0; }
        return true, true, ro_r, rl_r;
    }
    let ok_e, eo, el = vsmt_expr(ctx, nid);
    return ok_e, ok_e, eo, el;
}

fn vsmt_is_contract_call(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    if g_ast_nodes[nid as i64].kind != NK_CALL { return false; }
    let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    return bi == B_REQUIRE || bi == B_ENSURE;
}

fn vsmt_tr_assert_or_prove_stmt(ctx: VsmtCtx&, nid: u32) -> bool, bool {
    if nid == NO_ID || nid >= g_ast_nodes.len || g_ast_nodes[nid as i64].kind != NK_CALL {
        return false, false;
    }
    let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
    if bi != B_ASSERT && bi != B_PROVE { return false, false; }
    let cd = g_ast_calls[g_ast_nodes[nid as i64].b as i64];
    if cd.args_len != 1 {
        vsmt_set_fail(ctx, "assert/prove requires 1 boolean argument in SMT VC");
        return true, false;
    }
    let ok_c, co, cl = vsmt_expr(ctx, g_ast_node_ids[cd.args_off as i64]);
    if !ok_c { return true, false; }
    vsmt_add_loop_vc(ctx, ctx.path_o, ctx.path_l, co, cl);
    vsmt_add_scope_fact(ctx, co, cl);
    return true, true;
}

fn vsmt_push_mod_uniq(ctx: VsmtCtx&, vid: u32, base: i64) {
    var mi = base;
    while mi < ctx.mod_scratch.len {
        if ctx.mod_scratch[mi] == vid { return; }
        mi += 1;
    }
    ctx.mod_scratch.push(vid);
}

recursive fn vsmt_collect_mods(ctx: VsmtCtx&, nid: u32, base: i64) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_ASSIGN || k == NK_INCDEC {
        if n.a != NO_ID && n.a < g_ast_nodes.len {
            let lvn = g_ast_nodes[n.a as i64];
            if lvn.kind == NK_IDENT && n.a < g_tc_nsym.len && g_tc_nsym[n.a as i64] != NO_ID {
                let vid = g_tc_nsym[n.a as i64];
                let ok_l, _, _ = vsmt_lookup_var(ctx, vid);
                if ok_l { vsmt_push_mod_uniq(ctx, vid, base); }
            } else if lvn.kind == NK_INDEX {
                let spi = vsmt_ident_slice_param(ctx, lvn.a);
                let sroot = vsmt_slice_root_slot(ctx, spi);
                if sroot >= 0 {
                    let ety_m = vsmt_slice_elem_ty(ctx, sroot);
                    let ok_fs, fs_id = vn_is_flat_scalar_struct(ety_m);
                    if ok_fs {
                        let st_m = g_ast_structs[fs_id as i64];
                        var fp_m: u32 = 0; var fi_m: u32 = 0;
                        while fi_m < st_m.fields_len && fp_m < 8 {
                            if !g_ast_fields[(st_m.fields_off + fi_m) as i64].is_pad {
                                vsmt_push_mod_uniq(ctx, vsmt_soa_vid(sroot, fp_m), base);
                                fp_m += 1;
                            }
                            fi_m += 1;
                        }
                    } else {
                        vsmt_push_mod_uniq(ctx, VSMT_SYN_SLICE_BASE | (sroot as u32), base);
                    }
                } else if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_DOT {
                    let svid_a = vn_root_ident_var(lvn.a);
                    if svid_a != NO_ID {
                        let ok_sl, _, _ = vsmt_lookup_var(ctx, svid_a);
                        if ok_sl { vsmt_push_mod_uniq(ctx, svid_a, base); }
                    }
                }
            } else if lvn.kind == NK_DOT {
                if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_INDEX {
                    let ixn = g_ast_nodes[lvn.a as i64];
                    let spi = vsmt_ident_slice_param(ctx, ixn.a);
                    let sroot = vsmt_slice_root_slot(ctx, spi);
                    if sroot >= 0 {
                        let ety_m = vsmt_slice_elem_ty(ctx, sroot);
                        let ok_fs, fs_id = vn_is_flat_scalar_struct(ety_m);
                        if ok_fs {
                            let fi_d = vn_struct_field_idx(fs_id, lvn.text);
                            if fi_d >= 0 { vsmt_push_mod_uniq(ctx, vsmt_soa_vid(sroot, fi_d as u32), base); }
                        }
                    }
                } else {
                    let svid = vn_root_ident_var(n.a);
                    if svid != NO_ID {
                        let ok_sl, _, _ = vsmt_lookup_var(ctx, svid);
                        if ok_sl { vsmt_push_mod_uniq(ctx, svid, base); }
                    }
                }
            }
        }
        if n.b != NO_ID { vsmt_collect_mods(ctx, n.b, base); }
        return;
    }
    if k == NK_CALL {
        let cbi, crecv, carg = vn_container_call_info(nid);
        if cbi == B_PUSH || cbi == B_POP || cbi == B_POP_N || cbi == B_CLEAR {
            let spi = vsmt_ident_slice_param(ctx, crecv);
            let sroot = vsmt_slice_root_slot(ctx, spi);
            if sroot >= 0 {
                if cbi == B_PUSH { vsmt_push_mod_uniq(ctx, VSMT_SYN_SLICE_BASE | (sroot as u32), base); }
                vsmt_push_mod_uniq(ctx, VSMT_SYN_LEN_BASE | (sroot as u32), base);
            }
            if carg != NO_ID { vsmt_collect_mods(ctx, carg, base); }
            return;
        }
        let cfid = vsmt_resolve_callee_fn(nid);
        if cfid != NO_ID {
            let cf = g_ast_fns[cfid as i64];
            let cd = g_ast_calls[n.b as i64];
            let has_recv = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                           g_ast_nodes[n.a as i64].a != NO_ID && (g_ast_nodes[n.a as i64].flags & NF_FLAG0) == 0 &&
                           (cd.args_len + 1) == cf.params_len;
            let total_args = if has_recv { cd.args_len + 1 } else { cd.args_len };
            if total_args == cf.params_len {
                let csp_e = vn_resolve_callee_spec(nid);
                let csp = if csp_e != NO_ID { csp_e } else { vsmt_find_primary_spec(cfid) };
                var ai: u32 = 0;
                while ai < total_args {
                    let an = if has_recv && ai == 0 { g_ast_nodes[n.a as i64].a }
                             else { g_ast_node_ids[(cd.args_off + (if has_recv { ai - 1 } else { ai })) as i64] };
                    let pt = vsmt_param_type_id(cfid, csp, ai);
                    if vsmt_is_supported_slice(pt) {
                        let spi = vsmt_ident_slice_param(ctx, an);
                        let sroot = vsmt_slice_root_slot(ctx, spi);
                        if sroot >= 0 && (g_ast_types[pt as i64].flags & TYF_CONST) == 0 {
                            vsmt_push_mod_uniq(ctx, VSMT_SYN_SLICE_BASE | (sroot as u32), base);
                            let _, _, fsz_m = vn_is_array_like(pt);
                            if fsz_m <= -2 { vsmt_push_mod_uniq(ctx, VSMT_SYN_LEN_BASE | (sroot as u32), base); }
                        }
                    } else if pt != NO_ID && pt < g_ast_types.len && g_ast_types[pt as i64].kind == TY_REF &&
                              (g_ast_types[pt as i64].flags & TYF_CONST) == 0 &&
                              an != NO_ID && an < g_ast_nodes.len && g_ast_nodes[an as i64].kind == NK_IDENT &&
                              an < g_tc_nsym.len && g_tc_nsym[an as i64] != NO_ID {
                        let vid = g_tc_nsym[an as i64];
                        let ok_vl, _, _ = vsmt_lookup_var(ctx, vid);
                        if ok_vl { vsmt_push_mod_uniq(ctx, vid, base); }
                    }
                    ai += 1;
                }
            }
        }
        return;
    }
    if k == NK_RETURN {
        var ri: u32 = 0;
        while ri < n.b { vsmt_collect_mods(ctx, g_ast_node_ids[(n.a + ri) as i64], base); ri += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var vi: u32 = 0;
        while vi < vd.inits_len { vsmt_collect_mods(ctx, g_ast_node_ids[(vd.inits_off + vi) as i64], base); vi += 1; }
        return;
    }
    if k == NK_BINARY {
        vsmt_collect_mods(ctx, n.a, base);
        vsmt_collect_mods(ctx, n.b, base);
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_DOT {
        vsmt_collect_mods(ctx, n.a, base);
        return;
    }
    if k == NK_MATCHEXPR {
        vsmt_collect_mods(ctx, n.a, base);
        var mi: u32 = 0;
        while mi < n.c {
            vsmt_collect_mods(ctx, g_ast_arms[(n.b + mi) as i64].body, base);
            mi += 1;
        }
        return;
    }
    if k == NK_INLINEBLOCK { vsmt_collect_mods(ctx, n.c, base); return; }
    if k == NK_EARLYBLOCK { vsmt_collect_mods(ctx, n.a, base); return; }
    if k == NK_DEFER { vsmt_collect_mods(ctx, n.a, base); return; }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            vsmt_collect_mods(ctx, g_ast_node_ids[(n.a + i) as i64], base);
            i += 1;
        }
        if n.c != NO_ID { vsmt_collect_mods(ctx, n.c, base); }
        return;
    }
    if k == NK_IFEXPR {
        vsmt_collect_mods(ctx, n.b, base);
        vsmt_collect_mods(ctx, n.c, base);
        return;
    }
    if k == NK_WHILE { vsmt_collect_mods(ctx, n.b, base); return; }
    if k == NK_FORLOOP { vsmt_collect_mods(ctx, g_ast_fors[n.b as i64].body, base); return; }
}

fn vsmt_mk_fresh_lv(ctx: VsmtCtx&, vid: u32) -> bool, i64, i64 {
    if (vid & 0xF0000000) == VSMT_SYN_SOA_BASE {
        let key = vid & 0x0FFFFFFF;
        let spi = (key >> 4) as i64;
        let fpos = key & 15;
        let et = vsmt_slice_elem_ty(ctx, spi);
        let ok_fs, fs_id = vn_is_flat_scalar_struct(et);
        var fty = NO_ID;
        if ok_fs {
            let st_f = g_ast_structs[fs_id as i64];
            var fp: u32 = 0; var fi: u32 = 0;
            while fi < st_f.fields_len {
                let fl = g_ast_fields[(st_f.fields_off + fi) as i64];
                if !fl.is_pad {
                    if fp == fpos { fty = fl.type_id; break; }
                    fp += 1;
                }
                fi += 1;
            }
        }
        let ftk = if fty != NO_ID && fty < g_ast_types.len { g_ast_types[fty as i64].kind } else { TY_INT };
        let id = ctx.next_lv;
        ctx.next_lv += 1;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("lv_");
        sh_append_i64(ctx.tmp_buf, id);
        let len = ctx.tmp_buf.len - off;
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(if ftk == TY_BOOL { " (Array Int Bool))\n" } else if ftk == TY_FLT { " (Array Int Real))\n" } else { " (Array Int Int))\n" });
        return true, off, len;
    }
    if (vid & 0xF0000000) == VSMT_SYN_LEN_BASE {
        let spi = (vid & 0x0FFFFFFF) as i64;
        let cap = vsmt_slice_cap(ctx, spi);
        let id = ctx.next_lv;
        ctx.next_lv += 1;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("lv_");
        sh_append_i64(ctx.tmp_buf, id);
        let len = ctx.tmp_buf.len - off;
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(" Int)\n(assert (and (<= 0 lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(") (<= lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.push(' ');
        sh_append_i64(ctx.decls_buf, if cap > 0 { cap } else { 9223372036854775807 });
        ctx.decls_buf.append(")))\n");
        return true, off, len;
    }
    if (vid & 0xF0000000) == VSMT_SYN_SLICE_BASE {
        let spi = (vid & 0x0FFFFFFF) as i64;
        let et = vsmt_slice_elem_ty(ctx, spi);
        if et == NO_ID || et >= g_ast_types.len {
            vsmt_set_fail(ctx, "unknown slice element type in SMT loop VC");
            return false, 0, 0;
        }
        let etk = g_ast_types[et as i64].kind;
        let id = ctx.next_lv;
        ctx.next_lv += 1;
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("lv_");
        sh_append_i64(ctx.tmp_buf, id);
        let len = ctx.tmp_buf.len - off;
        ctx.decls_buf.append("(declare-const lv_");
        sh_append_i64(ctx.decls_buf, id);
        ctx.decls_buf.append(if etk == TY_BOOL { " (Array Int Bool))\n" } else { " (Array Int Int))\n" });
        if etk == TY_INT {
            let elo = vsmt_int_lo_str(g_ast_types[et as i64].storage);
            let ehi = vsmt_int_hi_str(g_ast_types[et as i64].storage);
            if elo.len > 0 && ehi.len > 0 {
                ctx.decls_buf.append("(assert (forall ((__e Int)) (=> (and (<= 0 __e) (< __e p_");
                sh_append_i64(ctx.decls_buf, spi);
                ctx.decls_buf.append("_len)) (and (<= ");
                ctx.decls_buf.append(elo);
                ctx.decls_buf.append(" (select lv_");
                sh_append_i64(ctx.decls_buf, id);
                ctx.decls_buf.append(" __e)) (<= (select lv_");
                sh_append_i64(ctx.decls_buf, id);
                ctx.decls_buf.append(" __e) ");
                ctx.decls_buf.append(ehi);
                ctx.decls_buf.append(")))))\n");
            }
        }
        return true, off, len;
    }
    if vid == NO_ID || vid >= g_tc_vars.len {
        vsmt_set_fail(ctx, "unknown loop variable in SMT VC");
        return false, 0, 0;
    }
    let tid = g_tc_vars[vid as i64].type_id;
    let ok_st, st_id = vn_is_scalar_struct(tid);
    if ok_st {
        let st = g_ast_structs[st_id as i64];
        let f_off = ctx.sval_foff.len as u32;
        var f_len: u32 = 0;
        var fi:    u32 = 0;
        while fi < st.fields_len {
            let fl = g_ast_fields[(st.fields_off + fi) as i64];
            if !fl.is_pad {
                let ok_f, fo, flen = vsmt_mk_fresh_ty(ctx, fl.type_id);
                if !ok_f { return false, 0, 0; }
                ctx.sval_foff.push(fo);
                ctx.sval_flen.push(flen);
                f_len += 1;
            }
            fi += 1;
        }
        let so, sl = vsmt_mk_struct_val(ctx, st_id, f_off, f_len);
        return true, so, sl;
    }
    let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, tid);
    if !ok_f {
        vsmt_set_fail(ctx, "SMT loop VC supports integer, bool, struct, and slice modified variables");
        return false, 0, 0;
    }
    return true, fo, fl;
}

fn vsmt_mk_trunc_divmod(ctx: VsmtCtx&, is_div: bool, lo: i64, ll: i64, ro: i64, rl: i64) -> i64, i64 {
    let off = ctx.tmp_buf.len;
    if !is_div {
        // `%` is Euclidean (`docs/k_spec.md`), directly modeled by SMT-LIB `(mod a b)`.
        ctx.tmp_buf.append("(mod ");
        vsmt_append_slice(ctx.tmp_buf, lo, ll);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.push(')');
        return off, ctx.tmp_buf.len - off;
    }
    ctx.tmp_buf.append("(ite (>= ");
    vsmt_append_slice(ctx.tmp_buf, lo, ll);
    ctx.tmp_buf.append(" 0) (div ");
    vsmt_append_slice(ctx.tmp_buf, lo, ll);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, ro, rl);
    ctx.tmp_buf.append(") (- (div (- ");
    vsmt_append_slice(ctx.tmp_buf, lo, ll);
    ctx.tmp_buf.append(") ");
    vsmt_append_slice(ctx.tmp_buf, ro, rl);
    ctx.tmp_buf.append(")))");
    return off, ctx.tmp_buf.len - off;
}

fn vsmt_apply_assign_op(ctx: VsmtCtx&, op: u8, ty: u32, cur_o: i64, cur_l: i64, ro: i64, rl: i64, rhs_nid: u32) -> bool, i64, i64 {
    let uty = vn_unwrap_ref(ty);
    let is_flt = uty != NO_ID && uty < g_ast_types.len && g_ast_types[uty as i64].kind == TY_FLT;
    if op == TK_ASSIGN {
        if !is_flt { vsmt_add_range_ovf(ctx, ty, ro, rl); }
        return true, ro, rl;
    }
    if is_flt {
        if op == TK_PLUSEQ || op == TK_MINUSEQ || op == TK_MULEQ || op == TK_DIVEQ {
            if op == TK_DIVEQ {
                let d0 = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(not (= ");
                vsmt_append_slice(ctx.tmp_buf, ro, rl);
                ctx.tmp_buf.append(" 0.0))");
                vsmt_add_cond_ovf(ctx, d0, ctx.tmp_buf.len - d0);
            }
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.push('(');
            if op == TK_PLUSEQ { ctx.tmp_buf.push('+'); }
            else if op == TK_MINUSEQ { ctx.tmp_buf.push('-'); }
            else if op == TK_MULEQ { ctx.tmp_buf.push('*'); }
            else { ctx.tmp_buf.push('/'); }
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(')');
            return true, off, ctx.tmp_buf.len - off;
        }
        vsmt_set_fail(ctx, "unsupported compound float assignment in SMT VC");
        return false, 0, 0;
    }
    if op == TK_PLUSEQ || op == TK_MINUSEQ || op == TK_MULEQ {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.push('(');
        if op == TK_PLUSEQ { ctx.tmp_buf.push('+'); }
        else if op == TK_MINUSEQ { ctx.tmp_buf.push('-'); }
        else { ctx.tmp_buf.push('*'); }
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.push(')');
        let len = ctx.tmp_buf.len - off;
        vsmt_add_range_ovf(ctx, ty, off, len);
        return true, off, len;
    }
    if op == TK_DIVEQ || op == TK_MODEQ {
        vsmt_add_div_ovf(ctx, uty, cur_o, cur_l, ro, rl);
        let doff, dlen = vsmt_mk_trunc_divmod(ctx, op == TK_DIVEQ, cur_o, cur_l, ro, rl);
        return true, doff, dlen;
    }
    if (op == TK_ANDEQ || op == TK_OREQ || op == TK_XOREQ) && vsmt_is_unsigned_bv_type(uty) {
        let name = if op == TK_ANDEQ { "bvand" } else if op == TK_OREQ { "bvor" } else { "bvxor" };
        let off = vsmt_emit_unsigned_bv_bin(ctx, name, vsmt_int_bit_width(uty), cur_o, cur_l, ro, rl);
        return true, off, ctx.tmp_buf.len - off;
    }
    if op == TK_ANDEQ {
        let is_c, cv = vsmt_ast_const_i64(rhs_nid);
        if is_c && cv == 0 {
            let off = ctx.tmp_buf.len; ctx.tmp_buf.push('0');
            return true, off, 1;
        }
        if is_c && cv > 0 {
            let p = (cv as u64) + 1;
            if p <= ((1 as u64) << 62) && (p & (p - 1)) == 0 {
                let off = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(mod ");
                vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
                ctx.tmp_buf.push(' ');
                sh_append_u64(ctx.tmp_buf, p);
                ctx.tmp_buf.push(')');
                return true, off, ctx.tmp_buf.len - off;
            }
        }
        let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, uty);
        if !ok_f { return false, 0, 0; }
        let ax_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(=> (and (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
        ctx.tmp_buf.append(") (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.append(")) (and (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, fo, fl);
        ctx.tmp_buf.append(") (<= ");
        vsmt_append_slice(ctx.tmp_buf, fo, fl);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
        ctx.tmp_buf.append(") (<= ");
        vsmt_append_slice(ctx.tmp_buf, fo, fl);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.append(")))");
        vsmt_add_scope_fact(ctx, ax_o, ctx.tmp_buf.len - ax_o);
        return true, fo, fl;
    }
    if op == TK_OREQ || op == TK_XOREQ {
        let is_c, cv = vsmt_ast_const_i64(rhs_nid);
        if is_c && cv == 0 { return true, cur_o, cur_l; }
        if op == TK_XOREQ && cur_l == rl && sh_bytes_eq(ctx.tmp_buf[cur_o..(cur_o + cur_l)], ctx.tmp_buf[ro..(ro + rl)]) {
            let off = ctx.tmp_buf.len; ctx.tmp_buf.push('0');
            return true, off, 1;
        }
        let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, uty);
        if !ok_f { return false, 0, 0; }
        let ax_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(=> (and (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
        ctx.tmp_buf.append(") (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.append(")) (and (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, fo, fl);
        ctx.tmp_buf.append(") (<= ");
        vsmt_append_slice(ctx.tmp_buf, fo, fl);
        ctx.tmp_buf.append(" (+ ");
        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.append("))");
        if op == TK_OREQ {
            ctx.tmp_buf.append(" (<= ");
            vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.append(") (<= ");
            vsmt_append_slice(ctx.tmp_buf, ro, rl);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, fo, fl);
            ctx.tmp_buf.push(')');
        }
        ctx.tmp_buf.append("))");
        vsmt_add_scope_fact(ctx, ax_o, ctx.tmp_buf.len - ax_o);
        return true, fo, fl;
    }
    if op == TK_SHLEQ || op == TK_SHREQ {
        let bw = vsmt_int_bit_width(uty);
        let so = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and (<= 0 ");
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.append(") (< ");
        vsmt_append_slice(ctx.tmp_buf, ro, rl);
        ctx.tmp_buf.push(' ');
        sh_append_i64(ctx.tmp_buf, bw);
        ctx.tmp_buf.append("))");
        vsmt_add_cond_ovf(ctx, so, ctx.tmp_buf.len - so);
        if vsmt_is_unsigned_bv_type(uty) {
            let off = vsmt_emit_unsigned_bv_bin(ctx, if op == TK_SHLEQ { "bvshl" } else { "bvlshr" },
                                                bw, cur_o, cur_l, ro, rl);
            return true, off, ctx.tmp_buf.len - off;
        }
        let is_c, cv = vsmt_ast_const_i64(rhs_nid);
        if is_c && cv >= 0 && cv < bw && cv <= 62 {
            let pow2 = (1 as u64) << (cv as u64);
            let off = ctx.tmp_buf.len;
            ctx.tmp_buf.append(if op == TK_SHLEQ { "(* " } else { "(div " });
            vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
            ctx.tmp_buf.push(' ');
            sh_append_u64(ctx.tmp_buf, pow2);
            ctx.tmp_buf.push(')');
            let len = ctx.tmp_buf.len - off;
            if op == TK_SHLEQ { vsmt_add_range_ovf(ctx, ty, off, len); }
            return true, off, len;
        }
        let ok_f, fo, fl = vsmt_mk_fresh_ty(ctx, uty);
        if !ok_f { return false, 0, 0; }
        if op == TK_SHLEQ { vsmt_add_range_ovf(ctx, ty, fo, fl); }
        return true, fo, fl;
    }
    vsmt_set_fail(ctx, "unsupported compound assignment in SMT VC");
    return false, 0, 0;
}

fn vsmt_tr_assign_core(ctx: VsmtCtx&, lhs_nid: u32, op: u8, rhs_nid: u32) -> bool {
    if lhs_nid == NO_ID || lhs_nid >= g_ast_nodes.len {
        vsmt_set_fail(ctx, "unsupported assignment target in SMT VC");
        return false;
    }
    let lvn = g_ast_nodes[lhs_nid as i64];
    if lvn.kind == NK_INDEX {
        let spi = vsmt_resolve_or_mk_subslice(ctx, lvn.a);
        if spi >= 0 {
            let ok_i, io0, il0 = vsmt_expr(ctx, lvn.b);
            if !ok_i { return false; }
            let io, il = vsmt_opt_deref(ctx, io0, il0);
            vsmt_add_bounds_ovf(ctx, spi, io, il);
            let eio, eil = vsmt_slice_eff_idx(ctx, spi, io, il);
            var ro: i64 = 0; var rl: i64 = 0;
            if rhs_nid == NO_ID {
                ro = ctx.tmp_buf.len; ctx.tmp_buf.push('1'); rl = 1;
            } else {
                let ok_r, ro0, rl0 = vsmt_expr(ctx, rhs_nid);
                if !ok_r { return false; }
                ro, rl = vsmt_opt_deref(ctx, ro0, rl0);
            }
            let et = vsmt_slice_elem_ty(ctx, spi);
            let ok_fs, fs_id = vn_is_flat_scalar_struct(et);
            if ok_fs {
                if op != TK_ASSIGN {
                    vsmt_set_fail(ctx, "compound assignment on struct slice element unsupported");
                    return false;
                }
                return vsmt_write_soa_elem(ctx, spi, fs_id, eio, eil, ro);
            }
            let ao, al = vsmt_get_slice_arr(ctx, spi);
            var cur_o: i64 = 0; var cur_l: i64 = 0;
            if op != TK_ASSIGN {
                cur_o = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(select ");
                vsmt_append_slice(ctx.tmp_buf, ao, al);
                ctx.tmp_buf.push(' ');
                vsmt_append_slice(ctx.tmp_buf, eio, eil);
                ctx.tmp_buf.push(')');
                cur_l = ctx.tmp_buf.len - cur_o;
            }
            let ok_op, vo, vl = vsmt_apply_assign_op(ctx, op, et, cur_o, cur_l, ro, rl, rhs_nid);
            if !ok_op { return false; }
            let soff = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(store ");
            vsmt_append_slice(ctx.tmp_buf, ao, al);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, eio, eil);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, vo, vl);
            ctx.tmp_buf.push(')');
            vsmt_set_slice_arr(ctx, spi, soff, ctx.tmp_buf.len - soff);
            return true;
        }
        // Fixed-size scalar array field inside a tracked struct (including guarded `T&?`): `s.data[i] = v` / `+= v` / `++`
        if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_DOT {
            let dotn = g_ast_nodes[lvn.a as i64];
            let ok_fa, fa_et, fa_sz = vn_fixed_arr_info(vsmt_node_ty(lvn.a));
            let svid = vn_root_ident_var(dotn.a);
            if ok_fa && svid != NO_ID {
                let ok_sl, so0, sl0 = vsmt_lookup_var(ctx, svid);
                var so = so0; var sl = sl0;
                var fa_opt_wrap = false;
                var fa_opt_tag: u32 = 0;
                var fa_opt_iso: i64 = 0; var fa_opt_isl: i64 = 0;
                if ok_sl && vsmt_is_opt_val(ctx, so) {
                    fa_opt_wrap = true;
                    fa_opt_tag = ctx.svals[((-so) - 1) as i64].st_id;
                    fa_opt_iso, fa_opt_isl = vsmt_opt_is_some(ctx, so);
                    vsmt_add_cond_ovf(ctx, fa_opt_iso, fa_opt_isl);
                    so, sl = vsmt_opt_deref(ctx, so, sl);
                }
                if ok_sl && so < 0 {
                    let sv = ctx.svals[((-so) - 1) as i64];
                    let fi = vn_struct_field_idx(sv.st_id, dotn.text);
                    if fi >= 0 && (fi as u32) < sv.f_len {
                        let ok_i, io0, il0 = vsmt_expr(ctx, lvn.b);
                        if !ok_i { return false; }
                        let io, il = vsmt_opt_deref(ctx, io0, il0);
                        let bo = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(and (<= 0 ");
                        vsmt_append_slice(ctx.tmp_buf, io, il);
                        ctx.tmp_buf.append(") (< ");
                        vsmt_append_slice(ctx.tmp_buf, io, il);
                        ctx.tmp_buf.push(' ');
                        sh_append_i64(ctx.tmp_buf, fa_sz);
                        ctx.tmp_buf.append("))");
                        vsmt_add_cond_ovf(ctx, bo, ctx.tmp_buf.len - bo);
                        var ro: i64 = 0; var rl: i64 = 0;
                        if rhs_nid == NO_ID {
                            ro = ctx.tmp_buf.len; ctx.tmp_buf.push('1'); rl = 1;
                        } else {
                            let ok_r, ro0, rl0 = vsmt_expr(ctx, rhs_nid);
                            if !ok_r { return false; }
                            ro, rl = vsmt_opt_deref(ctx, ro0, rl0);
                        }
                        let ao = ctx.sval_foff[(sv.f_off + (fi as u32)) as i64];
                        let al = ctx.sval_flen[(sv.f_off + (fi as u32)) as i64];
                        var cur_o: i64 = 0; var cur_l: i64 = 0;
                        if op != TK_ASSIGN {
                            cur_o = ctx.tmp_buf.len;
                            ctx.tmp_buf.append("(select ");
                            vsmt_append_slice(ctx.tmp_buf, ao, al);
                            ctx.tmp_buf.push(' ');
                            vsmt_append_slice(ctx.tmp_buf, io, il);
                            ctx.tmp_buf.push(')');
                            cur_l = ctx.tmp_buf.len - cur_o;
                        }
                        let ok_op, vo, vl = vsmt_apply_assign_op(ctx, op, fa_et, cur_o, cur_l, ro, rl, rhs_nid);
                        if !ok_op { return false; }
                        let soff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(store ");
                        vsmt_append_slice(ctx.tmp_buf, ao, al);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, io, il);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, vo, vl);
                        ctx.tmp_buf.push(')');
                        let slen = ctx.tmp_buf.len - soff;
                        let nf_off = ctx.sval_foff.len as u32;
                        var k_f: u32 = 0;
                        while k_f < sv.f_len {
                            if k_f == (fi as u32) {
                                ctx.sval_foff.push(soff); ctx.sval_flen.push(slen);
                            } else {
                                ctx.sval_foff.push(ctx.sval_foff[(sv.f_off + k_f) as i64]);
                                ctx.sval_flen.push(ctx.sval_flen[(sv.f_off + k_f) as i64]);
                            }
                            k_f += 1;
                        }
                        var nso, nsl = vsmt_mk_struct_val(ctx, sv.st_id, nf_off, sv.f_len);
                        if !vsmt_emit_struct_invs(ctx, sv.st_id, nso, 1) { return false; }
                        if fa_opt_wrap {
                            let of_off = ctx.sval_foff.len as u32;
                            ctx.sval_foff.push(fa_opt_iso); ctx.sval_flen.push(fa_opt_isl);
                            ctx.sval_foff.push(nso);        ctx.sval_flen.push(nsl);
                            nso, nsl = vsmt_mk_struct_val(ctx, fa_opt_tag, of_off, 2);
                        }
                        vsmt_bind_var(ctx, svid, nso, nsl);
                        return true;
                    }
                }
            }
        }
        vsmt_set_fail(ctx, "unsupported slice assignment target in SMT VC");
        return false;
    }
    if lvn.kind == NK_DOT {
        if lvn.a != NO_ID && lvn.a < g_ast_nodes.len && g_ast_nodes[lvn.a as i64].kind == NK_INDEX {
            let ixn = g_ast_nodes[lvn.a as i64];
            let spi = vsmt_resolve_or_mk_subslice(ctx, ixn.a);
            if spi >= 0 {
                let ety = vsmt_slice_elem_ty(ctx, spi);
                let ok_fs, fs_id = vn_is_flat_scalar_struct(ety);
                if ok_fs {
                    let fi = vn_struct_field_idx(fs_id, lvn.text);
                    if fi >= 0 {
                        let ok_i, io0, il0 = vsmt_expr(ctx, ixn.b);
                        if !ok_i { return false; }
                        let io, il = vsmt_opt_deref(ctx, io0, il0);
                        vsmt_add_bounds_ovf(ctx, spi, io, il);
                        let eio, eil = vsmt_slice_eff_idx(ctx, spi, io, il);
                        let cur_so, _ = vsmt_read_soa_elem(ctx, spi, fs_id, eio, eil);
                        let cur_sv = ctx.svals[((-cur_so) - 1) as i64];
                        let wo = ctx.sval_foff[(cur_sv.f_off + (fi as u32)) as i64];
                        let wl = ctx.sval_flen[(cur_sv.f_off + (fi as u32)) as i64];
                        var ro: i64 = 0; var rl: i64 = 0;
                        if rhs_nid == NO_ID {
                            ro = ctx.tmp_buf.len; ctx.tmp_buf.push('1'); rl = 1;
                        } else {
                            let ok_r, ro0, rl0 = vsmt_expr(ctx, rhs_nid);
                            if !ok_r { return false; }
                            ro, rl = vsmt_opt_deref(ctx, ro0, rl0);
                        }
                        var fty = NO_ID;
                        let st_f = g_ast_structs[fs_id as i64];
                        var fp2: i32 = 0; var fii2: u32 = 0;
                        while fii2 < st_f.fields_len {
                            let fl2 = g_ast_fields[(st_f.fields_off + fii2) as i64];
                            if !fl2.is_pad {
                                if fp2 == fi { fty = fl2.type_id; break; }
                                fp2 += 1;
                            }
                            fii2 += 1;
                        }
                        let ok_op, nfo, nfl = vsmt_apply_assign_op(ctx, op, fty, wo, wl, ro, rl, rhs_nid);
                        if !ok_op { return false; }
                        let nf_off = ctx.sval_foff.len as u32;
                        var k_f: u32 = 0;
                        while k_f < cur_sv.f_len {
                            if k_f == (fi as u32) {
                                ctx.sval_foff.push(nfo); ctx.sval_flen.push(nfl);
                            } else {
                                ctx.sval_foff.push(ctx.sval_foff[(cur_sv.f_off + k_f) as i64]);
                                ctx.sval_flen.push(ctx.sval_flen[(cur_sv.f_off + k_f) as i64]);
                            }
                            k_f += 1;
                        }
                        let nel_o, _ = vsmt_mk_struct_val(ctx, fs_id, nf_off, cur_sv.f_len);
                        if !vsmt_emit_struct_invs(ctx, fs_id, nel_o, 1) { return false; }
                        let ao, al = vsmt_get_soa_arr(ctx, spi, fi as u32);
                        let soff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(store ");
                        vsmt_append_slice(ctx.tmp_buf, ao, al);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, eio, eil);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, nfo, nfl);
                        ctx.tmp_buf.push(')');
                        vsmt_set_soa_arr(ctx, spi, fi as u32, soff, ctx.tmp_buf.len - soff);
                        return true;
                    }
                }
            }
        }
        var chain: u32[8] = [0; 8];
        var depth: i64    = 0;
        var cur_n = lhs_nid;
        while cur_n != NO_ID && cur_n < g_ast_nodes.len && g_ast_nodes[cur_n as i64].kind == NK_DOT && depth < 8 {
            chain[depth] = cur_n;
            depth += 1;
            cur_n = g_ast_nodes[cur_n as i64].a;
        }
        if cur_n != NO_ID && cur_n < g_ast_nodes.len && g_ast_nodes[cur_n as i64].kind == NK_IDENT {
            let svid = if cur_n < g_tc_nsym.len { g_tc_nsym[cur_n as i64] } else { NO_ID };
            var ok_s = false;
            var cur_so: i64 = 0; var cur_sl: i64 = 0;
            if svid != NO_ID {
                let ok_l, lo_s, ll_s = vsmt_lookup_var(ctx, svid);
                ok_s = ok_l; cur_so = lo_s; cur_sl = ll_s;
            }
            var opt_wrap = false;
            var opt_tag: u32 = 0;
            var opt_iso: i64 = 0; var opt_isl: i64 = 0;
            if ok_s && vsmt_is_opt_val(ctx, cur_so) {
                opt_wrap = true;
                opt_tag = ctx.svals[((-cur_so) - 1) as i64].st_id;
                opt_iso, opt_isl = vsmt_opt_is_some(ctx, cur_so);
                vsmt_add_cond_ovf(ctx, opt_iso, opt_isl);
                cur_so, cur_sl = vsmt_opt_deref(ctx, cur_so, cur_sl);
            }
            if ok_s && cur_so < 0 {
                var parents: i64[8] = [0; 8];
                var fidxs:   i32[8] = [0; 8];
                var ok_chain = true;
                var ci = depth - 1;
                var wo = cur_so; var wl = cur_sl;
                var lev: i64 = 0;
                while ci >= 0 {
                    if wo >= 0 { ok_chain = false; break; }
                    let sidx = (-wo) - 1;
                    if sidx < 0 || sidx >= ctx.svals.len { ok_chain = false; break; }
                    let sv = ctx.svals[sidx];
                    let fi = vn_struct_field_idx(sv.st_id, g_ast_nodes[chain[ci] as i64].text);
                    if fi < 0 || (fi as u32) >= sv.f_len { ok_chain = false; break; }
                    parents[lev] = sidx;
                    fidxs[lev] = fi;
                    let pos = (sv.f_off + (fi as u32)) as i64;
                    wo = ctx.sval_foff[pos]; wl = ctx.sval_flen[pos];
                    lev += 1;
                    ci -= 1;
                }
                if ok_chain && lev == depth {
                    var ro: i64 = 0; var rl: i64 = 0;
                    if rhs_nid == NO_ID {
                        ro = ctx.tmp_buf.len; ctx.tmp_buf.push('1'); rl = 1;
                    } else {
                        let ok_r, ro0, rl0 = vsmt_expr(ctx, rhs_nid);
                        if !ok_r { return false; }
                        ro, rl = vsmt_opt_deref(ctx, ro0, rl0);
                    }
                    let leaf_sv = ctx.svals[parents[depth - 1]];
                    let leaf_fi = fidxs[depth - 1];
                    var leaf_ty = vsmt_node_ty(lhs_nid);
                    if leaf_sv.st_id < g_ast_structs.len {
                        let pst = g_ast_structs[leaf_sv.st_id as i64];
                        var fpos: i32 = 0;
                        var fii:  u32 = 0;
                        while fii < pst.fields_len {
                            let fl = g_ast_fields[(pst.fields_off + fii) as i64];
                            if !fl.is_pad {
                                if fpos == leaf_fi { leaf_ty = fl.type_id; break; }
                                fpos += 1;
                            }
                            fii += 1;
                        }
                    }
                    let ok_op, new_fo, new_fl = vsmt_apply_assign_op(ctx, op, leaf_ty, wo, wl, ro, rl, rhs_nid);
                    if !ok_op { return false; }
                    var rbo = new_fo; var rbl = new_fl;
                    var ri = depth - 1;
                    while ri >= 0 {
                        let psv = ctx.svals[parents[ri]];
                        let pfi = fidxs[ri] as u32;
                        let f_off = ctx.sval_foff.len as u32;
                        var j: u32 = 0;
                        while j < psv.f_len {
                            if j == pfi {
                                ctx.sval_foff.push(rbo); ctx.sval_flen.push(rbl);
                            } else {
                                ctx.sval_foff.push(ctx.sval_foff[(psv.f_off + j) as i64]);
                                ctx.sval_flen.push(ctx.sval_flen[(psv.f_off + j) as i64]);
                            }
                            j += 1;
                        }
                        rbo, rbl = vsmt_mk_struct_val(ctx, psv.st_id, f_off, psv.f_len);
                        ri -= 1;
                    }
                    if opt_wrap {
                        let of_off = ctx.sval_foff.len as u32;
                        ctx.sval_foff.push(opt_iso); ctx.sval_flen.push(opt_isl);
                        ctx.sval_foff.push(rbo);     ctx.sval_flen.push(rbl);
                        rbo, rbl = vsmt_mk_struct_val(ctx, opt_tag, of_off, 2);
                    }
                    vsmt_bind_var(ctx, svid, rbo, rbl);
                    return true;
                }
            }
        }
    }
    if lvn.kind != NK_IDENT || lhs_nid >= g_tc_nsym.len || g_tc_nsym[lhs_nid as i64] == NO_ID {
        vsmt_set_fail(ctx, "unsupported assignment target in SMT VC");
        return false;
    }
    let vid = g_tc_nsym[lhs_nid as i64];
    var ro0: i64 = 0; var rl0: i64 = 0;
    if rhs_nid == NO_ID {
        ro0 = ctx.tmp_buf.len; ctx.tmp_buf.push('1'); rl0 = 1;
    } else {
        let ok_r, ro_t, rl_t = vsmt_expr(ctx, rhs_nid);
        if !ok_r { return false; }
        ro0 = ro_t; rl0 = rl_t;
    }
    let vty = g_tc_vars[vid as i64].type_id;
    let ok_opt_v, opt_sub = vn_is_opt_ref(vty);
    if ok_opt_v {
        if op == TK_ASSIGN && vsmt_is_opt_val(ctx, ro0) {
            vsmt_bind_var(ctx, vid, ro0, rl0);
            return true;
        }
        let ok_cur, cur_o, cur_l = vsmt_lookup_var(ctx, vid);
        let is_param_ref = (g_tc_vars[vid as i64].flags & VF_ISPARAM) != 0 && (g_tc_vars[vid as i64].flags & VF_ISVAR) == 0;
        if op == TK_ASSIGN && !is_param_ref {
            let to = ctx.tmp_buf.len;
            ctx.tmp_buf.append("true");
            let no, nl = vsmt_mk_opt_val(ctx, opt_sub, to, 4, ro0, rl0);
            vsmt_bind_var(ctx, vid, no, nl);
            return true;
        }
        if !ok_cur || !vsmt_is_opt_val(ctx, cur_o) {
            vsmt_set_fail(ctx, "untracked optional ref assignment in SMT VC");
            return false;
        }
        let iso, isl = vsmt_opt_is_some(ctx, cur_o);
        vsmt_add_cond_ovf(ctx, iso, isl);
        let co, cl = vsmt_opt_deref(ctx, cur_o, cur_l);
        let ro, rl = vsmt_opt_deref(ctx, ro0, rl0);
        let ok_op, nvo, nvl = vsmt_apply_assign_op(ctx, op, opt_sub, co, cl, ro, rl, rhs_nid);
        if !ok_op { return false; }
        let no, nl = vsmt_mk_opt_val(ctx, opt_sub, iso, isl, nvo, nvl);
        vsmt_bind_var(ctx, vid, no, nl);
        return true;
    }
    let ro, rl = vsmt_opt_deref(ctx, ro0, rl0);
    if op == TK_ASSIGN {
        vsmt_bind_var(ctx, vid, ro, rl);
        return true;
    }
    let ok_c, co, cl = vsmt_lookup_var(ctx, vid);
    if !ok_c { vsmt_set_fail(ctx, "untracked compound assignment var in SMT VC"); return false; }
    let ok_op, no, nl = vsmt_apply_assign_op(ctx, op, vty, co, cl, ro, rl, rhs_nid);
    if !ok_op { return false; }
    vsmt_bind_var(ctx, vid, no, nl);
    return true;
}

fn vsmt_tr_assign_stmt(ctx: VsmtCtx&, sn: AstNode) -> bool {
    return vsmt_tr_assign_core(ctx, sn.a, sn.op, sn.b);
}

fn vsmt_add_loop_vc(ctx: VsmtCtx&, ao: i64, al: i64, go: i64, gl: i64) {
    ctx.has_loop_vc = true;
    ctx.loop_vc_buf.push(' ');
    if al > 0 {
        ctx.loop_vc_buf.append("(and ");
        ctx.loop_vc_buf.append(ctx.tmp_buf[ao..(ao + al)]);
        ctx.loop_vc_buf.append(" (not ");
        ctx.loop_vc_buf.append(ctx.tmp_buf[go..(go + gl)]);
        ctx.loop_vc_buf.append("))");
    } else {
        ctx.loop_vc_buf.append("(not ");
        ctx.loop_vc_buf.append(ctx.tmp_buf[go..(go + gl)]);
        ctx.loop_vc_buf.push(')');
    }
}

fn vsmt_tr_invs(ctx: VsmtCtx&, ioff: u32, ilen: u32) -> bool, i64, i64 {
    let saved_spec = ctx.in_spec;
    ctx.in_spec = true;
    if ilen == 0 {
        let off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("true");
        ctx.in_spec = saved_spec;
        return true, off, 4;
    }
    var cur_o: i64 = 0;
    var cur_l: i64 = 0;
    var ii:    u32 = 0;
    while ii < ilen {
        let ct = g_ast_contracts[(ioff + ii) as i64];
        let ok_e, eo, el = vsmt_expr(ctx, ct.expr);
        if !ok_e { ctx.in_spec = saved_spec; return false, 0, 0; }
        if ii == 0 {
            cur_o = eo; cur_l = el;
        } else {
            let no = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and ");
            vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, eo, el);
            ctx.tmp_buf.push(')');
            cur_o = no;
            cur_l = ctx.tmp_buf.len - no;
        }
        ii += 1;
    }
    ctx.in_spec = saved_spec;
    return true, cur_o, cur_l;
}

fn vsmt_tr_incdec_stmt(ctx: VsmtCtx&, sn: AstNode) -> bool {
    return vsmt_tr_assign_core(ctx, sn.a, if sn.op == TK_DEC { TK_MINUSEQ } else { TK_PLUSEQ }, NO_ID);
}

recursive fn vsmt_tr_loop_stmt(ctx: VsmtCtx&, nid: u32) -> bool, bool {
    if !ctx.ok || nid == NO_ID || nid >= g_ast_nodes.len { return false, false; }
    let sn = g_ast_nodes[nid as i64];
    let sk = sn.kind;
    if vsmt_is_contract_call(nid) { return true, false; }
    let is_ap, ok_ap = vsmt_tr_assert_or_prove_stmt(ctx, nid);
    if is_ap { return ok_ap, false; }
    if sk == NK_BLOCK {
        let saved_b = ctx.binds.len;
        let saved_d = ctx.defer_stack.len;
        let is_g = (sn.flags & NF_FLAG6) != 0;
        let saved_sp = ctx.in_spec;
        if is_g { ctx.in_spec = true; }
        var i: u32 = 0;
        while i < sn.b {
            let ok_s, ex_s = vsmt_tr_loop_stmt(ctx, g_ast_node_ids[(sn.a + i) as i64]);
            if !ok_s {
                ctx.in_spec = saved_sp;
                ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false;
            }
            if ex_s {
                ctx.in_spec = saved_sp;
                ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return true, true;
            }
            i += 1;
        }
        if sn.c != NO_ID {
            let ok_c, ex_c = vsmt_tr_loop_stmt(ctx, sn.c);
            if ok_c && !ex_c && !vsmt_run_defers(ctx, saved_d) {
                ctx.in_spec = saved_sp;
                ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
                ctx.binds.pop_n(ctx.binds.len - saved_b);
                return false, false;
            }
            ctx.in_spec = saved_sp;
            ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
            ctx.binds.pop_n(ctx.binds.len - saved_b);
            return ok_c, ex_c;
        }
        let ok_df = vsmt_run_defers(ctx, saved_d);
        ctx.in_spec = saved_sp;
        ctx.defer_stack.pop_n(ctx.defer_stack.len - saved_d);
        ctx.binds.pop_n(ctx.binds.len - saved_b);
        return ok_df, false;
    }
    if sk == NK_VARDECL {
        let vd = g_ast_vardecls[sn.b as i64];
        let dc = bce_vardecl_def_count(nid);
        let is_g = (sn.flags & NF_FLAG6) != 0;
        let saved_sp = ctx.in_spec;
        if is_g { ctx.in_spec = true; }
        if dc >= 2 && dc <= 8 && vd.inits_len == 1 {
            let ok_i, io, _ = vsmt_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
            ctx.in_spec = saved_sp;
            if !ok_i || io >= 0 { vsmt_set_fail(ctx, "multi-var decl expects tuple call result"); return false, false; }
            let tsv = ctx.svals[((-io) - 1) as i64];
            if (tsv.st_id & VN_TUPLE_TAG_BASE) == 0 || tsv.f_len != dc {
                vsmt_set_fail(ctx, "multi-var decl arity mismatch");
                return false, false;
            }
            var di: u32 = 0;
            while di < dc {
                let dvid = bce_vardecl_def_at(nid, di);
                let dvty = if dvid != NO_ID && dvid < g_tc_vars.len { g_tc_vars[dvid as i64].type_id } else { NO_ID };
                let pos = (tsv.f_off + di) as i64;
                let co, cl = vsmt_coerce_opt(ctx, ctx.sval_foff[pos], ctx.sval_flen[pos], dvty);
                vsmt_bind_var(ctx, dvid, co, cl);
                di += 1;
            }
            return true, false;
        }
        if dc != 1 || vd.inits_len != 1 {
            ctx.in_spec = saved_sp;
            vsmt_set_fail(ctx, "unsupported multi-var decl in loop body");
            return false, false;
        }
        let vid = bce_vardecl_def_at(nid, 0);
        let ok_i, io0, il0 = vsmt_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
        ctx.in_spec = saved_sp;
        if !ok_i { return false, false; }
        let vty = if vid != NO_ID && vid < g_tc_vars.len { g_tc_vars[vid as i64].type_id } else { NO_ID };
        let io, il = vsmt_coerce_opt(ctx, io0, il0, vty);
        vsmt_bind_var(ctx, vid, io, il);
        return true, false;
    }
    if sk == NK_DEFER {
        ctx.defer_stack.push(nid);
        return true, false;
    }
    if sk == NK_ASSIGN { return vsmt_tr_assign_stmt(ctx, sn), false; }
    if sk == NK_INCDEC { return vsmt_tr_incdec_stmt(ctx, sn), false; }
    if sk == NK_WHILE { return vsmt_tr_while_loop(ctx, nid), false; }
    if sk == NK_FORLOOP { return vsmt_tr_for_loop(ctx, nid), false; }
    if sk == NK_CALL {
        let ok_mc, _, _ = vsmt_tr_modular_call(ctx, nid, true);
        if ok_mc { return true, false; }
        if !ctx.ok { return false, false; }
    }
    if sk == NK_RETURN {
        if ctx.ens_expr_nid == NO_ID {
            vsmt_set_fail(ctx, "early return in loop requires active postcondition");
            return false, false;
        }
        var ro: i64 = 0; var rl: i64 = 0;
        if sn.b == 1 {
            let ok_r, o_r0, l_r0 = vsmt_expr(ctx, g_ast_node_ids[sn.a as i64]);
            if !ok_r { return false, false; }
            ro, rl = vsmt_coerce_opt(ctx, o_r0, l_r0, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, 0));
        } else if sn.b >= 2 && sn.b <= 8 {
            var roffs: i64[8] = [0; 8];
            var rlens: i64[8] = [0; 8];
            var ri:    u32    = 0;
            while ri < sn.b {
                let ok_r, o_r0, l_r0 = vsmt_expr(ctx, g_ast_node_ids[(sn.a + ri) as i64]);
                if !ok_r { return false, false; }
                let o_r, l_r = vsmt_coerce_opt(ctx, o_r0, l_r0, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, ri));
                roffs[ri as i64] = o_r; rlens[ri as i64] = l_r;
                ri += 1;
            }
            let f_off = ctx.sval_foff.len as u32;
            ri = 0;
            while ri < sn.b { ctx.sval_foff.push(roffs[ri as i64]); ctx.sval_flen.push(rlens[ri as i64]); ri += 1; }
            ro, rl = vsmt_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | sn.b, f_off, sn.b);
        } else if sn.b != 0 {
            vsmt_set_fail(ctx, "SMT VC supports 0 to 8 early return values");
            return false, false;
        }
        let is_err_ret = sn.text.len > 0 || (sn.flags & NF_FLAG1) != 0;
        if !vsmt_run_defers(ctx, ctx.defer_base, is_err_ret) { return false, false; }
        let rao, ral = vsmt_conjoin_scope_assumps(ctx, ctx.path_o, ctx.path_l, ctx.cur_sa_mark);
        let sv_ro = ctx.res_o; let sv_rl = ctx.res_l; let sv_sp = ctx.in_spec;
        ctx.res_o = ro; ctx.res_l = rl; ctx.in_spec = true;
        let ok_g, go, gl = vsmt_expr(ctx, ctx.ens_expr_nid);
        ctx.in_spec = sv_sp; ctx.res_o = sv_ro; ctx.res_l = sv_rl;
        if !ok_g { return false, false; }
        vsmt_add_loop_vc(ctx, rao, ral, go, gl);
        return true, true;
    }
    if sk == NK_BREAK {
        if sn.a != NO_ID {
            vsmt_set_fail(ctx, "break with value unsupported in verified loop");
            return false, false;
        }
        ctx.cur_has_break = true;
        if !vsmt_run_defers(ctx, ctx.cur_loop_d) { return false, false; }
        let bao, bal = vsmt_conjoin_scope_assumps(ctx, ctx.path_o, ctx.path_l, ctx.cur_sa_mark);
        let ok_ib, ibo, ibl = vsmt_tr_invs(ctx, ctx.cur_inv_off, ctx.cur_inv_len);
        if !ok_ib { return false, false; }
        vsmt_add_loop_vc(ctx, bao, bal, ibo, ibl);
        return true, true;
    }
    if sk == NK_CONTINUE {
        if !vsmt_run_defers(ctx, ctx.cur_loop_d) { return false, false; }
        let cao, cal = vsmt_conjoin_scope_assumps(ctx, ctx.path_o, ctx.path_l, ctx.cur_sa_mark);
        let saved_fb = ctx.binds.len;
        if ctx.cur_for_vid != NO_ID && ctx.cur_for_ial > 0 {
            let inc_o = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(+ ");
            vsmt_append_slice(ctx.tmp_buf, ctx.cur_for_iao, ctx.cur_for_ial);
            ctx.tmp_buf.append(" 1)");
            vsmt_bind_var(ctx, ctx.cur_for_vid, inc_o, ctx.tmp_buf.len - inc_o);
        }
        let ok_ic, ico, icl = vsmt_tr_invs(ctx, ctx.cur_inv_off, ctx.cur_inv_len);
        if !ok_ic {
            if ctx.binds.len > saved_fb { ctx.binds.pop_n(ctx.binds.len - saved_fb); }
            return false, false;
        }
        vsmt_add_loop_vc(ctx, cao, cal, ico, icl);
        if ctx.cur_dec_nid != NO_ID && ctx.cur_dec_bl > 0 {
            let ok_dc, dco, dcl = vsmt_expr(ctx, ctx.cur_dec_nid);
            if !ok_dc {
                if ctx.binds.len > saved_fb { ctx.binds.pop_n(ctx.binds.len - saved_fb); }
                return false, false;
            }
            let gt = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and (>= ");
            vsmt_append_slice(ctx.tmp_buf, dco, dcl);
            ctx.tmp_buf.append(" 0) (< ");
            vsmt_append_slice(ctx.tmp_buf, dco, dcl);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, ctx.cur_dec_bo, ctx.cur_dec_bl);
            ctx.tmp_buf.append("))");
            vsmt_add_loop_vc(ctx, cao, cal, gt, ctx.tmp_buf.len - gt);
        }
        if ctx.binds.len > saved_fb { ctx.binds.pop_n(ctx.binds.len - saved_fb); }
        return true, true;
    }
    if sk == NK_CALL {
        let is_cb, ok_cb, _, _ = vsmt_tr_container_builtin(ctx, nid, true);
        if is_cb { return ok_cb, false; }
        let ok_mc, _, _ = vsmt_tr_modular_call(ctx, nid, true);
        return ok_mc, false;
    }
    if sk == NK_IFEXPR {
        let ok_c, co0, cl0 = vsmt_expr(ctx, sn.a);
        if !ok_c { return false, false; }
        let co, cl = vsmt_opt_cond(ctx, co0, cl0);
        let sb_pre, sc_pre = vsmt_snap_binds(ctx);
        let old_po, old_pl = vsmt_push_path(ctx, co, cl, false);
        let ok_t, ex_t = vsmt_tr_loop_stmt(ctx, sn.b);
        ctx.path_o = old_po; ctx.path_l = old_pl;
        if !ok_t { vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false, false; }
        let sb_then, _ = vsmt_snap_binds(ctx);
        vsmt_restore_binds(ctx, sb_pre, sc_pre, false);
        var ok_e = true; var ex_e = false;
        if sn.c != NO_ID {
            let _, _ = vsmt_push_path(ctx, co, cl, true);
            ok_e, ex_e = vsmt_tr_loop_stmt(ctx, sn.c);
            ctx.path_o = old_po; ctx.path_l = old_pl;
            if !ok_e {
                vsmt_restore_binds(ctx, sb_pre, sc_pre, true);
                return false, false;
            }
        }
        if ex_t && ex_e {
            vsmt_restore_binds(ctx, sb_pre, sc_pre, true);
            return true, true;
        }
        if ex_t && !ex_e {
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
            let _, _ = vsmt_push_path(ctx, co, cl, true);
            return true, false;
        }
        if !ex_t && ex_e {
            var bi0: i64 = 0;
            while bi0 < sc_pre {
                ctx.binds[bi0].off = ctx.snap_stack[sb_then + bi0].off;
                ctx.binds[bi0].len = ctx.snap_stack[sb_then + bi0].len;
                bi0 += 1;
            }
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
            let _, _ = vsmt_push_path(ctx, co, cl, false);
            return true, false;
        }
        var bi: i64 = 0;
        while bi < sc_pre {
            let tb = ctx.snap_stack[sb_then + bi];
            let eb = ctx.binds[bi];
            if tb.off != eb.off || tb.len != eb.len {
                let mo, ml = vsmt_mk_ite_val(ctx, co, cl, tb.off, tb.len, eb.off, eb.len);
                ctx.binds[bi].off = mo;
                ctx.binds[bi].len = ml;
            }
            bi += 1;
        }
        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb_pre);
        return true, false;
    }
    vsmt_set_fail(ctx, "unsupported statement inside verified loop body");
    return false, false;
}

fn vsmt_drain_ovf_to_loop_vc(ctx: VsmtCtx&, ovf_mark: i64, had_ovf: bool, ao: i64, al: i64) {
    if ctx.ovf_buf.len > ovf_mark {
        let go = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and");
        ctx.tmp_buf.append(ctx.ovf_buf[ovf_mark..ctx.ovf_buf.len]);
        ctx.tmp_buf.push(')');
        let gl = ctx.tmp_buf.len - go;
        vsmt_add_loop_vc(ctx, ao, al, go, gl);
        ctx.ovf_buf.pop_n(ctx.ovf_buf.len - ovf_mark);
        ctx.has_ovf = had_ovf;
    }
}

fn vsmt_conjoin_scope_assumps(ctx: VsmtCtx&, base_o: i64, base_l: i64, sa_mark: i64) -> i64, i64 {
    if ctx.scope_assumps.len <= sa_mark { return base_o, base_l; }
    let off = ctx.tmp_buf.len;
    ctx.tmp_buf.append("(and");
    if base_l > 0 {
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, base_o, base_l);
    }
    var si = sa_mark;
    while si < ctx.scope_assumps.len {
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ctx.scope_assumps[si].off, ctx.scope_assumps[si].len);
        si += 1;
    }
    ctx.tmp_buf.push(')');
    return off, ctx.tmp_buf.len - off;
}

recursive fn vsmt_tr_while_loop(ctx: VsmtCtx&, sid: u32) -> bool {
    let sn = g_ast_nodes[sid as i64];
    let ioff, ilen = ast_while_invs(sid);
    if ilen == 0 {
        vsmt_set_fail(ctx, "while loop requires an explicit invariant clause in SMT VC");
        return false;
    }
    let pre_po = ctx.path_o; let pre_pl = ctx.path_l;

    // 1. Base Case
    let ok_ie, ieo, iel = vsmt_tr_invs(ctx, ioff, ilen);
    if !ok_ie { return false; }
    vsmt_add_loop_vc(ctx, pre_po, pre_pl, ieo, iel);

    let mod_base = ctx.mod_scratch.len;
    vsmt_collect_mods(ctx, sn.b, mod_base);
    let mod_cnt = ctx.mod_scratch.len - mod_base;

    // 2. Inductive Step
    let sb_pre, sc_pre = vsmt_snap_binds(ctx);
    var mi: i64 = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let ok_f, fo, fl = vsmt_mk_fresh_lv(ctx, vid);
        if !ok_f { ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false; }
        vsmt_bind_var(ctx, vid, fo, fl);
        mi += 1;
    }
    let ovf_mark = ctx.ovf_buf.len;
    let had_ovf = ctx.has_ovf;
    let sa_mark = ctx.scope_assumps.len;
    let ok_ia, iao, ial = vsmt_tr_invs(ctx, ioff, ilen);
    if !ok_ia { ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false; }
    let _, _ = vsmt_push_path(ctx, iao, ial, false);
    let ok_ca, cao, cal = vsmt_expr(ctx, sn.a);
    if !ok_ca {
        ctx.path_o = pre_po; ctx.path_l = pre_pl;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false;
    }
    let _, _ = vsmt_push_path(ctx, cao, cal, false);
    let step_po = ctx.path_o; let step_pl = ctx.path_l;

    var dec_bo: i64 = 0; var dec_bl: i64 = 0;
    if sn.c != NO_ID {
        let ok_d, dbo, dbl = vsmt_expr(ctx, sn.c);
        if !ok_d {
            ctx.path_o = pre_po; ctx.path_l = pre_pl;
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false;
        }
        dec_bo = dbo; dec_bl = dbl;
        let g0 = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(>= ");
        vsmt_append_slice(ctx.tmp_buf, dec_bo, dec_bl);
        ctx.tmp_buf.append(" 0)");
        vsmt_add_loop_vc(ctx, step_po, step_pl, g0, ctx.tmp_buf.len - g0);
    }

    let sv_ioff = ctx.cur_inv_off; let sv_ilen = ctx.cur_inv_len;
    let sv_dnid = ctx.cur_dec_nid; let sv_dbo = ctx.cur_dec_bo; let sv_dbl = ctx.cur_dec_bl;
    let sv_fvid = ctx.cur_for_vid; let sv_fiao = ctx.cur_for_iao; let sv_fial = ctx.cur_for_ial;
    let sv_sam = ctx.cur_sa_mark;  let sv_brk = ctx.cur_has_break; let sv_ld = ctx.cur_loop_d;
    ctx.cur_inv_off = ioff; ctx.cur_inv_len = ilen;
    ctx.cur_dec_nid = sn.c; ctx.cur_dec_bo = dec_bo; ctx.cur_dec_bl = dec_bl;
    ctx.cur_for_vid = NO_ID; ctx.cur_for_iao = 0; ctx.cur_for_ial = 0;
    ctx.cur_sa_mark = sa_mark; ctx.cur_has_break = false; ctx.cur_loop_d = ctx.defer_stack.len;

    ctx.loop_depth += 1;
    let ok_body, exited_body = vsmt_tr_loop_stmt(ctx, sn.b);
    ctx.loop_depth -= 1;
    let had_break = ctx.cur_has_break;
    ctx.cur_inv_off = sv_ioff; ctx.cur_inv_len = sv_ilen;
    ctx.cur_dec_nid = sv_dnid; ctx.cur_dec_bo = sv_dbo; ctx.cur_dec_bl = sv_dbl;
    ctx.cur_for_vid = sv_fvid; ctx.cur_for_iao = sv_fiao; ctx.cur_for_ial = sv_fial;
    ctx.cur_sa_mark = sv_sam;  ctx.cur_has_break = sv_brk; ctx.cur_loop_d = sv_ld;

    if !ok_body {
        ctx.path_o = pre_po; ctx.path_l = pre_pl;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false;
    }
    let sf_o, sf_l = vsmt_conjoin_scope_assumps(ctx, step_po, step_pl, sa_mark);
    vsmt_drain_ovf_to_loop_vc(ctx, ovf_mark, had_ovf, sf_o, sf_l);

    if !exited_body {
        let bf_o, bf_l = vsmt_conjoin_scope_assumps(ctx, ctx.path_o, ctx.path_l, sa_mark);
        let ok_ip, ipo, ipl = vsmt_tr_invs(ctx, ioff, ilen);
        if !ok_ip {
            ctx.path_o = pre_po; ctx.path_l = pre_pl;
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false;
        }
        vsmt_add_loop_vc(ctx, bf_o, bf_l, ipo, ipl);

        if sn.c != NO_ID {
            let ok_da, dao, dal = vsmt_expr(ctx, sn.c);
            if !ok_da {
                ctx.path_o = pre_po; ctx.path_l = pre_pl;
                if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
                ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false;
            }
            let gt = ctx.tmp_buf.len;
            ctx.tmp_buf.append("(and (>= ");
            vsmt_append_slice(ctx.tmp_buf, dao, dal);
            ctx.tmp_buf.append(" 0) (< ");
            vsmt_append_slice(ctx.tmp_buf, dao, dal);
            ctx.tmp_buf.push(' ');
            vsmt_append_slice(ctx.tmp_buf, dec_bo, dec_bl);
            ctx.tmp_buf.append("))");
            vsmt_add_loop_vc(ctx, bf_o, bf_l, gt, ctx.tmp_buf.len - gt);
        }
    }

    // 3. Exit State
    if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
    vsmt_restore_binds(ctx, sb_pre, sc_pre, true);
    ctx.path_o = pre_po; ctx.path_l = pre_pl;
    mi = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let ok_e, eo, el = vsmt_mk_fresh_lv(ctx, vid);
        if !ok_e { ctx.mod_scratch.pop_n(mod_cnt); return false; }
        vsmt_bind_var(ctx, vid, eo, el);
        mi += 1;
    }
    ctx.mod_scratch.pop_n(mod_cnt);

    let ok_ix, ixo, ixl = vsmt_tr_invs(ctx, ioff, ilen);
    if !ok_ix { return false; }
    var ef_o = ixo; var ef_l = ixl;
    if !had_break {
        let ok_cx, cxo, cxl = vsmt_expr(ctx, sn.a);
        if !ok_cx { return false; }
        ef_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and ");
        vsmt_append_slice(ctx.tmp_buf, ixo, ixl);
        ctx.tmp_buf.append(" (not ");
        vsmt_append_slice(ctx.tmp_buf, cxo, cxl);
        ctx.tmp_buf.append("))");
        ef_l = ctx.tmp_buf.len - ef_o;
    }
    if ctx.loop_depth == 0 {
        ctx.exit_buf.append("(assert ");
        ctx.exit_buf.append(ctx.tmp_buf[ef_o..(ef_o + ef_l)]);
        ctx.exit_buf.append(")\n");
        let _, _ = vsmt_push_path(ctx, ef_o, ef_l, false);
    } else {
        vsmt_add_scope_fact(ctx, ef_o, ef_l);
    }
    return true;
}

recursive fn vsmt_tr_for_loop(ctx: VsmtCtx&, sid: u32) -> bool {
    let sn = g_ast_nodes[sid as i64];
    let fd = g_ast_fors[sn.b as i64];
    if fd.invs_len == 0 {
        vsmt_set_fail(ctx, "for loop requires an explicit invariant clause in SMT VC");
        return false;
    }
    let loop_vid = if sid < g_tc_nsym.len { g_tc_nsym[sid as i64] } else { NO_ID };
    if loop_vid == NO_ID { vsmt_set_fail(ctx, "for loop requires a named loop variable in SMT VC"); return false; }

    let it_n = g_ast_nodes[fd.iter as i64];
    var lo_o: i64 = 0; var lo_l: i64 = 0;
    var hi_o: i64 = 0; var hi_l: i64 = 0;
    if it_n.kind == NK_RANGEEXPR {
        let ok1, o1, l1 = vsmt_expr(ctx, it_n.a);
        let ok2, o2, l2 = vsmt_expr(ctx, it_n.b);
        if !ok1 || !ok2 { return false; }
        lo_o = o1; lo_l = l1; hi_o = o2; hi_l = l2;
    } else {
        lo_o = ctx.tmp_buf.len; ctx.tmp_buf.push('0'); lo_l = 1;
        let ok2, o2, l2 = vsmt_expr(ctx, fd.iter);
        if !ok2 { return false; }
        hi_o = o2; hi_l = l2;
    }
    let pre_po = ctx.path_o; let pre_pl = ctx.path_l;
    let he_o = ctx.tmp_buf.len;
    ctx.tmp_buf.append("(ite (<= ");
    vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, hi_o, hi_l);
    ctx.tmp_buf.append(") ");
    vsmt_append_slice(ctx.tmp_buf, hi_o, hi_l);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
    ctx.tmp_buf.push(')');
    let he_l = ctx.tmp_buf.len - he_o;

    // 1. Base Case
    let saved_b0 = ctx.binds.len;
    vsmt_bind_var(ctx, loop_vid, lo_o, lo_l);
    let ok_ie, ieo, iel = vsmt_tr_invs(ctx, fd.invs_off, fd.invs_len);
    ctx.binds.pop_n(ctx.binds.len - saved_b0);
    if !ok_ie { return false; }
    vsmt_add_loop_vc(ctx, pre_po, pre_pl, ieo, iel);

    let mod_base = ctx.mod_scratch.len;
    vsmt_collect_mods(ctx, fd.body, mod_base);
    let mod_cnt = ctx.mod_scratch.len - mod_base;

    // 2. Inductive Step
    let sb_pre, sc_pre = vsmt_snap_binds(ctx);
    let ok_ia0, iao0, ial0 = vsmt_mk_fresh_lv(ctx, loop_vid);
    if !ok_ia0 { ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false; }
    vsmt_bind_var(ctx, loop_vid, iao0, ial0);
    var mi: i64 = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let ok_f, fo, fl = vsmt_mk_fresh_lv(ctx, vid);
        if !ok_f { ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false; }
        vsmt_bind_var(ctx, vid, fo, fl);
        mi += 1;
    }
    let ovf_mark = ctx.ovf_buf.len;
    let had_ovf = ctx.has_ovf;
    let sa_mark = ctx.scope_assumps.len;
    let ok_ia, iao, ial = vsmt_tr_invs(ctx, fd.invs_off, fd.invs_len);
    if !ok_ia { ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false; }
    let rc_o = ctx.tmp_buf.len;
    ctx.tmp_buf.append("(and (<= ");
    vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, iao0, ial0);
    ctx.tmp_buf.append(") (< ");
    vsmt_append_slice(ctx.tmp_buf, iao0, ial0);
    ctx.tmp_buf.push(' ');
    vsmt_append_slice(ctx.tmp_buf, he_o, he_l);
    ctx.tmp_buf.append("))");
    let rc_l = ctx.tmp_buf.len - rc_o;
    let _, _ = vsmt_push_path(ctx, rc_o, rc_l, false);
    let _, _ = vsmt_push_path(ctx, iao, ial, false);
    let step_po = ctx.path_o; let step_pl = ctx.path_l;

    let sv_ioff = ctx.cur_inv_off; let sv_ilen = ctx.cur_inv_len;
    let sv_dnid = ctx.cur_dec_nid; let sv_dbo = ctx.cur_dec_bo; let sv_dbl = ctx.cur_dec_bl;
    let sv_fvid = ctx.cur_for_vid; let sv_fiao = ctx.cur_for_iao; let sv_fial = ctx.cur_for_ial;
    let sv_sam = ctx.cur_sa_mark;  let sv_brk = ctx.cur_has_break; let sv_ld = ctx.cur_loop_d;
    ctx.cur_inv_off = fd.invs_off; ctx.cur_inv_len = fd.invs_len;
    ctx.cur_dec_nid = NO_ID;       ctx.cur_dec_bo = 0; ctx.cur_dec_bl = 0;
    ctx.cur_for_vid = loop_vid;    ctx.cur_for_iao = iao0; ctx.cur_for_ial = ial0;
    ctx.cur_sa_mark = sa_mark;     ctx.cur_has_break = false; ctx.cur_loop_d = ctx.defer_stack.len;

    ctx.loop_depth += 1;
    let ok_body, exited_body = vsmt_tr_loop_stmt(ctx, fd.body);
    ctx.loop_depth -= 1;
    let had_break = ctx.cur_has_break;
    ctx.cur_inv_off = sv_ioff; ctx.cur_inv_len = sv_ilen;
    ctx.cur_dec_nid = sv_dnid; ctx.cur_dec_bo = sv_dbo; ctx.cur_dec_bl = sv_dbl;
    ctx.cur_for_vid = sv_fvid; ctx.cur_for_iao = sv_fiao; ctx.cur_for_ial = sv_fial;
    ctx.cur_sa_mark = sv_sam;  ctx.cur_has_break = sv_brk; ctx.cur_loop_d = sv_ld;

    if !ok_body {
        ctx.path_o = pre_po; ctx.path_l = pre_pl;
        if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
        ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false;
    }
    let sf_o, sf_l = vsmt_conjoin_scope_assumps(ctx, step_po, step_pl, sa_mark);
    vsmt_drain_ovf_to_loop_vc(ctx, ovf_mark, had_ovf, sf_o, sf_l);

    if !exited_body {
        let bf_o, bf_l = vsmt_conjoin_scope_assumps(ctx, ctx.path_o, ctx.path_l, sa_mark);
        let inc_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(+ ");
        vsmt_append_slice(ctx.tmp_buf, iao0, ial0);
        ctx.tmp_buf.append(" 1)");
        vsmt_bind_var(ctx, loop_vid, inc_o, ctx.tmp_buf.len - inc_o);
        let ok_ip, ipo, ipl = vsmt_tr_invs(ctx, fd.invs_off, fd.invs_len);
        if !ok_ip {
            ctx.path_o = pre_po; ctx.path_l = pre_pl;
            if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
            ctx.mod_scratch.pop_n(mod_cnt); vsmt_restore_binds(ctx, sb_pre, sc_pre, true); return false;
        }
        vsmt_add_loop_vc(ctx, bf_o, bf_l, ipo, ipl);
    }

    // 3. Exit State
    if ctx.scope_assumps.len > sa_mark { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - sa_mark); }
    vsmt_restore_binds(ctx, sb_pre, sc_pre, true);
    ctx.path_o = pre_po; ctx.path_l = pre_pl;
    mi = 0;
    while mi < mod_cnt {
        let vid = ctx.mod_scratch[mod_base + mi];
        let ok_e, eo, el = vsmt_mk_fresh_lv(ctx, vid);
        if !ok_e { ctx.mod_scratch.pop_n(mod_cnt); return false; }
        vsmt_bind_var(ctx, vid, eo, el);
        mi += 1;
    }
    ctx.mod_scratch.pop_n(mod_cnt);

    let saved_b1 = ctx.binds.len;
    var ex_io = he_o; var ex_il = he_l;
    var ex_ro: i64 = 0; var ex_rl: i64 = 0;
    if had_break {
        let ok_xi, xio, xil = vsmt_mk_fresh_lv(ctx, loop_vid);
        if !ok_xi { return false; }
        ex_io = xio; ex_il = xil;
        ex_ro = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and (<= ");
        vsmt_append_slice(ctx.tmp_buf, lo_o, lo_l);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ex_io, ex_il);
        ctx.tmp_buf.append(") (<= ");
        vsmt_append_slice(ctx.tmp_buf, ex_io, ex_il);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, he_o, he_l);
        ctx.tmp_buf.append("))");
        ex_rl = ctx.tmp_buf.len - ex_ro;
    }
    vsmt_bind_var(ctx, loop_vid, ex_io, ex_il);
    let ok_ix, ixo, ixl = vsmt_tr_invs(ctx, fd.invs_off, fd.invs_len);
    ctx.binds.pop_n(ctx.binds.len - saved_b1);
    if !ok_ix { return false; }
    var ef_o = ixo; var ef_l = ixl;
    if ex_rl > 0 {
        ef_o = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(and ");
        vsmt_append_slice(ctx.tmp_buf, ex_ro, ex_rl);
        ctx.tmp_buf.push(' ');
        vsmt_append_slice(ctx.tmp_buf, ixo, ixl);
        ctx.tmp_buf.push(')');
        ef_l = ctx.tmp_buf.len - ef_o;
    }
    if ctx.loop_depth == 0 {
        ctx.exit_buf.append("(assert ");
        ctx.exit_buf.append(ctx.tmp_buf[ef_o..(ef_o + ef_l)]);
        ctx.exit_buf.append(")\n");
        let _, _ = vsmt_push_path(ctx, ef_o, ef_l, false);
    } else {
        vsmt_add_scope_fact(ctx, ef_o, ef_l);
    }
    return true;
}

recursive fn vsmt_run_defers(ctx: VsmtCtx&, to_len: i64, on_error: bool = false) -> bool {
    var di = ctx.defer_stack.len - 1;
    while di >= to_len {
        let dnode = g_ast_nodes[ctx.defer_stack[di] as i64];
        let erronly = dnode.kind == NK_DEFER && (dnode.flags & NF_FLAG0) != 0;
        if !erronly || on_error {
            let dn = if dnode.kind == NK_DEFER { dnode.a } else { ctx.defer_stack[di] };
            let old_cb = ctx.cont_base;
            let old_db = ctx.defer_base;
            ctx.cont_base = ctx.cont_blk.len;
            ctx.defer_base = ctx.defer_stack.len;
            let ok_d, _, _, _ = vsmt_block_value_ex(ctx, dn, 0, ctx.defer_stack.len);
            ctx.cont_base = old_cb;
            ctx.defer_base = old_db;
            if !ok_d || !ctx.ok { return false; }
        }
        di -= 1;
    }
    return true;
}

recursive fn vsmt_tr_cont(ctx: VsmtCtx&, cur_blk: u32, cur_idx: u32, cur_saved_d: i64) -> bool, bool, i64, i64 {
    let ok_1, has_1, o1, l1 = vsmt_block_value_ex(ctx, cur_blk, cur_idx, cur_saved_d);
    if !ok_1 || has_1 { return ok_1, has_1, o1, l1; }
    if ctx.cont_blk.len <= ctx.cont_base { return true, false, 0, 0; }
    let stash_mark = ctx.defer_stash.len;
    var di = cur_saved_d;
    while di < ctx.defer_stack.len {
        ctx.defer_stash.push(ctx.defer_stack[di]);
        di += 1;
    }
    if ctx.defer_stack.len > cur_saved_d { ctx.defer_stack.pop_n(ctx.defer_stack.len - cur_saved_d); }
    let top = ctx.cont_blk.len - 1;
    let nb = ctx.cont_blk[top];
    let ni = ctx.cont_idx[top];
    let nd = ctx.cont_saved_d[top];
    ctx.cont_blk.pop();
    ctx.cont_idx.pop();
    ctx.cont_saved_d.pop();
    let ok_2, has_2, o2, l2 = vsmt_tr_cont(ctx, nb, ni, nd);
    ctx.cont_blk.push(nb);
    ctx.cont_idx.push(ni);
    ctx.cont_saved_d.push(nd);
    var si = stash_mark;
    while si < ctx.defer_stash.len {
        ctx.defer_stack.push(ctx.defer_stash[si]);
        si += 1;
    }
    if ctx.defer_stash.len > stash_mark { ctx.defer_stash.pop_n(ctx.defer_stash.len - stash_mark); }
    return ok_2, has_2, o2, l2;
}

recursive fn vsmt_block_value(ctx: VsmtCtx&, blk_nid: u32, start_idx: u32) -> bool, bool, i64, i64 {
    return vsmt_block_value_ex(ctx, blk_nid, start_idx, ctx.defer_stack.len);
}

recursive fn vsmt_block_value_ex(ctx: VsmtCtx&, blk_nid: u32, start_idx: u32, saved_d: i64) -> bool, bool, i64, i64 {
    if !ctx.ok || blk_nid == NO_ID || blk_nid >= g_ast_nodes.len { return false, false, 0, 0; }
    let bn = g_ast_nodes[blk_nid as i64];
    if bn.kind != NK_BLOCK { return vsmt_stmt_or_expr(ctx, blk_nid); }
    let saved_binds = ctx.binds.len;
    let init_d = ctx.defer_stack.len;
    var tail_is_stmt = false;
    if bn.c != NO_ID && bn.c < g_ast_nodes.len {
        let tk = g_ast_nodes[bn.c as i64].kind;
        if tk == NK_IFEXPR {
            let tty = vsmt_node_ty(bn.c);
            if g_ast_nodes[bn.c as i64].c == NO_ID || tty == NO_ID || tty >= g_ast_types.len ||
               g_ast_types[tty as i64].kind == TY_VOID {
                tail_is_stmt = true;
            }
        }
    }
    let stmt_lim = if tail_is_stmt { bn.b + 1 } else { bn.b };
    var i = start_idx;
    while i < stmt_lim {
        let sid = if i < bn.b { g_ast_node_ids[(bn.a + i) as i64] } else { bn.c };
        let sn = g_ast_nodes[sid as i64];
        let sk = sn.kind;
        if vsmt_is_contract_call(sid) {
            i += 1;
            continue;
        }
        if sk == NK_DEFER {
            ctx.defer_stack.push(sid);
            i += 1;
            continue;
        }
        if sk == NK_REVEAL {
            let rfid = if sid < g_tc_naux.len { g_tc_naux[sid as i64] } else { NO_ID };
            if rfid != NO_ID && rfid < g_ast_fns.len {
                vsmt_reveal_fn(ctx, rfid);
            }
            i += 1;
            continue;
        }
        if sk == NK_BROADCAST_USE {
            let bfid = if sid < g_tc_naux.len { g_tc_naux[sid as i64] } else { NO_ID };
            if bfid != NO_ID && bfid < g_ast_fns.len {
                ctx.broadcast_fns.push(bfid);
                vsmt_fire_broadcast_lemma(ctx, bfid);
            }
            i += 1;
            continue;
        }
        if sk == NK_PROVE_BY {
            if (sn.flags & NF_FLAG0) != 0 {
                let ok_cm, val_cm = vn_eval_compute_bool(sn.a, ctx.revealed_fns[..]);
                if !ok_cm {
                    vsmt_set_fail(ctx, "prove(...) by(compute) requires a closed computable expression within step budget");
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                if !val_cm {
                    let fo = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("false");
                    vsmt_add_loop_vc(ctx, ctx.path_o, ctx.path_l, fo, 5);
                } else {
                    let pb_sp = ctx.in_spec;
                    ctx.in_spec = true;
                    let ok_og, ogo, ogl = vsmt_expr(ctx, sn.a);
                    ctx.in_spec = pb_sp;
                    if ok_og && ctx.ok {
                        vsmt_add_scope_fact(ctx, ogo, ogl);
                    } else {
                        ctx.ok = true;
                        ctx.fail_why.clear();
                    }
                }
                i += 1;
                continue;
            }
            if (sn.flags & NF_FLAG1) != 0 {
                let bv_r = vsmt_prove_bit_vector_z3(sn.a, g_vsmt_cur_solver[..], g_vsmt_cur_tmo);
                if bv_r == 3 {
                    vsmt_set_fail(ctx, "prove(...) by(bit_vector) could not decide expression (unknown)");
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                if bv_r == 2 {
                    let fo = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("false");
                    vsmt_add_loop_vc(ctx, ctx.path_o, ctx.path_l, fo, 5);
                } else {
                    let pb_sp = ctx.in_spec;
                    ctx.in_spec = true;
                    let ok_og, ogo, ogl = vsmt_expr(ctx, sn.a);
                    ctx.in_spec = pb_sp;
                    if ok_og && ctx.ok {
                        vsmt_add_scope_fact(ctx, ogo, ogl);
                    } else {
                        ctx.ok = true;
                        ctx.fail_why.clear();
                    }
                }
                i += 1;
                continue;
            }
            let pb_b, pb_c = vsmt_snap_binds(ctx);
            let pb_sa = ctx.scope_assumps.len;
            let pb_rev = ctx.revealed_fns.len;
            let pb_bc = ctx.broadcast_fns.len;
            let pb_uf = ctx.uf_app_fids.len;
            let pb_po = ctx.path_o;
            let pb_pl = ctx.path_l;
            let pb_sp = ctx.in_spec;
            ctx.in_spec = true;
            let ok_pb, _, _, _ = vsmt_block_value(ctx, sn.b, 0);
            if !ok_pb || !ctx.ok {
                ctx.in_spec = pb_sp;
                ctx.path_o = pb_po; ctx.path_l = pb_pl;
                vsmt_restore_binds(ctx, pb_b, pb_c, true);
                if ctx.scope_assumps.len > pb_sa { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - pb_sa); }
                if ctx.revealed_fns.len > pb_rev { ctx.revealed_fns.pop_n(ctx.revealed_fns.len - pb_rev); }
                if ctx.broadcast_fns.len > pb_bc { ctx.broadcast_fns.pop_n(ctx.broadcast_fns.len - pb_bc); }
                if ctx.uf_app_fids.len > pb_uf {
                    let drop = ctx.uf_app_fids.len - pb_uf;
                    ctx.uf_app_fids.pop_n(drop); ctx.uf_app_args.pop_n(drop); ctx.uf_arg_cnt.pop_n(drop);
                    ctx.uf_arg_o0.pop_n(drop); ctx.uf_arg_l0.pop_n(drop);
                    ctx.uf_arg_o1.pop_n(drop); ctx.uf_arg_l1.pop_n(drop);
                    ctx.uf_arg_o2.pop_n(drop); ctx.uf_arg_l2.pop_n(drop);
                }
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let ok_g, go, gl = vsmt_expr(ctx, sn.a);
            if ok_g && ctx.ok {
                vsmt_add_loop_vc(ctx, ctx.path_o, ctx.path_l, go, gl);
            }
            ctx.path_o = pb_po; ctx.path_l = pb_pl;
            vsmt_restore_binds(ctx, pb_b, pb_c, true);
            if ctx.scope_assumps.len > pb_sa { ctx.scope_assumps.pop_n(ctx.scope_assumps.len - pb_sa); }
            if ctx.revealed_fns.len > pb_rev { ctx.revealed_fns.pop_n(ctx.revealed_fns.len - pb_rev); }
            if ctx.broadcast_fns.len > pb_bc { ctx.broadcast_fns.pop_n(ctx.broadcast_fns.len - pb_bc); }
            if ctx.uf_app_fids.len > pb_uf {
                let drop = ctx.uf_app_fids.len - pb_uf;
                ctx.uf_app_fids.pop_n(drop); ctx.uf_app_args.pop_n(drop); ctx.uf_arg_cnt.pop_n(drop);
                ctx.uf_arg_o0.pop_n(drop); ctx.uf_arg_l0.pop_n(drop);
                ctx.uf_arg_o1.pop_n(drop); ctx.uf_arg_l1.pop_n(drop);
                ctx.uf_arg_o2.pop_n(drop); ctx.uf_arg_l2.pop_n(drop);
            }
            let ok_og, ogo, ogl = vsmt_expr(ctx, sn.a);
            ctx.in_spec = pb_sp;
            if !ok_og || !ctx.ok {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            vsmt_add_scope_fact(ctx, ogo, ogl);
            i += 1;
            continue;
        }
        let is_ap, ok_ap = vsmt_tr_assert_or_prove_stmt(ctx, sid);
        if is_ap {
            if !ok_ap {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            i += 1;
            continue;
        }
        if sk == NK_VARDECL {
            let vd = g_ast_vardecls[sn.b as i64];
            let dc = bce_vardecl_def_count(sid);
            if dc >= 2 && dc <= 8 && vd.inits_len == 1 {
                let is_g = (sn.flags & NF_FLAG6) != 0;
                let saved_sp = ctx.in_spec;
                if is_g { ctx.in_spec = true; }
                let ok_i, io, _ = vsmt_expr(ctx, g_ast_node_ids[vd.inits_off as i64]);
                ctx.in_spec = saved_sp;
                if !ok_i || io >= 0 {
                    vsmt_set_fail(ctx, "multi-variable declaration expects tuple call result");
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                let tsv = ctx.svals[((-io) - 1) as i64];
                if (tsv.st_id & VN_TUPLE_TAG_BASE) == 0 || tsv.f_len != dc {
                    vsmt_set_fail(ctx, "multi-variable declaration arity mismatch");
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                var di: u32 = 0;
                while di < dc {
                    let dvid = bce_vardecl_def_at(sid, di);
                    let dvty = if dvid != NO_ID && dvid < g_tc_vars.len { g_tc_vars[dvid as i64].type_id } else { NO_ID };
                    let pos = (tsv.f_off + di) as i64;
                    let co, cl = vsmt_coerce_opt(ctx, ctx.sval_foff[pos], ctx.sval_flen[pos], dvty);
                    vsmt_bind_var(ctx, dvid, co, cl);
                    di += 1;
                }
                i += 1;
                continue;
            }
            if dc >= 2 && dc <= 8 && vd.inits_len == dc {
                let is_g = (sn.flags & NF_FLAG6) != 0;
                let saved_sp = ctx.in_spec;
                if is_g { ctx.in_spec = true; }
                var di: u32 = 0;
                while di < dc {
                    let dvid = bce_vardecl_def_at(sid, di);
                    let ok_i, io0, il0 = vsmt_expr(ctx, g_ast_node_ids[(vd.inits_off + di) as i64]);
                    if !ok_i {
                        ctx.in_spec = saved_sp;
                        ctx.binds.pop_n(ctx.binds.len - saved_binds);
                        return false, false, 0, 0;
                    }
                    let dvty = if dvid != NO_ID && dvid < g_tc_vars.len { g_tc_vars[dvid as i64].type_id } else { NO_ID };
                    let co, cl = vsmt_coerce_opt(ctx, io0, il0, dvty);
                    vsmt_bind_var(ctx, dvid, co, cl);
                    di += 1;
                }
                ctx.in_spec = saved_sp;
                i += 1;
                continue;
            }
            if dc != 1 || vd.inits_len != 1 {
                vsmt_set_fail(ctx, "unsupported multi-variable declaration in SMT VC");
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let vid = bce_vardecl_def_at(sid, 0);
            let init_nid = g_ast_node_ids[vd.inits_off as i64];
            let vty = if vid != NO_ID && vid < g_tc_vars.len { g_tc_vars[vid as i64].type_id } else { NO_ID };
            let ok_la, la_et, la_sz = vn_is_array_like(vty);
            if ok_la && la_sz > 0 && la_sz <= 16 && init_nid != NO_ID &&
               g_ast_nodes[init_nid as i64].kind == NK_ARRAYLIT &&
               (g_ast_nodes[init_nid as i64].flags & NF_FLAG1) == 0 {
                let aln = g_ast_nodes[init_nid as i64];
                let etk = g_ast_types[la_et as i64].kind;
                let base_sp = if ctx.root_sp_id != NO_ID && ctx.root_sp_id < g_tc_specs.len {
                    g_tc_specs[ctx.root_sp_id as i64].params_len as i64
                } else { 0 };
                let lspi = base_sp + ctx.local_arr_spis.len;
                ctx.decls_buf.append("(declare-const p_");
                sh_append_i64(ctx.decls_buf, lspi);
                ctx.decls_buf.append(if etk == TY_BOOL { "_arr (Array Int Bool))\n" } else { "_arr (Array Int Int))\n" });
                ctx.decls_buf.append("(declare-const p_");
                sh_append_i64(ctx.decls_buf, lspi);
                ctx.decls_buf.append("_len Int)\n(assert (= p_");
                sh_append_i64(ctx.decls_buf, lspi);
                ctx.decls_buf.append("_len ");
                sh_append_i64(ctx.decls_buf, la_sz);
                ctx.decls_buf.append("))\n");
                var cur_o = ctx.tmp_buf.len;
                ctx.tmp_buf.append("p_");
                sh_append_i64(ctx.tmp_buf, lspi);
                ctx.tmp_buf.append("_arr");
                var cur_l = ctx.tmp_buf.len - cur_o;
                if (aln.flags & NF_FLAG0) != 0 {
                    let ok_e, eo, el = vsmt_expr(ctx, aln.a);
                    if !ok_e { ctx.binds.pop_n(ctx.binds.len - saved_binds); return false, false, 0, 0; }
                    vsmt_add_range_ovf(ctx, la_et, eo, el);
                    var ei: i64 = 0;
                    while ei < la_sz {
                        let noff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(store ");
                        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
                        ctx.tmp_buf.push(' ');
                        sh_append_i64(ctx.tmp_buf, ei);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, eo, el);
                        ctx.tmp_buf.push(')');
                        cur_o = noff; cur_l = ctx.tmp_buf.len - noff;
                        ei += 1;
                    }
                } else if aln.b == la_sz {
                    var ei: i64 = 0;
                    while ei < la_sz {
                        let ok_e, eo, el = vsmt_expr(ctx, g_ast_node_ids[(aln.a + (ei as u32)) as i64]);
                        if !ok_e { ctx.binds.pop_n(ctx.binds.len - saved_binds); return false, false, 0, 0; }
                        vsmt_add_range_ovf(ctx, la_et, eo, el);
                        let noff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(store ");
                        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
                        ctx.tmp_buf.push(' ');
                        sh_append_i64(ctx.tmp_buf, ei);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, eo, el);
                        ctx.tmp_buf.push(')');
                        cur_o = noff; cur_l = ctx.tmp_buf.len - noff;
                        ei += 1;
                    }
                } else {
                    vsmt_set_fail(ctx, "local fixed array literal length mismatch in SMT VC");
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                vsmt_set_slice_arr(ctx, lspi, cur_o, cur_l);
                ctx.local_arr_vids.push(vid);
                ctx.local_arr_spis.push(lspi);
                ctx.local_arr_etys.push(la_et);
                ctx.local_arr_caps.push(la_sz);
                i += 1;
                continue;
            }
            if ok_la && la_sz <= -2 && init_nid != NO_ID &&
               g_ast_nodes[init_nid as i64].kind == NK_ARRAYLIT &&
               (g_ast_nodes[init_nid as i64].flags & NF_FLAG1) == 0 {
                let aln = g_ast_nodes[init_nid as i64];
                let cap_la = vn_arr_cap(vty);
                let etk = g_ast_types[la_et as i64].kind;
                let base_sp = if ctx.root_sp_id != NO_ID && ctx.root_sp_id < g_tc_specs.len {
                    g_tc_specs[ctx.root_sp_id as i64].params_len as i64
                } else { 0 };
                let lspi = base_sp + ctx.local_arr_spis.len;
                ctx.decls_buf.append("(declare-const p_");
                sh_append_i64(ctx.decls_buf, lspi);
                ctx.decls_buf.append(if etk == TY_BOOL { "_arr (Array Int Bool))\n" } else { "_arr (Array Int Int))\n" });
                var cur_o = ctx.tmp_buf.len;
                ctx.tmp_buf.append("p_");
                sh_append_i64(ctx.tmp_buf, lspi);
                ctx.tmp_buf.append("_arr");
                var cur_l = ctx.tmp_buf.len - cur_o;
                var init_cnt: i64 = 0;
                if (aln.flags & NF_FLAG0) != 0 {
                    let ok_c, is_cb, cv = vn_eval_const_ast(aln.b, 0);
                    let ok_c64, cnt64 = i128_to_i64_exact(cv);
                    if !ok_c || is_cb || !ok_c64 || cnt64 < 0 || cnt64 > 16 || (cap_la > 0 && cnt64 > cap_la) {
                        vsmt_set_fail(ctx, "unsupported dynamic array repeat initializer in SMT VC");
                        ctx.binds.pop_n(ctx.binds.len - saved_binds);
                        return false, false, 0, 0;
                    }
                    let ok_e, eo, el = vsmt_expr(ctx, aln.a);
                    if !ok_e { ctx.binds.pop_n(ctx.binds.len - saved_binds); return false, false, 0, 0; }
                    vsmt_add_range_ovf(ctx, la_et, eo, el);
                    init_cnt = cnt64;
                    var ei: i64 = 0;
                    while ei < init_cnt {
                        let noff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(store ");
                        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
                        ctx.tmp_buf.push(' ');
                        sh_append_i64(ctx.tmp_buf, ei);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, eo, el);
                        ctx.tmp_buf.push(')');
                        cur_o = noff; cur_l = ctx.tmp_buf.len - noff;
                        ei += 1;
                    }
                } else {
                    if aln.b > 16 || (cap_la > 0 && aln.b > cap_la) {
                        vsmt_set_fail(ctx, "local dynamic array literal exceeds supported inline limit in SMT VC");
                        ctx.binds.pop_n(ctx.binds.len - saved_binds);
                        return false, false, 0, 0;
                    }
                    init_cnt = aln.b;
                    var ei: i64 = 0;
                    while ei < init_cnt {
                        let ok_e, eo, el = vsmt_expr(ctx, g_ast_node_ids[(aln.a + (ei as u32)) as i64]);
                        if !ok_e { ctx.binds.pop_n(ctx.binds.len - saved_binds); return false, false, 0, 0; }
                        vsmt_add_range_ovf(ctx, la_et, eo, el);
                        let noff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("(store ");
                        vsmt_append_slice(ctx.tmp_buf, cur_o, cur_l);
                        ctx.tmp_buf.push(' ');
                        sh_append_i64(ctx.tmp_buf, ei);
                        ctx.tmp_buf.push(' ');
                        vsmt_append_slice(ctx.tmp_buf, eo, el);
                        ctx.tmp_buf.push(')');
                        cur_o = noff; cur_l = ctx.tmp_buf.len - noff;
                        ei += 1;
                    }
                }
                ctx.decls_buf.append("(declare-const p_");
                sh_append_i64(ctx.decls_buf, lspi);
                ctx.decls_buf.append("_len Int)\n(assert (= p_");
                sh_append_i64(ctx.decls_buf, lspi);
                ctx.decls_buf.append("_len ");
                sh_append_i64(ctx.decls_buf, init_cnt);
                ctx.decls_buf.append("))\n");
                let l0o = ctx.tmp_buf.len;
                sh_append_i64(ctx.tmp_buf, init_cnt);
                let l0l = ctx.tmp_buf.len - l0o;
                vsmt_set_slice_arr(ctx, lspi, cur_o, cur_l);
                vsmt_set_slice_len(ctx, lspi, l0o, l0l);
                ctx.local_arr_vids.push(vid);
                ctx.local_arr_spis.push(lspi);
                ctx.local_arr_etys.push(la_et);
                ctx.local_arr_caps.push(cap_la);
                i += 1;
                continue;
            }
            if ok_la && la_sz == -1 && init_nid != NO_ID {
                let sub_spi = vsmt_resolve_or_mk_subslice(ctx, init_nid);
                if sub_spi >= 0 {
                    ctx.local_arr_vids.push(vid);
                    ctx.local_arr_spis.push(sub_spi);
                    ctx.local_arr_etys.push(la_et);
                    ctx.local_arr_caps.push(0);
                    i += 1;
                    continue;
                }
            }
            let is_g = (sn.flags & NF_FLAG6) != 0;
            let saved_sp = ctx.in_spec;
            if is_g { ctx.in_spec = true; }
            // Modular `?` propagation lowering (`let v = callee()?;`)
            if !is_g && init_nid != NO_ID && init_nid < g_ast_nodes.len && g_ast_nodes[init_nid as i64].kind == NK_MATCHEXPR &&
               g_ast_nodes[init_nid as i64].c == 2 {
                let mn = g_ast_nodes[init_nid as i64];
                let scr_ty = vsmt_node_ty(mn.a);
                let ok_adt, adt_en = vn_is_scalar_adt_enum(scr_ty);
                let a1 = g_ast_arms[(mn.b + 1) as i64];
                let a1_k = if a1.body != NO_ID && a1.body < g_ast_nodes.len { g_ast_nodes[a1.body as i64].kind } else { 0 };
                let a1_ret = a1_k == NK_RETURN || a1_k == NK_BLOCK || a1_k == NK_MATCHEXPR;
                if ok_adt && g_ast_enums[adt_en as i64].is_fails_res && a1_ret {
                    let ok_sc, so, _ = vsmt_expr(ctx, mn.a);
                    ctx.in_spec = saved_sp;
                    if !ok_sc || so >= 0 {
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_binds);
                        return false, false, 0, 0;
                    }
                    let asv = ctx.svals[((-so) - 1) as i64];
                    let tag_o = ctx.sval_foff[asv.f_off as i64];
                    let tag_l = ctx.sval_flen[asv.f_off as i64];
                    let ie_o = ctx.tmp_buf.len;
                    ctx.tmp_buf.append("(= ");
                    vsmt_append_slice(ctx.tmp_buf, tag_o, tag_l);
                    ctx.tmp_buf.append(" 1)");
                    let ie_l = ctx.tmp_buf.len - ie_o;
                    let sb, sc = vsmt_snap_binds(ctx);
                    let old_po, old_pl = vsmt_push_path(ctx, ie_o, ie_l, false);
                    let ab_mark1 = ctx.arm_binds.len;
                    let a1_idx = (mn.b + 1) as i64;
                    let bvid1 = if a1_idx < g_tc_arm_binder.len { g_tc_arm_binder[a1_idx] } else { NO_ID };
                    let voff1, vcnt1 = vn_adt_variant_slot_off(adt_en, 1);
                    let vv1_o, vv1_l = vsmt_mk_struct_val(ctx, VN_VAR_TAG_BASE | (adt_en << 12) | 1, asv.f_off + voff1, vcnt1);
                    if bvid1 != NO_ID { vsmt_bind_var(ctx, bvid1, vv1_o, vv1_l); }
                    if a1.binder.len > 0 { ctx.arm_binds.push(VsmtQBind { vid: bvid1, name: a1.binder, qid: vv1_o }); }
                    let ok_er, has_er, er_o, er_l = vsmt_stmt_or_expr(ctx, a1.body);
                    if ctx.arm_binds.len > ab_mark1 { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark1); }
                    vsmt_restore_binds(ctx, sb, sc, false);
                    ctx.path_o = old_po; ctx.path_l = old_pl;
                    if !ok_er || !has_er {
                        ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_binds);
                        return false, false, 0, 0;
                    }
                    let _, _ = vsmt_push_path(ctx, ie_o, ie_l, true);
                    let ab_mark0 = ctx.arm_binds.len;
                    let a0_idx = mn.b as i64;
                    let a0 = g_ast_arms[a0_idx];
                    let bvid0 = if a0_idx < g_tc_arm_binder.len { g_tc_arm_binder[a0_idx] } else { NO_ID };
                    let voff0, vcnt0 = vn_adt_variant_slot_off(adt_en, 0);
                    let vv0_o, vv0_l = vsmt_mk_struct_val(ctx, VN_VAR_TAG_BASE | (adt_en << 12), asv.f_off + voff0, vcnt0);
                    if bvid0 != NO_ID { vsmt_bind_var(ctx, bvid0, vv0_o, vv0_l); }
                    if a0.binder.len > 0 { ctx.arm_binds.push(VsmtQBind { vid: bvid0, name: a0.binder, qid: vv0_o }); }
                    let ok_v0, v0_o, v0_l = vsmt_expr(ctx, a0.body);
                    if ctx.arm_binds.len > ab_mark0 { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark0); }
                    if !ok_v0 {
                        ctx.path_o = old_po; ctx.path_l = old_pl;
                        vsmt_restore_binds(ctx, sb, sc, true);
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_binds);
                        return false, false, 0, 0;
                    }
                    let cv0_o, cv0_l = vsmt_coerce_opt(ctx, v0_o, v0_l, vty);
                    vsmt_bind_var(ctx, vid, cv0_o, cv0_l);
                    let ok_c, has_c, ok_o, ok_l = vsmt_tr_cont(ctx, blk_nid, i + 1, saved_d);
                    ctx.path_o = old_po; ctx.path_l = old_pl;
                    ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    if !ok_c || !has_c { return false, false, 0, 0; }
                    let mo, ml = vsmt_mk_ite_val(ctx, ie_o, ie_l, er_o, er_l, ok_o, ok_l);
                    return true, true, mo, ml;
                }
            }
            let ok_i, io0, il0 = vsmt_expr(ctx, init_nid);
            ctx.in_spec = saved_sp;
            if !ok_i {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let io, il = vsmt_coerce_opt(ctx, io0, il0, vty);
            vsmt_bind_var(ctx, vid, io, il);
            i += 1;
            continue;
        }
        if sk == NK_MATCHEXPR && sn.c == 2 {
            // Void modular `?` propagation statement (`callee()?;`)
            let scr_ty = vsmt_node_ty(sn.a);
            let ok_adt, adt_en = vn_is_scalar_adt_enum(scr_ty);
            let a1 = g_ast_arms[(sn.b + 1) as i64];
            let a1_k = if a1.body != NO_ID && a1.body < g_ast_nodes.len { g_ast_nodes[a1.body as i64].kind } else { 0 };
            let a1_ret = a1_k == NK_RETURN || a1_k == NK_BLOCK || a1_k == NK_MATCHEXPR;
            if ok_adt && g_ast_enums[adt_en as i64].is_fails_res && a1_ret {
                let ok_sc, so, _ = vsmt_expr(ctx, sn.a);
                if !ok_sc || so >= 0 {
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                let asv = ctx.svals[((-so) - 1) as i64];
                let tag_o = ctx.sval_foff[asv.f_off as i64];
                let tag_l = ctx.sval_flen[asv.f_off as i64];
                let ie_o = ctx.tmp_buf.len;
                ctx.tmp_buf.append("(= ");
                vsmt_append_slice(ctx.tmp_buf, tag_o, tag_l);
                ctx.tmp_buf.append(" 1)");
                let ie_l = ctx.tmp_buf.len - ie_o;
                let sb, sc = vsmt_snap_binds(ctx);
                let old_po, old_pl = vsmt_push_path(ctx, ie_o, ie_l, false);
                let ab_mark1 = ctx.arm_binds.len;
                let a1_idx = (sn.b + 1) as i64;
                let bvid1 = if a1_idx < g_tc_arm_binder.len { g_tc_arm_binder[a1_idx] } else { NO_ID };
                let voff1, vcnt1 = vn_adt_variant_slot_off(adt_en, 1);
                let vv1_o, vv1_l = vsmt_mk_struct_val(ctx, VN_VAR_TAG_BASE | (adt_en << 12) | 1, asv.f_off + voff1, vcnt1);
                if bvid1 != NO_ID { vsmt_bind_var(ctx, bvid1, vv1_o, vv1_l); }
                if a1.binder.len > 0 { ctx.arm_binds.push(VsmtQBind { vid: bvid1, name: a1.binder, qid: vv1_o }); }
                let ok_er, has_er, er_o, er_l = vsmt_stmt_or_expr(ctx, a1.body);
                if ctx.arm_binds.len > ab_mark1 { ctx.arm_binds.pop_n(ctx.arm_binds.len - ab_mark1); }
                vsmt_restore_binds(ctx, sb, sc, false);
                ctx.path_o = old_po; ctx.path_l = old_pl;
                if !ok_er || !has_er {
                    ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                let _, _ = vsmt_push_path(ctx, ie_o, ie_l, true);
                let ok_c, has_c, ok_o, ok_l = vsmt_tr_cont(ctx, blk_nid, i + 1, saved_d);
                ctx.path_o = old_po; ctx.path_l = old_pl;
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sb);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                if !ok_c || !has_c { return false, false, 0, 0; }
                let mo, ml = vsmt_mk_ite_val(ctx, ie_o, ie_l, er_o, er_l, ok_o, ok_l);
                return true, true, mo, ml;
            }
        }
        if sk == NK_ASSIGN {
            if !vsmt_tr_assign_stmt(ctx, sn) {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            i += 1;
            continue;
        }
        if sk == NK_INCDEC {
            if !vsmt_tr_incdec_stmt(ctx, sn) {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            i += 1;
            continue;
        }
        if sk == NK_WHILE {
            if !vsmt_tr_while_loop(ctx, sid) {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            i += 1;
            continue;
        }
        if sk == NK_FORLOOP {
            if !vsmt_tr_for_loop(ctx, sid) {
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            i += 1;
            continue;
        }
        if sk == NK_CALL {
            let is_cb, ok_cb, _, _ = vsmt_tr_container_builtin(ctx, sid, true);
            if is_cb {
                if !ok_cb { ctx.binds.pop_n(ctx.binds.len - saved_binds); return false, false, 0, 0; }
                i += 1;
                continue;
            }
            let ok_mc, _, _ = vsmt_tr_modular_call(ctx, sid, true);
            if ok_mc { i += 1; continue; }
            ctx.binds.pop_n(ctx.binds.len - saved_binds);
            return false, false, 0, 0;
        }
        if sk == NK_RETURN {
            var ro: i64 = 0; var rl: i64 = 0;
            if sn.b == 0 {
                ro = 0; rl = 0;
            } else if sn.b == 1 {
                let ok_r, ro0, rl0 = vsmt_expr(ctx, g_ast_node_ids[sn.a as i64]);
                if !ok_r {
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                ro, rl = vsmt_coerce_opt(ctx, ro0, rl0, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, 0));
            } else if sn.b >= 2 && sn.b <= 8 {
                var roffs: i64[8] = [0; 8];
                var rlens: i64[8] = [0; 8];
                var ri:    u32    = 0;
                while ri < sn.b {
                    let ok_r, ro0, rl0 = vsmt_expr(ctx, g_ast_node_ids[(sn.a + ri) as i64]);
                    if !ok_r {
                        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                        ctx.binds.pop_n(ctx.binds.len - saved_binds);
                        return false, false, 0, 0;
                    }
                    let ro1, rl1 = vsmt_coerce_opt(ctx, ro0, rl0, vn_ret_slot_ty(ctx.fn_id, ctx.sp_id, ri));
                    roffs[ri as i64] = ro1; rlens[ri as i64] = rl1;
                    ri += 1;
                }
                let f_off = ctx.sval_foff.len as u32;
                ri = 0;
                while ri < sn.b { ctx.sval_foff.push(roffs[ri as i64]); ctx.sval_flen.push(rlens[ri as i64]); ri += 1; }
                ro, rl = vsmt_mk_struct_val(ctx, VN_TUPLE_TAG_BASE | sn.b, f_off, sn.b);
            } else {
                vsmt_set_fail(ctx, "SMT VC supports 0 to 8 return values");
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let is_err_ret = sn.text.len > 0 || (sn.flags & NF_FLAG1) != 0;
            let ok_df = vsmt_run_defers(ctx, ctx.defer_base, is_err_ret);
            ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
            ctx.binds.pop_n(ctx.binds.len - saved_binds);
            if !ok_df { return false, false, 0, 0; }
            return true, true, ro, rl;
        }
        if sk == NK_BLOCK {
            let is_g = (sn.flags & NF_FLAG6) != 0;
            let saved_sp = ctx.in_spec;
            if is_g { ctx.in_spec = true; }
            ctx.cont_blk.push(blk_nid);
            ctx.cont_idx.push(i + 1);
            ctx.cont_saved_d.push(saved_d);
            let ok_b, has_b, bo, bl = vsmt_block_value(ctx, sid, 0);
            ctx.cont_blk.pop();
            ctx.cont_idx.pop();
            ctx.cont_saved_d.pop();
            ctx.in_spec = saved_sp;
            if !ok_b {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            if has_b {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return true, true, bo, bl;
            }
            i += 1;
            continue;
        }
        if sk == NK_IFEXPR {
            let ok_c, co0, cl0 = vsmt_expr(ctx, sn.a);
            if !ok_c {
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            let co, cl = vsmt_opt_cond(ctx, co0, cl0);
            let sbase, scnt = vsmt_snap_binds(ctx);
            let old_po, old_pl = vsmt_push_path(ctx, co, cl, false);
            ctx.cont_blk.push(blk_nid);
            ctx.cont_idx.push(i + 1);
            ctx.cont_saved_d.push(saved_d);
            var ok_t, has_t, to, tl = vsmt_block_value(ctx, sn.b, 0);
            let sb_then, _ = vsmt_snap_binds(ctx);
            vsmt_restore_binds(ctx, sbase, scnt, false);
            ctx.path_o = old_po;
            ctx.path_l = old_pl;
            if !ok_t {
                ctx.cont_blk.pop(); ctx.cont_idx.pop(); ctx.cont_saved_d.pop();
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            var ok_e = true; var has_e = false; var eo: i64 = 0; var el: i64 = 0;
            if sn.c != NO_ID {
                let _, _ = vsmt_push_path(ctx, co, cl, true);
                ok_e, has_e, eo, el = vsmt_block_value(ctx, sn.c, 0);
                ctx.path_o = old_po;
                ctx.path_l = old_pl;
            }
            ctx.cont_blk.pop(); ctx.cont_idx.pop(); ctx.cont_saved_d.pop();
            if !ok_e {
                vsmt_restore_binds(ctx, sbase, scnt, true);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                return false, false, 0, 0;
            }
            if !has_t && !has_e {
                var bi: i64 = 0;
                while bi < scnt {
                    let tb = ctx.snap_stack[sb_then + bi];
                    let eb = ctx.binds[bi];
                    if tb.off != eb.off || tb.len != eb.len {
                        let mo, ml = vsmt_mk_ite_val(ctx, co, cl, tb.off, tb.len, eb.off, eb.len);
                        ctx.binds[bi].off = mo;
                        ctx.binds[bi].len = ml;
                    }
                    bi += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
                i += 1; continue;
            }
            if has_t && !has_e {
                let _, _ = vsmt_push_path(ctx, co, cl, true);
                ok_e, has_e, eo, el = vsmt_tr_cont(ctx, blk_nid, i + 1, saved_d);
                ctx.path_o = old_po;
                ctx.path_l = old_pl;
                if !ok_e {
                    vsmt_restore_binds(ctx, sbase, scnt, true);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                var bi: i64 = 0;
                while bi < scnt {
                    let tb = ctx.snap_stack[sb_then + bi];
                    let eb = ctx.binds[bi];
                    if tb.off != eb.off || tb.len != eb.len {
                        let mo, ml = vsmt_mk_ite_val(ctx, co, cl, tb.off, tb.len, eb.off, eb.len);
                        ctx.binds[bi].off = mo;
                        ctx.binds[bi].len = ml;
                    }
                    bi += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                if to >= 0 && tl == 0 && eo >= 0 && el == 0 { return true, true, 0, 0; }
                if (to < 0 || tl > 0) && (eo < 0 || el > 0) {
                    let mo, ml = vsmt_mk_ite_val(ctx, co, cl, to, tl, eo, el);
                    return true, true, mo, ml;
                }
                return false, false, 0, 0;
            }
            if !has_t && has_e {
                let sb_else, _ = vsmt_snap_binds(ctx);
                var bi0: i64 = 0;
                while bi0 < scnt {
                    ctx.binds[bi0].off = ctx.snap_stack[sb_then + bi0].off;
                    ctx.binds[bi0].len = ctx.snap_stack[sb_then + bi0].len;
                    bi0 += 1;
                }
                let _, _ = vsmt_push_path(ctx, co, cl, false);
                ok_t, has_t, to, tl = vsmt_tr_cont(ctx, blk_nid, i + 1, saved_d);
                ctx.path_o = old_po;
                ctx.path_l = old_pl;
                if !ok_t {
                    vsmt_restore_binds(ctx, sbase, scnt, true);
                    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                    ctx.binds.pop_n(ctx.binds.len - saved_binds);
                    return false, false, 0, 0;
                }
                var bi: i64 = 0;
                while bi < scnt {
                    let tb = ctx.binds[bi];
                    let eb = ctx.snap_stack[sb_else + bi];
                    if tb.off != eb.off || tb.len != eb.len {
                        let mo, ml = vsmt_mk_ite_val(ctx, co, cl, tb.off, tb.len, eb.off, eb.len);
                        ctx.binds[bi].off = mo;
                        ctx.binds[bi].len = ml;
                    }
                    bi += 1;
                }
                ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
                ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
                ctx.binds.pop_n(ctx.binds.len - saved_binds);
                if to >= 0 && tl == 0 && eo >= 0 && el == 0 { return true, true, 0, 0; }
                if (to < 0 || tl > 0) && (eo < 0 || el > 0) {
                    let mo, ml = vsmt_mk_ite_val(ctx, co, cl, to, tl, eo, el);
                    return true, true, mo, ml;
                }
                return false, false, 0, 0;
            }
            var bi: i64 = 0;
            while bi < scnt {
                let tb = ctx.snap_stack[sb_then + bi];
                let eb = ctx.binds[bi];
                if tb.off != eb.off || tb.len != eb.len {
                    let mo, ml = vsmt_mk_ite_val(ctx, co, cl, tb.off, tb.len, eb.off, eb.len);
                    ctx.binds[bi].off = mo;
                    ctx.binds[bi].len = ml;
                }
                bi += 1;
            }
            ctx.snap_stack.pop_n(ctx.snap_stack.len - sbase);
            ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
            ctx.binds.pop_n(ctx.binds.len - saved_binds);
            if to >= 0 && tl == 0 && eo >= 0 && el == 0 { return true, true, 0, 0; }
            if (to < 0 || tl > 0) && (eo < 0 || el > 0) {
                let mo, ml = vsmt_mk_ite_val(ctx, co, cl, to, tl, eo, el);
                return true, true, mo, ml;
            }
            return false, false, 0, 0;
        }
        vsmt_set_fail(ctx, "unsupported statement in SMT VC (loops or side effects)");
        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
        ctx.binds.pop_n(ctx.binds.len - saved_binds);
        return false, false, 0, 0;
    }
    if bn.c != NO_ID && !tail_is_stmt {
        let ok_c, has_c, co, cl = vsmt_stmt_or_expr(ctx, bn.c);
        if ok_c && !vsmt_run_defers(ctx, saved_d) {
            ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
            ctx.binds.pop_n(ctx.binds.len - saved_binds);
            return false, false, 0, 0;
        }
        ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
        ctx.binds.pop_n(ctx.binds.len - saved_binds);
        return ok_c, has_c, co, cl;
    }
    let ok_df_end = vsmt_run_defers(ctx, saved_d);
    ctx.defer_stack.pop_n(ctx.defer_stack.len - init_d);
    ctx.binds.pop_n(ctx.binds.len - saved_binds);
    return ok_df_end, false, 0, 0;
}

fn vsmt_u32_contains(arr: const u32[:], val: u32) -> bool {
    var i: i64 = 0;
    while i < arr.len {
        if arr[i] == val { return true; }
        i += 1;
    }
    return false;
}

// Collect `spec fn` and pure helper functions referenced by `nid` in topological order (callees first).
recursive fn vsmt_collect_deps_node(nid: u32, deps: u32[>..]&, visiting: u32[>..]&) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_CALL {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT {
            vsmt_collect_deps_node(g_ast_nodes[n.a as i64].a, deps, visiting);
        }
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len {
            vsmt_collect_deps_node(g_ast_node_ids[(cd.args_off + ai) as i64], deps, visiting);
            ai += 1;
        }
        let cfid = vsmt_resolve_callee_fn(nid);
        if cfid != NO_ID {
            let cf = g_ast_fns[cfid as i64];
            let is_proof_d = (cf.flags2 & FNF2_PROOF) != 0;
            let is_spec_inline = ((cf.flags & FNF_SPEC) != 0 && !is_proof_d) ||
                                 ((cf.flags & FNF_PURE) != 0 && cf.contracts_len == 0 && !is_proof_d);
            if is_spec_inline && (cf.flags & FNF_EXTERN) == 0 && cf.body != NO_ID {
                if !vsmt_u32_contains(deps[..], cfid) && !vsmt_u32_contains(visiting[..], cfid) {
                    visiting.push(cfid);
                    let csp = vsmt_find_primary_spec(cfid);
                    let cbody = if csp != NO_ID { g_tc_specs[csp as i64].body } else { cf.body };
                    vsmt_collect_deps_node(cbody, deps, visiting);
                    visiting.pop();
                    if !vsmt_spec_fn_needs_inline(cfid, csp) {
                        deps.push(cfid);
                    }
                }
            } else if (cf.flags & FNF_EXTERN) == 0 && cf.contracts_len > 0 {
                if !vsmt_u32_contains(visiting[..], cfid) {
                    visiting.push(cfid);
                    var cci: u32 = 0;
                    while cci < cf.contracts_len {
                        vsmt_collect_deps_node(g_ast_contracts[(cf.contracts_off + cci) as i64].expr, deps, visiting);
                        cci += 1;
                    }
                    visiting.pop();
                }
            }
        }
        return;
    }
    if k == NK_WHILE {
        vsmt_collect_deps_node(n.a, deps, visiting);
        vsmt_collect_deps_node(n.b, deps, visiting);
        vsmt_collect_deps_node(n.c, deps, visiting);
        let ioff, ilen = ast_while_invs(nid);
        var ii: u32 = 0;
        while ii < ilen { vsmt_collect_deps_node(g_ast_contracts[(ioff + ii) as i64].expr, deps, visiting); ii += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        vsmt_collect_deps_node(fd.iter, deps, visiting);
        vsmt_collect_deps_node(fd.body, deps, visiting);
        var ii: u32 = 0;
        while ii < fd.invs_len { vsmt_collect_deps_node(g_ast_contracts[(fd.invs_off + ii) as i64].expr, deps, visiting); ii += 1; }
        return;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_DOT {
        vsmt_collect_deps_node(n.a, deps, visiting);
        return;
    }
    if k == NK_BINARY || k == NK_INDEX || k == NK_ASSIGN || k == NK_PROVE_BY {
        vsmt_collect_deps_node(n.a, deps, visiting);
        vsmt_collect_deps_node(n.b, deps, visiting);
        return;
    }
    if k == NK_REVEAL {
        let rfid = if nid < g_tc_naux.len { g_tc_naux[nid as i64] } else { NO_ID };
        if rfid != NO_ID && rfid < g_ast_fns.len && !vsmt_u32_contains(deps[..], rfid) && !vsmt_u32_contains(visiting[..], rfid) {
            visiting.push(rfid);
            let rsp = vsmt_find_primary_spec(rfid);
            let rbody = if rsp != NO_ID { g_tc_specs[rsp as i64].body } else { g_ast_fns[rfid as i64].body };
            vsmt_collect_deps_node(rbody, deps, visiting);
            visiting.pop();
            deps.push(rfid);
        }
        return;
    }
    if k == NK_BROADCAST_USE {
        let bfid = if nid < g_tc_naux.len { g_tc_naux[nid as i64] } else { NO_ID };
        if bfid != NO_ID && bfid < g_ast_fns.len && !vsmt_u32_contains(visiting[..], bfid) {
            visiting.push(bfid);
            let bf = g_ast_fns[bfid as i64];
            var bci: u32 = 0;
            while bci < bf.contracts_len {
                vsmt_collect_deps_node(g_ast_contracts[(bf.contracts_off + bci) as i64].expr, deps, visiting);
                bci += 1;
            }
            visiting.pop();
        }
        return;
    }
    if k == NK_IFEXPR || k == NK_QUANT {
        vsmt_collect_deps_node(n.a, deps, visiting);
        vsmt_collect_deps_node(n.b, deps, visiting);
        vsmt_collect_deps_node(n.c, deps, visiting);
        return;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            vsmt_collect_deps_node(g_ast_node_ids[(n.a + i) as i64], deps, visiting);
            i += 1;
        }
        vsmt_collect_deps_node(n.c, deps, visiting);
        return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            vsmt_collect_deps_node(g_ast_node_ids[(n.a + i) as i64], deps, visiting);
            i += 1;
        }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            vsmt_collect_deps_node(g_ast_node_ids[(vd.inits_off + i) as i64], deps, visiting);
            i += 1;
        }
        return;
    }
}

fn vsmt_emit_spec_fn(smt: u8[>..]&, dep_fid: u32, fail_why: u8[>..]&) -> bool {
    let f = g_ast_fns[dep_fid as i64];
    let sp_id = vsmt_find_primary_spec(dep_fid);
    var rtid = NO_ID;
    var body = f.body;
    if sp_id != NO_ID {
        let sp = g_tc_specs[sp_id as i64];
        if sp.rets_len != 1 {
            fail_why.append("spec fn must have single return value");
            return false;
        }
        rtid = g_tc_type_ids[sp.rets_off as i64];
        body = sp.body;
    } else if f.rets_len == 1 {
        rtid = g_ast_type_ids[f.rets_off as i64];
    }
    if rtid == NO_ID || rtid >= g_ast_types.len {
        fail_why.append("spec fn return type unavailable for SMT translation");
        return false;
    }
    let rtk = g_ast_types[rtid as i64].kind;
    if rtk != TY_INT && rtk != TY_BOOL && rtk != TY_FLT {
        fail_why.append("spec fn must return integer, float, or bool for SMT translation");
        return false;
    }
    var dctx = VsmtCtx { fn_id: dep_fid, sp_id: sp_id, in_spec: false, ok: true };
    var pi_init: u32 = 0;
    while pi_init < f.params_len {
        let pt_i = vsmt_param_type_id(dep_fid, sp_id, pi_init);
        if pt_i != NO_ID && pt_i < g_ast_types.len && vsmt_is_supported_slice(pt_i) {
            let bo_o = dctx.tmp_buf.len;
            dctx.tmp_buf.append("p_");
            sh_append_i64(dctx.tmp_buf, pi_init);
            dctx.tmp_buf.append("_off");
            let bo_l = dctx.tmp_buf.len - bo_o;
            let lo_o = dctx.tmp_buf.len;
            dctx.tmp_buf.append("p_");
            sh_append_i64(dctx.tmp_buf, pi_init);
            dctx.tmp_buf.append("_len");
            let lo_l = dctx.tmp_buf.len - lo_o;
            dctx.sub_spis.push(pi_init);
            dctx.sub_parents.push(pi_init);
            dctx.sub_boffs.push(VsmtBind { vid: 0, off: bo_o, len: bo_l });
            dctx.sub_slens.push(VsmtBind { vid: 0, off: lo_o, len: lo_l });
            dctx.param_svals.push(-1);
        } else if pt_i != NO_ID && pt_i < g_ast_types.len {
            let ok_fs, fs_id = vn_is_flat_scalar_struct(vn_unwrap_ref(pt_i));
            if ok_fs {
                let st_i = g_ast_structs[fs_id as i64];
                let f_off = dctx.sval_foff.len as u32;
                var fp_i: u32 = 0;
                var fi_i: u32 = 0;
                while fi_i < st_i.fields_len {
                    if !g_ast_fields[(st_i.fields_off + fi_i) as i64].is_pad {
                        let fo_s = dctx.tmp_buf.len;
                        dctx.tmp_buf.append("p_");
                        sh_append_i64(dctx.tmp_buf, pi_init);
                        dctx.tmp_buf.append("_f");
                        sh_append_i64(dctx.tmp_buf, fp_i);
                        dctx.sval_foff.push(fo_s);
                        dctx.sval_flen.push(dctx.tmp_buf.len - fo_s);
                        fp_i += 1;
                    }
                    fi_i += 1;
                }
                let sidx = dctx.svals.len as i32;
                dctx.svals.push(VnStructVal { st_id: fs_id, f_off: f_off, f_len: fp_i });
                dctx.param_svals.push(sidx);
            } else {
                dctx.param_svals.push(-1);
            }
        } else {
            dctx.param_svals.push(-1);
        }
        pi_init += 1;
    }
    let ok_b, has_b, bo, bl = vsmt_block_value(dctx, body, 0);
    if !ok_b || !has_b || !dctx.ok {
        fail_why.append("cannot translate spec fn ");
        fail_why.append(ast_str(f.name));
        fail_why.append(": ");
        fail_why.append(dctx.fail_why[..]);
        return false;
    }
    smt.append(if (f.flags & FNF_REC) != 0 { "(define-fun-rec spec_" } else { "(define-fun spec_" });
    sh_append_i64(smt, dep_fid);
    smt.append(" (");
    var pi: u32 = 0;
    var first_p = true;
    while pi < f.params_len {
        let pt = vsmt_param_type_id(dep_fid, sp_id, pi);
        if pt == NO_ID || pt >= g_ast_types.len {
            fail_why.append("unsupported parameter type in spec fn");
            return false;
        }
        let upt = vn_unwrap_ref(pt);
        let ptk = g_ast_types[upt as i64].kind;
        if !first_p { smt.push(' '); }
        first_p = false;
        if ptk == TY_INT {
            smt.append("(p_");
            sh_append_i64(smt, pi);
            smt.append(" Int)");
        } else if ptk == TY_FLT {
            smt.append("(p_");
            sh_append_i64(smt, pi);
            smt.append(" Real)");
        } else if ptk == TY_BOOL {
            smt.append("(p_");
            sh_append_i64(smt, pi);
            smt.append(" Bool)");
        } else if vsmt_is_supported_slice(pt) {
            let ek = g_ast_types[g_ast_types[pt as i64].sub as i64].kind;
            smt.append("(p_");
            sh_append_i64(smt, pi);
            smt.append(if ek == TY_BOOL { "_arr (Array Int Bool)) (p_" } else { "_arr (Array Int Int)) (p_" });
            sh_append_i64(smt, pi);
            smt.append("_off Int) (p_");
            sh_append_i64(smt, pi);
            smt.append("_len Int)");
        } else {
            let ok_fs, fs_id = vn_is_flat_scalar_struct(upt);
            if ok_fs {
                let st_i = g_ast_structs[fs_id as i64];
                var fp_i: u32 = 0;
                var fi_i: u32 = 0;
                while fi_i < st_i.fields_len {
                    let fl = g_ast_fields[(st_i.fields_off + fi_i) as i64];
                    if !fl.is_pad {
                        if fp_i > 0 { smt.push(' '); }
                        smt.append("(p_");
                        sh_append_i64(smt, pi);
                        smt.append("_f");
                        sh_append_i64(smt, fp_i);
                        let fk = g_ast_types[fl.type_id as i64].kind;
                        smt.append(if fk == TY_BOOL { " Bool)" } else if fk == TY_FLT { " Real)" } else { " Int)" });
                        fp_i += 1;
                    }
                    fi_i += 1;
                }
            } else {
                fail_why.append("unsupported parameter type in spec fn");
                return false;
            }
        }
        pi += 1;
    }
    smt.append(") ");
    smt.append(if rtk == TY_BOOL { "Bool " } else if rtk == TY_FLT { "Real " } else { "Int " });
    smt.append(dctx.tmp_buf[bo..(bo + bl)]);
    smt.append(")\n");
    if (f.flags2 & FNF2_OPAQUE) != 0 {
        smt.append("(declare-fun spec_uf_");
        sh_append_i64(smt, dep_fid);
        smt.append(" (");
        pi = 0;
        first_p = true;
        while pi < f.params_len {
            let pt_o = vsmt_param_type_id(dep_fid, sp_id, pi);
            let upt_o = vn_unwrap_ref(pt_o);
            let ptk_o = g_ast_types[upt_o as i64].kind;
            if !first_p { smt.push(' '); }
            first_p = false;
            if ptk_o == TY_INT { smt.append("Int"); }
            else if ptk_o == TY_FLT { smt.append("Real"); }
            else if ptk_o == TY_BOOL { smt.append("Bool"); }
            else { smt.append("Int"); }
            pi += 1;
        }
        smt.append(") ");
        smt.append(if rtk == TY_BOOL { "Bool)\n" } else if rtk == TY_FLT { "Real)\n" } else { "Int)\n" });
    }
    // S-020: For non-`spec` `pure fn`, also emit its exact runtime safety predicate `spec_ok_<id>`!
    if (f.flags & FNF_SPEC) == 0 {
        smt.append(if (f.flags & FNF_REC) != 0 { "(define-fun-rec spec_ok_" } else { "(define-fun spec_ok_" });
        sh_append_i64(smt, dep_fid);
        smt.append(" (");
        pi = 0;
        first_p = true;
        while pi < f.params_len {
            let pt = vsmt_param_type_id(dep_fid, sp_id, pi);
            let upt = vn_unwrap_ref(pt);
            let ptk = g_ast_types[upt as i64].kind;
            if !first_p { smt.push(' '); }
            first_p = false;
            if ptk == TY_INT {
                smt.append("(p_");
                sh_append_i64(smt, pi);
                smt.append(" Int)");
            } else if ptk == TY_FLT {
                smt.append("(p_");
                sh_append_i64(smt, pi);
                smt.append(" Real)");
            } else if ptk == TY_BOOL {
                smt.append("(p_");
                sh_append_i64(smt, pi);
                smt.append(" Bool)");
            } else if vsmt_is_supported_slice(pt) {
                let ek = g_ast_types[g_ast_types[pt as i64].sub as i64].kind;
                smt.append("(p_");
                sh_append_i64(smt, pi);
                smt.append(if ek == TY_BOOL { "_arr (Array Int Bool)) (p_" } else { "_arr (Array Int Int)) (p_" });
                sh_append_i64(smt, pi);
                smt.append("_off Int) (p_");
                sh_append_i64(smt, pi);
                smt.append("_len Int)");
            } else {
                let ok_fs, fs_id = vn_is_flat_scalar_struct(upt);
                if ok_fs {
                    let st_i = g_ast_structs[fs_id as i64];
                    var fp_i: u32 = 0;
                    var fi_i: u32 = 0;
                    while fi_i < st_i.fields_len {
                        let fl = g_ast_fields[(st_i.fields_off + fi_i) as i64];
                        if !fl.is_pad {
                            if fp_i > 0 { smt.push(' '); }
                            smt.append("(p_");
                            sh_append_i64(smt, pi);
                            smt.append("_f");
                            sh_append_i64(smt, fp_i);
                            let fk = g_ast_types[fl.type_id as i64].kind;
                            smt.append(if fk == TY_BOOL { " Bool)" } else if fk == TY_FLT { " Real)" } else { " Int)" });
                            fp_i += 1;
                        }
                        fi_i += 1;
                    }
                }
            }
            pi += 1;
        }
        smt.append(") Bool ");
        if dctx.has_ovf {
            smt.append("(and ");
            smt.append(dctx.ovf_buf[..]);
            smt.push(')');
        } else {
            smt.append("true");
        }
        smt.append(")\n");
    }
    return true;
}

// Extract the solver verdict line (`sat` | `unsat` | `unknown`) immediately following `marker`.
fn vsmt_parse_section_verdict(z3_out: const u8[:], marker: const u8[:], out: u8[>..]&) -> i64 {
    out.clear();
    let at = sh_find_sub(z3_out, 0, marker);
    if at < 0 { return -1; }
    var p = at + marker.len;
    while p < z3_out.len && (z3_out[p] == '\r' || z3_out[p] == '\n' || z3_out[p] == ' ' || z3_out[p] == '\t') {
        p += 1;
    }
    let start = p;
    while p < z3_out.len && z3_out[p] != '\n' && z3_out[p] != '\r' && z3_out[p] != ' ' && z3_out[p] != '\t' {
        p += 1;
    }
    if p > start { out.append(z3_out[start..p]); }
    return p;
}

// Parse a Z3 `(get-value (...))` entry for `sym` (e.g. `(p_0 0)` or `(p_0 (- 5))`)
// into `val_out` (e.g. `0` or `-5`).
fn vsmt_parse_z3_val(z3_out: const u8[:], start_at: i64, sym: const u8[:], val_out: u8[>..]&) -> bool {
    val_out.clear();
    var pat: u8[>..] = [];
    pat.push('(');
    pat.append(sym);
    pat.push(' ');
    let at = sh_find_sub(z3_out, start_at, pat[..]);
    if at < 0 { return false; }
    var p = at + pat.len;
    while p < z3_out.len && (z3_out[p] == ' ' || z3_out[p] == '\t' || z3_out[p] == '\n' || z3_out[p] == '\r') { p += 1; }
    if p >= z3_out.len { return false; }
    if z3_out[p] == '(' {
        p += 1;
        while p < z3_out.len && (z3_out[p] == ' ' || z3_out[p] == '\t') { p += 1; }
        if p < z3_out.len && z3_out[p] == '-' {
            val_out.push('-');
            p += 1;
            while p < z3_out.len && (z3_out[p] == ' ' || z3_out[p] == '\t') { p += 1; }
            let start = p;
            while p < z3_out.len && z3_out[p] != ')' && z3_out[p] != ' ' && z3_out[p] != '\n' { p += 1; }
            if p > start {
                val_out.append(z3_out[start..p]);
                return true;
            }
        }
        return false;
    }
    let start = p;
    while p < z3_out.len && z3_out[p] != ')' && z3_out[p] != ' ' && z3_out[p] != '\n' && z3_out[p] != '\r' { p += 1; }
    if p > start {
        val_out.append(z3_out[start..p]);
        return true;
    }
    return false;
}

fn vsmt_cache_path(solver_path: const u8[:], timeout_ms: i64, smt: const u8[:], out: u8[>..]&) -> bool {
    let _ = timeout_ms;
    out.clear();
    var khome: u8[>..] = [];
    fs_klang_home(khome);
    if khome.len == 0 { return false; }
    var sver: u8[>..] = [];
    vsmt_solver_version(solver_path, sver);
    var cdir: u8[>..] = [];
    fs_join_path(khome[..], "verify-cache", cdir);
    var key_in: u8[>..] = "k-vsmt-v4\0";
    key_in.append(solver_path);
    key_in.push(0);
    key_in.append(sver[..]);
    key_in.push(0);
    key_in.append(smt);
    var hex: u8[>..] = [];
    sh_sha256_hex(key_in[..], hex);
    hex.append(".v4");
    fs_join_path(cdir[..], hex[..], out);
    return true;
}

fn vsmt_has_fatal_error(z3_out: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < z3_out.len {
        let idx = sh_find_sub(z3_out, pos, "(error");
        if idx < 0 { return false; }
        var eol = sh_find_byte(z3_out, idx, '\n');
        if eol < 0 { eol = z3_out.len; }
        if sh_find_sub(z3_out[idx..eol], 0, "model is not available") < 0 {
            return true;
        }
        pos = eol + 1;
    }
    return false;
}

fn vsmt_verify_ensure_clause(fn_id: u32, sp_id: u32, c: AstContract,
                             solver_path: const u8[:], opts: VsmtOpts,
                             detail_out:  u8[>..]&, cex_args_out: u8[>..]&,
                             was_cached: bool&) -> u8 {
    detail_out.clear();
    cex_args_out.clear();
    was_cached = false;

    if solver_path.len == 0 && g_vsmt_active_emit_smt2.len == 0 {
        detail_out.append("SMT solver not found on PATH (install z3 or pass --solver)");
        return VSMT_UNKNOWN;
    }

    let f = g_ast_fns[fn_id as i64];
    let sp = g_tc_specs[sp_id as i64];
    if sp.body == NO_ID || sp.rets_len > 8 {
        detail_out.append("SMT VC supports 0 to 8 return values");
        return VSMT_UNKNOWN;
    }
    let has_ret = sp.rets_len >= 1;
    let is_tuple_ret = sp.rets_len >= 2;
    var rt:         u32  = NO_ID;
    var rtk:        u8   = 0;
    var ret_st_id:  u32  = NO_ID;
    var is_st_ret:  bool = false;
    var ret_en_id:  u32  = NO_ID;
    var is_en_ret:  bool = false;
    var is_adt_ret: bool = false;
    var is_opt_ret: bool = false;
    if has_ret && !is_tuple_ret {
        rt = g_tc_type_ids[sp.rets_off as i64];
        rtk = g_ast_types[rt as i64].kind;
        let ok_rst, rst_id = vn_is_scalar_struct(rt);
        let ok_ren, ren_id = vn_is_fieldless_enum(rt);
        let ok_radt, radt_en = vn_is_scalar_adt_enum(rt);
        let ok_ropt, _ = vn_is_opt_ref(rt);
        if ok_rst {
            is_st_ret = true;
            ret_st_id = rst_id;
        } else if ok_ren {
            is_en_ret = true;
            ret_en_id = ren_id;
        } else if ok_radt {
            is_adt_ret = true;
            ret_en_id = radt_en;
        } else if ok_ropt {
            is_opt_ret = true;
        } else if rtk != TY_INT && rtk != TY_BOOL && rtk != TY_FLT && rtk != TY_SPEC_SEQ && rtk != TY_SPEC_MAP {
            detail_out.append("SMT VC currently supports integer, finite-float, bool, enum, optional, Seq/Map, and scalar-struct return types");
            return VSMT_UNKNOWN;
        }
    }
    g_vsmt_cur_solver.clear();
    g_vsmt_cur_solver.append(solver_path);
    g_vsmt_cur_tmo = opts.timeout_ms;

    var smt: u8[>..] = [];
    smt.append("(set-logic ALL)\n");

    var ctx = VsmtCtx {
        fn_id:          fn_id, sp_id: sp_id, root_fn_id: fn_id, root_sp_id: sp_id,
        in_spec:        true, ok: true, ens_expr_nid: c.expr,
        active_enum_id: ret_en_id,
    };

    // Declare parameters: exact machine integer bounds, bools, fieldless enums, scalar structs (+ struct invariants), and slices.
    var has_slice_param = false;
    var has_struct_param = false;
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let raw_pt = g_tc_vars[pv as i64].type_id;
        let ok_popt, popt_sub = vn_is_opt_ref(raw_pt);
        let pt = vn_unwrap_ref(raw_pt);
        let ptk = g_ast_types[pt as i64].kind;
        let ok_pst, pst_id = vn_is_scalar_struct(pt);
        let ok_pen, pen_id = vn_is_fieldless_enum(pt);
        let ok_padt, padt_en = vn_is_scalar_adt_enum(pt);
        if ok_popt {
            has_struct_param = true;
            let dmark_p = ctx.decls_buf.len;
            let ok_po, poo, _ = vsmt_mk_fresh_ty(ctx, raw_pt);
            if !ok_po || poo >= 0 {
                detail_out.append("unsupported optional parameter storage in SMT VC");
                return VSMT_UNKNOWN;
            }
            if ctx.decls_buf.len > dmark_p {
                smt.append(ctx.decls_buf[dmark_p..ctx.decls_buf.len]);
                ctx.decls_buf.pop_n(ctx.decls_buf.len - dmark_p);
            }
            let s_idx = ((-poo) - 1) as i32;
            ctx.param_svals.push(s_idx);
            let ok_ost, ost_id = vn_is_scalar_struct(popt_sub);
            if ok_ost && g_ast_structs[ost_id as i64].invs_len > 0 {
                let ost = g_ast_structs[ost_id as i64];
                let osv = ctx.svals[s_idx as i64];
                let oso = ctx.sval_foff[osv.f_off as i64];
                let osl = ctx.sval_flen[osv.f_off as i64];
                let ovo = ctx.sval_foff[(osv.f_off + 1) as i64];
                if ovo < 0 {
                    let saved_siv = ctx.struct_inv_sval;
                    ctx.struct_inv_sval = ((-ovo) - 1) as i32;
                    var ici_o: u32 = 0;
                    while ici_o < ost.invs_len {
                        let ok_ic, ico, icl = vsmt_expr(ctx, g_ast_contracts[(ost.invs_off + ici_o) as i64].expr);
                        if !ok_ic {
                            ctx.struct_inv_sval = saved_siv;
                            detail_out.append("cannot translate optional struct invariant");
                            return VSMT_UNKNOWN;
                        }
                        smt.append("(assert (=> ");
                        smt.append(ctx.tmp_buf[oso..(oso + osl)]);
                        smt.push(' ');
                        smt.append(ctx.tmp_buf[ico..(ico + icl)]);
                        smt.append("))\n");
                        ici_o += 1;
                    }
                    ctx.struct_inv_sval = saved_siv;
                }
            }
        } else if ptk == TY_INT {
            let pst = g_ast_types[pt as i64].storage;
            let lo = vsmt_int_lo_str(pst);
            let hi = vsmt_int_hi_str(pst);
            if ast_int_is_math(pst) {
                smt.append("(declare-const p_");
                sh_append_i64(smt, pi);
                smt.append(" Int)\n");
                if pst == IS_MATH_NAT {
                    smt.append("(assert (<= 0 p_");
                    sh_append_i64(smt, pi);
                    smt.append("))\n");
                }
                ctx.param_svals.push(-1);
            } else {
                if lo.len == 0 || hi.len == 0 {
                    detail_out.append("unsupported integer parameter storage in SMT VC");
                    return VSMT_UNKNOWN;
                }
                smt.append("(declare-const p_");
                sh_append_i64(smt, pi);
                smt.append(" Int)\n(assert (and (<= ");
                smt.append(lo);
                smt.append(" p_");
                sh_append_i64(smt, pi);
                smt.append(") (<= p_");
                sh_append_i64(smt, pi);
                smt.push(' ');
                smt.append(hi);
                smt.append(")))\n");
                ctx.param_svals.push(-1);
            }
        } else if ptk == TY_BOOL {
            smt.append("(declare-const p_");
            sh_append_i64(smt, pi);
            smt.append(" Bool)\n");
            ctx.param_svals.push(-1);
        } else if ptk == TY_FLT {
            let pname = if pi < f.params_len { ast_str(g_ast_params[(f.params_off + pi) as i64].name) } else { "" };
            if !vsmt_fn_bounds_flt_param(fn_id, pname) {
                detail_out.append("finite-float parameter requires explicit finite bounds (lo <= x && x <= hi) in requires");
                return VSMT_UNKNOWN;
            }
            smt.append("(declare-const p_");
            sh_append_i64(smt, pi);
            smt.append(" Real)\n");
            ctx.param_svals.push(-1);
        } else if ok_pen {
            let pen = g_ast_enums[pen_id as i64];
            if ctx.active_enum_id == NO_ID { ctx.active_enum_id = pen_id; }
            smt.append("(declare-const p_");
            sh_append_i64(smt, pi);
            smt.append(" Int)\n(assert (and (<= 0 p_");
            sh_append_i64(smt, pi);
            smt.append(") (<= p_");
            sh_append_i64(smt, pi);
            smt.push(' ');
            sh_append_i64(smt, (pen.vars_len as i64) - 1);
            smt.append(")))\n");
            ctx.param_svals.push(-1);
        } else if ok_padt {
            has_struct_param = true;
            let pen = g_ast_enums[padt_en as i64];
            if ctx.active_enum_id == NO_ID { ctx.active_enum_id = padt_en; }
            let f_off = ctx.sval_foff.len as u32;
            let toff = ctx.tmp_buf.len;
            ctx.tmp_buf.append("p_");
            sh_append_i64(ctx.tmp_buf, pi);
            ctx.tmp_buf.append("_f_0");
            let tlen = ctx.tmp_buf.len - toff;
            ctx.sval_foff.push(toff);
            ctx.sval_flen.push(tlen);
            smt.append("(declare-const ");
            smt.append(ctx.tmp_buf[toff..(toff + tlen)]);
            smt.append(" Int)\n(assert (and (<= 0 ");
            smt.append(ctx.tmp_buf[toff..(toff + tlen)]);
            smt.append(") (<= ");
            smt.append(ctx.tmp_buf[toff..(toff + tlen)]);
            smt.push(' ');
            sh_append_i64(smt, (pen.vars_len as i64) - 1);
            smt.append(")))\n");
            var f_len: u32 = 1;
            var vi:    u32 = 0;
            while vi < pen.vars_len {
                let vd = g_ast_variants[(pen.vars_off + vi) as i64];
                if vd.has_payload {
                    var fi: u32 = 0;
                    while fi < vd.fields_len {
                        let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                        if !fl.is_pad {
                            let ft = g_ast_types[fl.type_id as i64];
                            let noff = ctx.tmp_buf.len;
                            ctx.tmp_buf.append("p_");
                            sh_append_i64(ctx.tmp_buf, pi);
                            ctx.tmp_buf.append("_f_");
                            sh_append_i64(ctx.tmp_buf, f_len);
                            let nlen = ctx.tmp_buf.len - noff;
                            ctx.sval_foff.push(noff);
                            ctx.sval_flen.push(nlen);
                            if ft.kind == TY_INT {
                                let lo = vsmt_int_lo_str(ft.storage);
                                let hi = vsmt_int_hi_str(ft.storage);
                                if lo.len == 0 || hi.len == 0 { detail_out.append("unsupported enum payload field storage"); return VSMT_UNKNOWN; }
                                smt.append("(declare-const ");
                                smt.append(ctx.tmp_buf[noff..(noff + nlen)]);
                                smt.append(" Int)\n(assert (and (<= ");
                                smt.append(lo);
                                smt.push(' ');
                                smt.append(ctx.tmp_buf[noff..(noff + nlen)]);
                                smt.append(") (<= ");
                                smt.append(ctx.tmp_buf[noff..(noff + nlen)]);
                                smt.push(' ');
                                smt.append(hi);
                                smt.append(")))\n");
                            } else {
                                smt.append("(declare-const ");
                                smt.append(ctx.tmp_buf[noff..(noff + nlen)]);
                                smt.append(" Bool)\n");
                            }
                            f_len += 1;
                        }
                        fi += 1;
                    }
                }
                vi += 1;
            }
            let s_idx = ctx.svals.len as i32;
            ctx.svals.push(VnStructVal { st_id: VN_ADT_TAG_BASE | padt_en, f_off: f_off, f_len: f_len });
            ctx.param_svals.push(s_idx);
        } else if ok_pst {
            let pname = if pi < f.params_len { ast_str(g_ast_params[(f.params_off + pi) as i64].name) } else { "" };
            if !vn_struct_flt_fields_bounded(fn_id, pname, pst_id) {
                detail_out.append("float struct field requires explicit finite bounds in requires or struct invariant");
                return VSMT_UNKNOWN;
            }
            has_struct_param = true;
            let dmark_st = ctx.decls_buf.len;
            let ok_ps, pso, _ = vsmt_mk_fresh_ty(ctx, pt);
            if !ok_ps || pso >= 0 {
                detail_out.append("unsupported struct parameter storage in SMT VC");
                return VSMT_UNKNOWN;
            }
            if ctx.decls_buf.len > dmark_st {
                smt.append(ctx.decls_buf[dmark_st..ctx.decls_buf.len]);
                ctx.decls_buf.pop_n(ctx.decls_buf.len - dmark_st);
            }
            let s_idx = ((-pso) - 1) as i32;
            ctx.param_svals.push(s_idx);
            let dmark_inv = ctx.decls_buf.len;
            if !vsmt_emit_struct_invs(ctx, pst_id, pso, 0) {
                detail_out.append("cannot translate struct invariant: ");
                detail_out.append(ctx.fail_why[..]);
                return VSMT_UNKNOWN;
            }
            if ctx.decls_buf.len > dmark_inv {
                smt.append(ctx.decls_buf[dmark_inv..ctx.decls_buf.len]);
                ctx.decls_buf.pop_n(ctx.decls_buf.len - dmark_inv);
            }
        } else if vsmt_is_supported_slice(pt) {
            has_slice_param = true;
            let _, et, fixed_sz = vn_is_array_like(pt);
            let cap_p = vn_arr_cap(pt);
            let etk = g_ast_types[et as i64].kind;
            smt.append("(declare-const p_");
            sh_append_i64(smt, pi);
            smt.append(if etk == TY_BOOL { "_arr (Array Int Bool))\n" } else { "_arr (Array Int Int))\n" });
            smt.append("(declare-const p_");
            sh_append_i64(smt, pi);
            if fixed_sz > 0 {
                smt.append("_len Int)\n(assert (= p_");
                sh_append_i64(smt, pi);
                smt.append("_len ");
                sh_append_i64(smt, fixed_sz);
                smt.append("))\n");
            } else {
                smt.append("_len Int)\n(assert (and (<= 0 p_");
                sh_append_i64(smt, pi);
                smt.append("_len) (<= p_");
                sh_append_i64(smt, pi);
                smt.append("_len ");
                sh_append_i64(smt, if cap_p > 0 { cap_p } else { 9223372036854775807 });
                smt.append(")))\n");
            }
            let ok_fs_p, fs_p_id = vn_is_flat_scalar_struct(et);
            if ok_fs_p {
                let st_p = g_ast_structs[fs_p_id as i64];
                var fp_p: u32 = 0; var fi_p: u32 = 0;
                while fi_p < st_p.fields_len && fp_p < 8 {
                    let fl_p = g_ast_fields[(st_p.fields_off + fi_p) as i64];
                    if !fl_p.is_pad {
                        let ftk_p = g_ast_types[fl_p.type_id as i64].kind;
                        smt.append("(declare-const p_");
                        sh_append_i64(smt, pi);
                        smt.append("_f");
                        sh_append_i64(smt, fp_p);
                        smt.append(if ftk_p == TY_BOOL { "_arr (Array Int Bool))\n" } else if ftk_p == TY_FLT { "_arr (Array Int Real))\n" } else { "_arr (Array Int Int))\n" });
                        if ftk_p == TY_INT {
                            let elo = vsmt_int_lo_str(g_ast_types[fl_p.type_id as i64].storage);
                            let ehi = vsmt_int_hi_str(g_ast_types[fl_p.type_id as i64].storage);
                            if elo.len > 0 && ehi.len > 0 {
                                smt.append("(assert (forall ((__e Int)) (=> (and (<= 0 __e) (< __e p_");
                                sh_append_i64(smt, pi);
                                smt.append("_len)) (and (<= ");
                                smt.append(elo);
                                smt.append(" (select p_");
                                sh_append_i64(smt, pi);
                                smt.append("_f");
                                sh_append_i64(smt, fp_p);
                                smt.append("_arr __e)) (<= (select p_");
                                sh_append_i64(smt, pi);
                                smt.append("_f");
                                sh_append_i64(smt, fp_p);
                                smt.append("_arr __e) ");
                                smt.append(ehi);
                                smt.append(")))))\n");
                            }
                        }
                        fp_p += 1;
                    }
                    fi_p += 1;
                }
            } else if etk == TY_INT {
                let elo = vsmt_int_lo_str(g_ast_types[et as i64].storage);
                let ehi = vsmt_int_hi_str(g_ast_types[et as i64].storage);
                if elo.len > 0 && ehi.len > 0 {
                    smt.append("(assert (forall ((__e Int)) (=> (and (<= 0 __e) (< __e p_");
                    sh_append_i64(smt, pi);
                    smt.append("_len)) (and (<= ");
                    smt.append(elo);
                    smt.append(" (select p_");
                    sh_append_i64(smt, pi);
                    smt.append("_arr __e)) (<= (select p_");
                    sh_append_i64(smt, pi);
                    smt.append("_arr __e) ");
                    smt.append(ehi);
                    smt.append(")))))\n");
                }
            }
            ctx.param_svals.push(-1);
        } else if ptk == TY_SPEC_SEQ {
            has_struct_param = true;
            let ao = ctx.tmp_buf.len; ctx.tmp_buf.append("p_"); sh_append_i64(ctx.tmp_buf, pi); ctx.tmp_buf.append("_arr"); let al = ctx.tmp_buf.len - ao;
            let lo = ctx.tmp_buf.len; ctx.tmp_buf.append("p_"); sh_append_i64(ctx.tmp_buf, pi); ctx.tmp_buf.append("_len"); let ll = ctx.tmp_buf.len - lo;
            smt.append("(declare-const p_"); sh_append_i64(smt, pi); smt.append("_arr (Array Int Int))\n");
            smt.append("(declare-const p_"); sh_append_i64(smt, pi); smt.append("_len Int)\n(assert (<= 0 p_");
            sh_append_i64(smt, pi); smt.append("_len))\n");
            let so, _ = vsmt_mk_seq_val(ctx, ao, al, lo, ll);
            ctx.param_svals.push(((-so) - 1) as i32);
        } else if ptk == TY_SPEC_MAP {
            has_struct_param = true;
            let d_o = ctx.tmp_buf.len; ctx.tmp_buf.append("p_"); sh_append_i64(ctx.tmp_buf, pi); ctx.tmp_buf.append("_dom"); let d_l = ctx.tmp_buf.len - d_o;
            let v_o = ctx.tmp_buf.len; ctx.tmp_buf.append("p_"); sh_append_i64(ctx.tmp_buf, pi); ctx.tmp_buf.append("_val"); let v_l = ctx.tmp_buf.len - v_o;
            smt.append("(declare-const p_"); sh_append_i64(smt, pi); smt.append("_dom (Array Int Bool))\n");
            smt.append("(declare-const p_"); sh_append_i64(smt, pi); smt.append("_val (Array Int Int))\n");
            let so, _ = vsmt_mk_map_val(ctx, d_o, d_l, v_o, v_l);
            ctx.param_svals.push(((-so) - 1) as i32);
        } else {
            detail_out.append("SMT VC currently supports integer, bool, scalar-struct, Seq/Map, and slice parameters");
            return VSMT_UNKNOWN;
        }
        pi += 1;
    }

    // Collect & emit referenced `spec fn` / pure helper oracles in topological order.
    var deps:     u32[>..] = [];
    var visiting: u32[>..] = [];
    visiting.push(fn_id);
    var dci: u32 = 0;
    while dci < f.contracts_len {
        let ct_d = g_ast_contracts[(f.contracts_off + dci) as i64];
        if !ct_d.is_ensures { vsmt_collect_deps_node(ct_d.expr, deps, visiting); }
        dci += 1;
    }
    vsmt_collect_deps_node(c.expr, deps, visiting);
    vsmt_collect_deps_node(sp.body, deps, visiting);
    var di: i64 = 0;
    while di < deps.len {
        if !vsmt_emit_spec_fn(smt, deps[di], detail_out) {
            return VSMT_UNKNOWN;
        }
        di += 1;
    }

    // Pre-bind initial slice arrays and mutable `TY_REF` params so post-body mutations persist in `ctx.binds`!
    let smt_after_params = smt.len;
    pi = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pt = g_tc_vars[pv as i64].type_id;
        if vsmt_is_supported_slice(pt) {
            let aoff = ctx.tmp_buf.len;
            ctx.tmp_buf.append("p_");
            sh_append_i64(ctx.tmp_buf, pi);
            ctx.tmp_buf.append("_arr");
            ctx.binds.push(VsmtBind { vid: VSMT_SYN_SLICE_BASE | pi, off: aoff, len: ctx.tmp_buf.len - aoff });
            let _, et_p, fsz_p = vn_is_array_like(pt);
            let ok_fs_p2, fs_p_id2 = vn_is_flat_scalar_struct(et_p);
            if ok_fs_p2 {
                let st_p2 = g_ast_structs[fs_p_id2 as i64];
                var fp_p2: u32 = 0; var fi_p2: u32 = 0;
                while fi_p2 < st_p2.fields_len && fp_p2 < 8 {
                    if !g_ast_fields[(st_p2.fields_off + fi_p2) as i64].is_pad {
                        let faoff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("p_");
                        sh_append_i64(ctx.tmp_buf, pi);
                        ctx.tmp_buf.append("_f");
                        sh_append_i64(ctx.tmp_buf, fp_p2);
                        ctx.tmp_buf.append("_arr");
                        ctx.binds.push(VsmtBind { vid: vsmt_soa_vid(pi, fp_p2), off: faoff, len: ctx.tmp_buf.len - faoff });
                        fp_p2 += 1;
                    }
                    fi_p2 += 1;
                }
            }
            if fsz_p <= -2 {
                let loff = ctx.tmp_buf.len;
                ctx.tmp_buf.append("p_");
                sh_append_i64(ctx.tmp_buf, pi);
                ctx.tmp_buf.append("_len");
                ctx.binds.push(VsmtBind { vid: VSMT_SYN_LEN_BASE | pi, off: loff, len: ctx.tmp_buf.len - loff });
            }
        } else if pt != NO_ID && pt < g_ast_types.len && g_ast_types[pt as i64].kind == TY_REF {
            if pi < ctx.param_svals.len && ctx.param_svals[pi as i64] >= 0 {
                ctx.binds.push(VsmtBind { vid: pv, off: -(ctx.param_svals[pi as i64] as i64 + 1), len: 0 });
            } else {
                let poff = ctx.tmp_buf.len;
                ctx.tmp_buf.append("p_");
                sh_append_i64(ctx.tmp_buf, pi);
                ctx.binds.push(VsmtBind { vid: pv, off: poff, len: ctx.tmp_buf.len - poff });
            }
        }
        pi += 1;
    }

    // S-019: Fail closed if any mutated reference/slice/array param can alias another param without `requires distinct`.
    let alias_mbase = ctx.mod_scratch.len;
    ctx.in_spec = false;
    vsmt_collect_mods(ctx, sp.body, alias_mbase);
    ctx.in_spec = true;
    if !vn_check_param_aliasing(fn_id, sp_id, ctx.mod_scratch[alias_mbase..ctx.mod_scratch.len], VSMT_SYN_SLICE_BASE, detail_out) {
        ctx.mod_scratch.pop_n(ctx.mod_scratch.len - alias_mbase);
        return VSMT_UNKNOWN;
    }
    ctx.mod_scratch.pop_n(ctx.mod_scratch.len - alias_mbase);

    // Assert all `requires` clauses as preconditions.
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let rc = g_ast_contracts[(f.contracts_off + ci) as i64];
        if !rc.is_ensures {
            let ok_r, ro, rl = vsmt_expr(ctx, rc.expr);
            if !ok_r {
                detail_out.append("cannot translate requires clause: ");
                detail_out.append(ctx.fail_why[..]);
                return VSMT_UNKNOWN;
            }
            smt.append("(assert ");
            smt.append(ctx.tmp_buf[ro..(ro + rl)]);
            smt.append(")\n");
        }
        ci += 1;
    }

    // Translate function-level `decreases` entry measure (must be >= 0 on entry for well-founded recursion).
    if f.decreases != NO_ID {
        let ok_d0, d0o, d0l = vsmt_expr(ctx, f.decreases);
        if !ok_d0 {
            detail_out.append("cannot translate decreases clause: ");
            detail_out.append(ctx.fail_why[..]);
            return VSMT_UNKNOWN;
        }
        ctx.fn_dec_eo = d0o;
        ctx.fn_dec_el = d0l;
        let ge_off = ctx.tmp_buf.len;
        ctx.tmp_buf.append("(>= ");
        vsmt_append_slice(ctx.tmp_buf, d0o, d0l);
        ctx.tmp_buf.append(" 0)");
        vsmt_add_loop_vc(ctx, 0, 0, ge_off, ctx.tmp_buf.len - ge_off);
    }

    // Translate function body into a single SMT return term + path-sensitive overflow/bounds checks.
    ctx.in_spec = false;
    let ok_b, has_b, bo, bl = vsmt_block_value(ctx, sp.body, 0);
    if !ok_b || !ctx.ok || (has_ret && !has_b) {
        detail_out.append(if ctx.fail_why.len > 0 { ctx.fail_why[..] } else { "cannot translate function body to SMT-LIB2" });
        return VSMT_UNKNOWN;
    }

    // Fold top-level modular call / assert / bitwise scope assumptions into `ctx.exit_buf`.
    var sa_i: i64 = 0;
    while sa_i < ctx.scope_assumps.len {
        let sb = ctx.scope_assumps[sa_i];
        ctx.exit_buf.append("(assert ");
        ctx.exit_buf.append(ctx.tmp_buf[sb.off..(sb.off + sb.len)]);
        ctx.exit_buf.append(")\n");
        sa_i += 1;
    }

    // Re-check struct invariants on post-body values of mutable `TY_REF` struct parameters.
    var rpi: u32 = 0;
    while rpi < sp.params_len {
        let rpv = g_tc_var_ids[(sp.params_off + rpi) as i64];
        let raw_rpt = g_tc_vars[rpv as i64].type_id;
        if raw_rpt != NO_ID && raw_rpt < g_ast_types.len && g_ast_types[raw_rpt as i64].kind == TY_REF {
            let rpt = vn_unwrap_ref(raw_rpt);
            let ok_rst_p, rst_p_id = vn_is_scalar_struct(rpt);
            if ok_rst_p {
                let ok_ps, post_so, _ = vsmt_lookup_var(ctx, rpv);
                if ok_ps && post_so < 0 {
                    if !vsmt_emit_struct_invs(ctx, rst_p_id, post_so, 1) {
                        detail_out.append("cannot verify post-state struct invariant: ");
                        detail_out.append(ctx.fail_why[..]);
                        return VSMT_UNKNOWN;
                    }
                }
            }
        }
        rpi += 1;
    }

    // Translate target `ensures` clause into a parameterized postcondition predicate `k_post`.
    let is_direct_comp = is_opt_ret || is_tuple_ret || is_adt_ret || rtk == TY_SPEC_SEQ || rtk == TY_SPEC_MAP ||
                         (is_st_ret && vn_struct_has_nested(ret_st_id));
    let is_comp_ret = is_st_ret || is_adt_ret || is_direct_comp;
    var res_sv_idx: i64 = -1;
    if has_ret && is_direct_comp {
        ctx.res_o = bo;
        ctx.res_l = bl;
    } else if has_ret && is_st_ret {
        let rst = g_ast_structs[ret_st_id as i64];
        let rf_off = ctx.sval_foff.len as u32;
        var rf_len: u32 = 0;
        var rfi:    u32 = 0;
        while rfi < rst.fields_len {
            let fl = g_ast_fields[(rst.fields_off + rfi) as i64];
            if !fl.is_pad {
                let noff = ctx.tmp_buf.len;
                ctx.tmp_buf.append("k_result_f_");
                sh_append_i64(ctx.tmp_buf, rf_len);
                ctx.sval_foff.push(noff);
                ctx.sval_flen.push(ctx.tmp_buf.len - noff);
                rf_len += 1;
            }
            rfi += 1;
        }
        res_sv_idx = ctx.svals.len;
        ctx.svals.push(VnStructVal { st_id: ret_st_id, f_off: rf_off, f_len: rf_len });
        ctx.res_o = -(res_sv_idx + 1);
        ctx.res_l = 0;
    } else if has_ret && is_adt_ret {
        let ren = g_ast_enums[ret_en_id as i64];
        let rf_off = ctx.sval_foff.len as u32;
        let toff = ctx.tmp_buf.len;
        ctx.tmp_buf.append("k_result_f_0");
        ctx.sval_foff.push(toff);
        ctx.sval_flen.push(ctx.tmp_buf.len - toff);
        var rf_len: u32 = 1;
        var vi:     u32 = 0;
        while vi < ren.vars_len {
            let vd = g_ast_variants[(ren.vars_off + vi) as i64];
            if vd.has_payload {
                var fi: u32 = 0;
                while fi < vd.fields_len {
                    let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                    if !fl.is_pad {
                        let noff = ctx.tmp_buf.len;
                        ctx.tmp_buf.append("k_result_f_");
                        sh_append_i64(ctx.tmp_buf, rf_len);
                        ctx.sval_foff.push(noff);
                        ctx.sval_flen.push(ctx.tmp_buf.len - noff);
                        rf_len += 1;
                    }
                    fi += 1;
                }
            }
            vi += 1;
        }
        res_sv_idx = ctx.svals.len;
        ctx.svals.push(VnStructVal { st_id: VN_ADT_TAG_BASE | ret_en_id, f_off: rf_off, f_len: rf_len });
        ctx.res_o = -(res_sv_idx + 1);
        ctx.res_l = 0;
    }
    ctx.in_spec = true;
    let sa_pre_ens = ctx.scope_assumps.len;
    let saved_lvc_o = ctx.loop_vc_buf.len;
    let ok_e, eo, el = vsmt_expr(ctx, c.expr);
    if !ok_e {
        detail_out.append("cannot translate ensures clause: ");
        detail_out.append(ctx.fail_why[..]);
        return VSMT_UNKNOWN;
    }
    let sa_post_ens = ctx.scope_assumps.len;
    let ens_lvc_end = ctx.loop_vc_buf.len;
    ctx.has_loop_vc = saved_lvc_o > 0;

    // Insert lazy unsigned BV parameter shadows right after parameter bounds so requires/witness/mutant/proof all share them.
    if ctx.bv_decls_buf.len > 0 {
        var smt_with_bv: u8[>..] = [];
        smt_with_bv.append(smt[0..smt_after_params]);
        smt_with_bv.append(ctx.bv_decls_buf[..]);
        smt_with_bv.append(smt[smt_after_params..smt.len]);
        smt.clear();
        smt.append(smt_with_bv[..]);
    }
    ctx.bv_shadow_locked = true;

    // Phase 1: Witness / Vacuity check (contradictory `requires` must fail closed!).
    smt.append("(echo \"K_WITNESS\")\n(push 1)\n(check-sat)\n(pop 1)\n");

    // Declare fresh loop / call symbolic variables (after K_WITNESS so witness tests params only).
    if ctx.decls_buf.len > 0 {
        smt.append(ctx.decls_buf[..]);
    }

    // Define `k_post` AFTER `decls_buf` so postconditions referencing post-loop slice versions typecheck!
    if has_ret && is_direct_comp {
        smt.append("(define-fun k_post () Bool ");
    } else if has_ret && is_st_ret {
        let rst = g_ast_structs[ret_st_id as i64];
        smt.append("(define-fun k_post (");
        var rfi:  u32 = 0;
        var fpos: u32 = 0;
        while rfi < rst.fields_len {
            let fl = g_ast_fields[(rst.fields_off + rfi) as i64];
            if !fl.is_pad {
                if fpos > 0 { smt.push(' '); }
                smt.append("(k_result_f_");
                sh_append_i64(smt, fpos);
                let rfk = g_ast_types[fl.type_id as i64].kind;
                smt.append(if rfk == TY_BOOL { " Bool)" } else if rfk == TY_FLT { " Real)" } else { " Int)" });
                fpos += 1;
            }
            rfi += 1;
        }
        smt.append(") Bool ");
    } else if has_ret && is_adt_ret {
        let ren = g_ast_enums[ret_en_id as i64];
        smt.append("(define-fun k_post ((k_result_f_0 Int)");
        var fpos: u32 = 1;
        var vi:   u32 = 0;
        while vi < ren.vars_len {
            let vd = g_ast_variants[(ren.vars_off + vi) as i64];
            if vd.has_payload {
                var fi: u32 = 0;
                while fi < vd.fields_len {
                    let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                    if !fl.is_pad {
                        smt.append(" (k_result_f_");
                        sh_append_i64(smt, fpos);
                        let rfk = g_ast_types[fl.type_id as i64].kind;
                        smt.append(if rfk == TY_BOOL { " Bool)" } else if rfk == TY_FLT { " Real)" } else { " Int)" });
                        fpos += 1;
                    }
                    fi += 1;
                }
            }
            vi += 1;
        }
        smt.append(") Bool ");
    } else if has_ret {
        smt.append("(define-fun k_post ((k_result ");
        smt.append(if rtk == TY_BOOL { "Bool" } else if rtk == TY_FLT { "Real" } else { "Int" });
        smt.append(")) Bool ");
    } else {
        smt.append("(define-fun k_post () Bool ");
    }
    smt.append(ctx.tmp_buf[eo..(eo + el)]);
    smt.append(")\n");

    // Phase 1b: Independent Loop Hoare VCs (Base + Preservation + Termination + Body Safety + Early Returns).
    if ctx.has_loop_vc {
        smt.append("(echo \"K_LOOP\")\n(push 1)\n(assert (or");
        smt.append(ctx.loop_vc_buf[0..saved_lvc_o]);
        smt.append("))\n(check-sat)\n(pop 1)\n");
    }

    // Phase 2: Planted-mutant `able-to-fail` check (tautological `ensures` must fail closed!).
    if !opts.no_mutant {
        let ens_has_res = has_ret && vn_ast_mentions_result(c.expr);
        smt.append("(echo \"K_MUTANT\")\n(push 1)\n");
        if ens_has_res && is_direct_comp && bo < 0 {
            if ctx.exit_buf.len > 0 { smt.append(ctx.exit_buf[..]); }
            let dmark_m = ctx.decls_buf.len;
            var ok_mm = false; var mmo: i64 = 0; var mml: i64 = 0;
            if is_tuple_ret { ok_mm, mmo, mml = vsmt_mk_fresh_tuple_ret(ctx, fn_id, sp_id, sp.rets_len); }
            else { ok_mm, mmo, mml = vsmt_mk_fresh_ty(ctx, rt); }
            if ok_mm {
                if ctx.decls_buf.len > dmark_m {
                    smt.append(ctx.decls_buf[dmark_m..ctx.decls_buf.len]);
                    ctx.decls_buf.pop_n(ctx.decls_buf.len - dmark_m);
                }
                let ok_neq, neqo, neql = vsmt_mk_struct_eq(ctx, mmo, bo, true);
                if ok_neq {
                    smt.append("(assert ");
                    smt.append(ctx.tmp_buf[neqo..(neqo + neql)]);
                    smt.append(")\n");
                }
                let saved_ro = ctx.res_o; let saved_rl = ctx.res_l;
                ctx.res_o = mmo; ctx.res_l = mml;
                ctx.in_spec = true;
                let ok_em, emo, eml = vsmt_expr(ctx, c.expr);
                ctx.res_o = saved_ro; ctx.res_l = saved_rl;
                if ok_em {
                    smt.append("(assert (not ");
                    smt.append(ctx.tmp_buf[emo..(emo + eml)]);
                    smt.append("))\n");
                } else {
                    smt.append("(assert true)\n");
                }
            } else {
                smt.append("(assert true)\n");
            }
            smt.append("(check-sat)\n(pop 1)\n");
        } else if ens_has_res && is_st_ret && bo < 0 {
            if ctx.exit_buf.len > 0 { smt.append(ctx.exit_buf[..]); }
            let rst = g_ast_structs[ret_st_id as i64];
            let bsv = ctx.svals[((-bo) - 1) as i64];
            var fpos: u32 = 0;
            var rfi:  u32 = 0;
            while rfi < rst.fields_len {
                let fl = g_ast_fields[(rst.fields_off + rfi) as i64];
                if !fl.is_pad {
                    let ft = g_ast_types[fl.type_id as i64];
                    smt.append("(declare-const k_mut_f_");
                    sh_append_i64(smt, fpos);
                    smt.append(if ft.kind == TY_BOOL { " Bool)\n" } else if ft.kind == TY_FLT { " Real)\n" } else { " Int)\n" });
                    if ft.kind == TY_INT {
                        let rlo = vsmt_int_lo_str(ft.storage);
                        let rhi = vsmt_int_hi_str(ft.storage);
                        if rlo.len > 0 && rhi.len > 0 {
                            smt.append("(assert (and (<= ");
                            smt.append(rlo);
                            smt.append(" k_mut_f_");
                            sh_append_i64(smt, fpos);
                            smt.append(") (<= k_mut_f_");
                            sh_append_i64(smt, fpos);
                            smt.push(' ');
                            smt.append(rhi);
                            smt.append(")))\n");
                        }
                    } else if ft.kind == TY_ENUM {
                        let ok_fen, fen_id = vn_is_fieldless_enum(fl.type_id);
                        if ok_fen {
                            let fen = g_ast_enums[fen_id as i64];
                            smt.append("(assert (and (<= 0 k_mut_f_");
                            sh_append_i64(smt, fpos);
                            smt.append(") (<= k_mut_f_");
                            sh_append_i64(smt, fpos);
                            smt.push(' ');
                            sh_append_i64(smt, (fen.vars_len as i64) - 1);
                            smt.append(")))\n");
                        }
                    }
                    fpos += 1;
                }
                rfi += 1;
            }
            smt.append("(assert (or");
            var mfi: u32 = 0;
            while mfi < bsv.f_len {
                let bfo = ctx.sval_foff[(bsv.f_off + mfi) as i64];
                let bfl = ctx.sval_flen[(bsv.f_off + mfi) as i64];
                smt.append(" (not (= k_mut_f_");
                sh_append_i64(smt, mfi);
                smt.push(' ');
                smt.append(ctx.tmp_buf[bfo..(bfo + bfl)]);
                smt.append("))");
                mfi += 1;
            }
            smt.append("))\n(assert (not (k_post");
            mfi = 0;
            while mfi < bsv.f_len {
                smt.append(" k_mut_f_");
                sh_append_i64(smt, mfi);
                mfi += 1;
            }
            smt.append(")))\n(check-sat)\n(pop 1)\n");
        } else if ens_has_res && is_adt_ret && bo < 0 {
            if ctx.exit_buf.len > 0 { smt.append(ctx.exit_buf[..]); }
            let ren = g_ast_enums[ret_en_id as i64];
            let bsv = ctx.svals[((-bo) - 1) as i64];
            smt.append("(declare-const k_mut_f_0 Int)\n(assert (and (<= 0 k_mut_f_0) (<= k_mut_f_0 ");
            sh_append_i64(smt, (ren.vars_len as i64) - 1);
            smt.append(")))\n");
            var fpos: u32 = 1;
            var vi:   u32 = 0;
            while vi < ren.vars_len {
                let vd = g_ast_variants[(ren.vars_off + vi) as i64];
                if vd.has_payload {
                    var fi: u32 = 0;
                    while fi < vd.fields_len {
                        let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                        if !fl.is_pad {
                            let ft = g_ast_types[fl.type_id as i64];
                            smt.append("(declare-const k_mut_f_");
                            sh_append_i64(smt, fpos);
                            smt.append(if ft.kind == TY_BOOL { " Bool)\n" } else if ft.kind == TY_FLT { " Real)\n" } else { " Int)\n" });
                            if ft.kind == TY_INT {
                                let rlo = vsmt_int_lo_str(ft.storage);
                                let rhi = vsmt_int_hi_str(ft.storage);
                                if rlo.len > 0 && rhi.len > 0 {
                                    smt.append("(assert (and (<= ");
                                    smt.append(rlo);
                                    smt.append(" k_mut_f_");
                                    sh_append_i64(smt, fpos);
                                    smt.append(") (<= k_mut_f_");
                                    sh_append_i64(smt, fpos);
                                    smt.push(' ');
                                    smt.append(rhi);
                                    smt.append(")))\n");
                                }
                            }
                            fpos += 1;
                        }
                        fi += 1;
                    }
                }
                vi += 1;
            }
            smt.append("(assert (or");
            var mfi: u32 = 0;
            while mfi < bsv.f_len {
                let bfo = ctx.sval_foff[(bsv.f_off + mfi) as i64];
                let bfl = ctx.sval_flen[(bsv.f_off + mfi) as i64];
                smt.append(" (not (= k_mut_f_");
                sh_append_i64(smt, mfi);
                smt.push(' ');
                smt.append(ctx.tmp_buf[bfo..(bfo + bfl)]);
                smt.append("))");
                mfi += 1;
            }
            smt.append("))\n(assert (not (k_post");
            mfi = 0;
            while mfi < bsv.f_len {
                smt.append(" k_mut_f_");
                sh_append_i64(smt, mfi);
                mfi += 1;
            }
            smt.append(")))\n(check-sat)\n(pop 1)\n");
        } else if ens_has_res {
            if ctx.exit_buf.len > 0 { smt.append(ctx.exit_buf[..]); }
            smt.append("(declare-const k_mut ");
            smt.append(if rtk == TY_BOOL { "Bool)\n" } else if rtk == TY_FLT { "Real)\n" } else { "Int)\n" });
            if rtk == TY_INT {
                let rlo = vsmt_int_lo_str(g_ast_types[rt as i64].storage);
                let rhi = vsmt_int_hi_str(g_ast_types[rt as i64].storage);
                if rlo.len > 0 && rhi.len > 0 {
                    smt.append("(assert (and (<= ");
                    smt.append(rlo);
                    smt.append(" k_mut) (<= k_mut ");
                    smt.append(rhi);
                    smt.append(")))\n");
                }
            } else if is_en_ret {
                let ren = g_ast_enums[ret_en_id as i64];
                smt.append("(assert (and (<= 0 k_mut) (<= k_mut ");
                sh_append_i64(smt, (ren.vars_len as i64) - 1);
                smt.append(")))\n");
            }
            smt.append("(assert (not (= k_mut ");
            smt.append(ctx.tmp_buf[bo..(bo + bl)]);
            smt.append(")))\n(assert (not (k_post k_mut)))\n(check-sat)\n(pop 1)\n");
        } else {
            var has_mut_out = false;
            var bi_chk: i64 = 0;
            while bi_chk < ctx.binds.len {
                if (ctx.binds[bi_chk].vid & 0xF0000000) == VSMT_SYN_SLICE_BASE ||
                   (ctx.binds[bi_chk].vid & 0xF0000000) == VSMT_SYN_SOA_BASE ||
                   (ctx.binds[bi_chk].vid & 0xF0000000) == VSMT_SYN_LEN_BASE {
                    has_mut_out = true;
                    break;
                }
                if ctx.binds[bi_chk].vid < g_tc_vars.len &&
                   g_ast_types[g_tc_vars[ctx.binds[bi_chk].vid as i64].type_id as i64].kind == TY_REF {
                    has_mut_out = true;
                    break;
                }
                bi_chk += 1;
            }
            if (f.flags2 & FNF2_PROOF) != 0 && !has_mut_out {
                if vn_is_syntactic_tautology(c.expr) {
                    smt.append("(assert false)\n");
                } else {
                    smt.append("(assert true)\n");
                }
                smt.append("(check-sat)\n(pop 1)\n");
            } else {
                // Void function mutant: replace all modified slice & mutable `TY_REF` params with fresh unconstrained values!
                var bi_m: i64 = 0;
                while bi_m < ctx.binds.len {
                    if (ctx.binds[bi_m].vid & 0xF0000000) == VSMT_SYN_SLICE_BASE {
                        let spi_m = (ctx.binds[bi_m].vid & 0x0FFFFFFF) as i64;
                        if spi_m < sp.params_len {
                            let et_m = vsmt_slice_elem_ty(ctx, spi_m);
                            let etk_m = if et_m != NO_ID && et_m < g_ast_types.len { g_ast_types[et_m as i64].kind } else { TY_INT };
                            smt.append("(declare-const k_mut_arr_");
                            sh_append_i64(smt, spi_m);
                            smt.append(if etk_m == TY_BOOL { " (Array Int Bool))\n" } else { " (Array Int Int))\n" });
                            let moff = ctx.tmp_buf.len;
                            ctx.tmp_buf.append("k_mut_arr_");
                            sh_append_i64(ctx.tmp_buf, spi_m);
                            ctx.binds[bi_m].off = moff;
                            ctx.binds[bi_m].len = ctx.tmp_buf.len - moff;
                        }
                    } else if (ctx.binds[bi_m].vid & 0xF0000000) == VSMT_SYN_SOA_BASE {
                        let key_m = ctx.binds[bi_m].vid & 0x0FFFFFFF;
                        let spi_m = (key_m >> 4) as i64;
                        let fp_m = key_m & 15;
                        if spi_m < sp.params_len {
                            let dmark_s = ctx.decls_buf.len;
                            let ok_sm, smo, sml = vsmt_mk_fresh_lv(ctx, ctx.binds[bi_m].vid);
                            if ok_sm {
                                if ctx.decls_buf.len > dmark_s {
                                    smt.append(ctx.decls_buf[dmark_s..ctx.decls_buf.len]);
                                    ctx.decls_buf.pop_n(ctx.decls_buf.len - dmark_s);
                                }
                                ctx.binds[bi_m].off = smo;
                                ctx.binds[bi_m].len = sml;
                            }
                        }
                    } else if (ctx.binds[bi_m].vid & 0xF0000000) == VSMT_SYN_LEN_BASE {
                        let spi_m = (ctx.binds[bi_m].vid & 0x0FFFFFFF) as i64;
                        if spi_m < sp.params_len {
                            let cap_m = vsmt_slice_cap(ctx, spi_m);
                            smt.append("(declare-const k_mut_len_");
                            sh_append_i64(smt, spi_m);
                            smt.append(" Int)\n(assert (and (<= 0 k_mut_len_");
                            sh_append_i64(smt, spi_m);
                            smt.append(") (<= k_mut_len_");
                            sh_append_i64(smt, spi_m);
                            smt.push(' ');
                            sh_append_i64(smt, if cap_m > 0 { cap_m } else { 9223372036854775807 });
                            smt.append(")))\n");
                            let moff = ctx.tmp_buf.len;
                            ctx.tmp_buf.append("k_mut_len_");
                            sh_append_i64(ctx.tmp_buf, spi_m);
                            ctx.binds[bi_m].off = moff;
                            ctx.binds[bi_m].len = ctx.tmp_buf.len - moff;
                        }
                    } else {
                        var mpi: u32 = 0;
                        while mpi < sp.params_len {
                            let mpv = g_tc_var_ids[(sp.params_off + mpi) as i64];
                            if mpv == ctx.binds[bi_m].vid {
                                let mraw = g_tc_vars[mpv as i64].type_id;
                                if mraw != NO_ID && mraw < g_ast_types.len && g_ast_types[mraw as i64].kind == TY_REF {
                                    let dmark = ctx.decls_buf.len;
                                    let ok_mf, mfo, mfl = vsmt_mk_fresh_ty(ctx, mraw);
                                    if ok_mf {
                                        if ctx.decls_buf.len > dmark {
                                            smt.append(ctx.decls_buf[dmark..ctx.decls_buf.len]);
                                            ctx.decls_buf.pop_n(ctx.decls_buf.len - dmark);
                                        }
                                        ctx.binds[bi_m].off = mfo;
                                        ctx.binds[bi_m].len = mfl;
                                    }
                                }
                                break;
                            }
                            mpi += 1;
                        }
                    }
                    bi_m += 1;
                }
                ctx.in_spec = true;
                let ok_em, emo, eml = vsmt_expr(ctx, c.expr);
                if ok_em {
                    smt.append("(assert (not ");
                    smt.append(ctx.tmp_buf[emo..(emo + eml)]);
                    smt.append("))\n");
                } else {
                    smt.append("(assert true)\n");
                }
                smt.append("(check-sat)\n(pop 1)\n");
            }
        }
    }

    // Phase 3: Verification condition (overflow/bounds + postcondition). `get-value` runs last.
    smt.append("(echo \"K_PROOF\")\n(push 1)\n");
    if ctx.exit_buf.len > 0 { smt.append(ctx.exit_buf[..]); }
    var kpost_call: u8[>..] = [];
    if has_ret && is_direct_comp {
        kpost_call.append("k_post");
    } else if has_ret && is_st_ret && bo < 0 {
        let rst = g_ast_structs[ret_st_id as i64];
        let bsv = ctx.svals[((-bo) - 1) as i64];
        kpost_call.append("(k_post");
        var fpos: u32 = 0;
        var rfi:  u32 = 0;
        while rfi < rst.fields_len {
            let fl = g_ast_fields[(rst.fields_off + rfi) as i64];
            if !fl.is_pad && fpos < bsv.f_len {
                let ft = g_ast_types[fl.type_id as i64];
                let bfo = ctx.sval_foff[(bsv.f_off + fpos) as i64];
                let bfl = ctx.sval_flen[(bsv.f_off + fpos) as i64];
                smt.append("(declare-const k_result_f_");
                sh_append_i64(smt, fpos);
                smt.append(if ft.kind == TY_BOOL { " Bool)\n" } else if ft.kind == TY_FLT { " Real)\n" } else { " Int)\n" });
                smt.append("(assert (= k_result_f_");
                sh_append_i64(smt, fpos);
                smt.push(' ');
                smt.append(ctx.tmp_buf[bfo..(bfo + bfl)]);
                smt.append("))\n");
                kpost_call.append(" k_result_f_");
                sh_append_i64(kpost_call, fpos);
                fpos += 1;
            }
            rfi += 1;
        }
        kpost_call.push(')');
    } else if has_ret && is_adt_ret && bo < 0 {
        let ren = g_ast_enums[ret_en_id as i64];
        let bsv = ctx.svals[((-bo) - 1) as i64];
        kpost_call.append("(k_post k_result_f_0");
        let tfo = ctx.sval_foff[bsv.f_off as i64];
        let tfl = ctx.sval_flen[bsv.f_off as i64];
        smt.append("(declare-const k_result_f_0 Int)\n(assert (= k_result_f_0 ");
        smt.append(ctx.tmp_buf[tfo..(tfo + tfl)]);
        smt.append("))\n");
        var fpos: u32 = 1;
        var vi:   u32 = 0;
        while vi < ren.vars_len {
            let vd = g_ast_variants[(ren.vars_off + vi) as i64];
            if vd.has_payload {
                var fi: u32 = 0;
                while fi < vd.fields_len {
                    let fl = g_ast_fields[(vd.fields_off + fi) as i64];
                    if !fl.is_pad && fpos < bsv.f_len {
                        let ft = g_ast_types[fl.type_id as i64];
                        let bfo = ctx.sval_foff[(bsv.f_off + fpos) as i64];
                        let bfl = ctx.sval_flen[(bsv.f_off + fpos) as i64];
                        smt.append("(declare-const k_result_f_");
                        sh_append_i64(smt, fpos);
                        smt.append(if ft.kind == TY_BOOL { " Bool)\n" } else if ft.kind == TY_FLT { " Real)\n" } else { " Int)\n" });
                        smt.append("(assert (= k_result_f_");
                        sh_append_i64(smt, fpos);
                        smt.push(' ');
                        smt.append(ctx.tmp_buf[bfo..(bfo + bfl)]);
                        smt.append("))\n");
                        kpost_call.append(" k_result_f_");
                        sh_append_i64(kpost_call, fpos);
                        fpos += 1;
                    }
                    fi += 1;
                }
            }
            vi += 1;
        }
        kpost_call.push(')');
    } else if has_ret {
        smt.append("(declare-const k_result ");
        smt.append(if rtk == TY_BOOL { "Bool)\n" } else if rtk == TY_FLT { "Real)\n" } else { "Int)\n" });
        smt.append("(assert (= k_result ");
        smt.append(ctx.tmp_buf[bo..(bo + bl)]);
        smt.append("))\n");
        // Instantiate the same predicate as the mutant without translating
        // it twice (which would allocate unrelated fresh terms and facts).
        kpost_call.append("(k_post ");
        kpost_call.append(ctx.tmp_buf[bo..(bo + bl)]);
        kpost_call.push(')');
    } else {
        kpost_call.append("k_post");
    }
    var sa_e: i64 = sa_pre_ens;
    while sa_e < sa_post_ens {
        let sb = ctx.scope_assumps[sa_e];
        smt.append("(assert ");
        smt.append(ctx.tmp_buf[sb.off..(sb.off + sb.len)]);
        smt.append(")\n");
        sa_e += 1;
    }
    let has_ens_lvc = ens_lvc_end > saved_lvc_o;
    if ctx.has_ovf || has_ens_lvc {
        smt.append("(assert (or");
        if ctx.has_ovf {
            smt.append(" (not (and ");
            smt.append(ctx.ovf_buf[..]);
            smt.append("))");
        }
        if has_ens_lvc {
            smt.append(ctx.loop_vc_buf[saved_lvc_o..ens_lvc_end]);
        }
        smt.append(" (not ");
        smt.append(kpost_call[..]);
        smt.append(")))\n");
    } else {
        smt.append("(assert (not ");
        smt.append(kpost_call[..]);
        smt.append("))\n");
    }
    smt.append("(check-sat)\n(get-value (");
    var gv_cnt: i64 = 0;
    pi = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let u_pt = vn_unwrap_ref(g_tc_vars[pv as i64].type_id);
        let ptk = g_ast_types[u_pt as i64].kind;
        if pi < ctx.param_svals.len && ctx.param_svals[pi as i64] >= 0 {
            vsmt_append_sval_getvals(ctx, smt, ctx.param_svals[pi as i64], gv_cnt);
        } else if ptk == TY_INT || ptk == TY_BOOL || ptk == TY_ENUM || ptk == TY_FLT {
            if gv_cnt > 0 { smt.push(' '); }
            smt.append("p_");
            sh_append_i64(smt, pi);
            gv_cnt += 1;
        } else if vsmt_is_supported_slice(u_pt) {
            if gv_cnt > 0 { smt.push(' '); }
            smt.append("p_");
            sh_append_i64(smt, pi);
            smt.append("_len");
            gv_cnt += 1;
        }
        pi += 1;
    }
    if has_ret && !is_comp_ret {
        if gv_cnt > 0 { smt.push(' '); }
        smt.append("k_result");
    } else if gv_cnt == 0 {
        smt.append("true");
    }
    smt.append("))\n(pop 1)\n");

    // Check SHA-256 proof cache first.
    if g_vsmt_active_emit_smt2.len > 0 {
        let _ = fs_write_making_dirs(g_vsmt_active_emit_smt2[..], smt[..]);
        if solver_path.len == 0 {
            return VSMT_UNKNOWN;
        }
    }
    var cache_file: u8[>..] = [];
    let can_cache = !opts.no_cache && vsmt_cache_path(solver_path, opts.timeout_ms, smt[..], cache_file);
    if can_cache && file_exists(cache_file[..]) {
        var cbuf: u8[>..] = [];
        if fs_read_source(cache_file[..], cbuf) && cbuf.len > 68 && cbuf[64] == '\n' {
            var digest: u8[>..] = [];
            sh_sha256_hex(cbuf[65..], digest);
            if sh_bytes_eq(digest[..], cbuf[..64]) && sh_starts_with(cbuf[65..], "OK\n") {
                detail_out.append(cbuf[68..cbuf.len]);
                detail_out.append(" (cached)");
                was_cached = true;
                return VSMT_SMT_VERIFIED;
            }
        }
    }

    // Write temporary SMT-LIB2 file and invoke solver.
    var tdir: u8[>..] = [];
    if !fs_make_temp_dir("k_verify_", tdir) {
        detail_out.append("cannot create temporary directory for SMT-LIB2 file");
        return VSMT_UNKNOWN;
    }
    defer fs_remove_all(tdir[..]);
    var vc_path: u8[>..] = [];
    fs_join_path(tdir[..], "vc.smt2", vc_path);
    if !write_file(vc_path[..], smt[..]) {
        detail_out.append("cannot write temporary SMT-LIB2 file");
        return VSMT_UNKNOWN;
    }

    var t_sec = (opts.timeout_ms + 999) / 1000;
    if t_sec < 1 { t_sec = 1; }
    var tflag: u8[>..] = "-T:";
    sh_append_i64(tflag, t_sec);

    var argv_nul: u8[>..] = [];
    argv_nul.append(solver_path); argv_nul.push(0);
    argv_nul.append(tflag[..]); argv_nul.push(0);
    argv_nul.append("-smt2"); argv_nul.push(0);
    argv_nul.append(vc_path[..]); argv_nul.push(0);

    var z3_out: u8[>..] = [];
    let _, rflags = fs_run_proc_capture(argv_nul[..], opts.timeout_ms + 2000, 65536, z3_out);
    if (rflags & 1) == 0 {
        detail_out.append("failed to spawn SMT solver");
        return VSMT_UNKNOWN;
    }
    if (rflags & 2) != 0 {
        detail_out.append("SMT solver timed out");
        return VSMT_UNKNOWN;
    }

    if vsmt_has_fatal_error(z3_out[..]) {
        detail_out.append("SMT solver reported error");
        return VSMT_UNKNOWN;
    }

    var w_ver: u8[>..] = [];
    let _ = vsmt_parse_section_verdict(z3_out[..], "K_WITNESS", w_ver);
    if sh_bytes_eq(w_ver[..], "unsat") {
        detail_out.append("contradictory requires (vacuous preconditions — witness unsat)");
        return VSMT_VACUOUS;
    }
    if w_ver.len == 0 {
        detail_out.append("SMT solver returned no K_WITNESS verdict");
        return VSMT_UNKNOWN;
    }

    if ctx.has_loop_vc {
        var l_ver: u8[>..] = [];
        let _ = vsmt_parse_section_verdict(z3_out[..], "K_LOOP", l_ver);
        if sh_bytes_eq(l_ver[..], "sat") {
            detail_out.append("loop invariant/termination/safety VC failed (counterexample found by solver)");
            return VSMT_COUNTEREXAMPLE;
        }
        if !sh_bytes_eq(l_ver[..], "unsat") {
            detail_out.append("loop VC returned ");
            if l_ver.len > 0 { detail_out.append(l_ver[..]); } else { detail_out.append("no verdict"); }
            return VSMT_UNKNOWN;
        }
    }

    var p_ver: u8[>..] = [];
    let p_after = vsmt_parse_section_verdict(z3_out[..], "K_PROOF", p_ver);
    if sh_bytes_eq(p_ver[..], "sat") {
        detail_out.append("counterexample: ");
        var first = true;
        var pval: u8[>..] = [];
        var psym: u8[>..] = [];
        var all_scalar = !has_slice_param && !has_struct_param && !is_st_ret;
        pi = 0;
        while pi < f.params_len && pi < sp.params_len {
            let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
            let ptk = g_ast_types[g_tc_vars[pv as i64].type_id as i64].kind;
            psym.clear();
            psym.append("p_");
            sh_append_i64(psym, pi);
            if ptk == TY_SLICE { psym.append("_len"); }
            if vsmt_parse_z3_val(z3_out[..], if p_after >= 0 { p_after } else { 0 }, psym[..], pval) {
                if !first { detail_out.append(", "); }
                detail_out.append(ast_str(g_ast_params[(f.params_off + pi) as i64].name));
                if ptk == TY_SLICE { detail_out.append(".len"); }
                detail_out.append(" = ");
                detail_out.append(pval[..]);
                first = false;
                if all_scalar {
                    cex_args_out.append(pval[..]);
                    cex_args_out.push(0);
                }
            } else {
                all_scalar = false;
            }
            pi += 1;
        }
        if !all_scalar { cex_args_out.clear(); }
        if vsmt_parse_z3_val(z3_out[..], if p_after >= 0 { p_after } else { 0 }, "k_result", pval) {
            if !first { detail_out.append(", "); }
            detail_out.append("result = ");
            detail_out.append(pval[..]);
        }
        return VSMT_COUNTEREXAMPLE;
    }

    if sh_bytes_eq(p_ver[..], "unsat") {
        var mut_note: u8[>..] = [];
        if !opts.no_mutant {
            var m_ver: u8[>..] = [];
            let _ = vsmt_parse_section_verdict(z3_out[..], "K_MUTANT", m_ver);
            if sh_bytes_eq(m_ver[..], "unsat") {
                detail_out.append("tautological/unfalsifiable ensures (planted mutant survived — able-to-fail unsat)");
                return VSMT_WEAK_SPEC;
            }
            if sh_bytes_eq(m_ver[..], "sat") {
                mut_note.append(", mutant caught");
            } else {
                mut_note.append(", mutant inconclusive");
            }
        }
        detail_out.append("proved overflow-free and postcondition valid");
        if sh_bytes_eq(w_ver[..], "sat") { detail_out.append(", witness sat"); }
        detail_out.append(mut_note[..]);
        if can_cache && fs_make_dirs(fs_dir_of(cache_file[..])) {
            var cbody: u8[>..] = "OK\n";
            cbody.append(detail_out[..]);
            var digest: u8[>..] = [];
            sh_sha256_hex(cbody[..], digest);
            var cdata: u8[>..] = [];
            cdata.append(digest[..]);
            cdata.push('\n');
            cdata.append(cbody[..]);
            let _ = write_file_atomic(cache_file[..], cdata[..]);
        }
        return VSMT_SMT_VERIFIED;
    }

    detail_out.append("solver returned ");
    if p_ver.len > 0 { detail_out.append(p_ver[..]); } else { detail_out.append("no verdict"); }
    return VSMT_UNKNOWN;
}

// ============================================================================
// Counterexample -> Executable K Repro Generator & Runtime Replay
// ============================================================================

fn vsmt_k_scalar_ty_str(tid: u32) -> const u8[:] {
    if tid == NO_ID || tid >= g_ast_types.len { return "i64"; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_BOOL { return "bool"; }
    if t.kind == TY_INT {
        if t.storage == IS_I8 { return "i8"; }
        if t.storage == IS_I16 { return "i16"; }
        if t.storage == IS_I32 { return "i32"; }
        if t.storage == IS_I64 { return "i64"; }
        if t.storage == IS_U8 { return "u8"; }
        if t.storage == IS_U16 { return "u16"; }
        if t.storage == IS_U32 { return "u32"; }
        if t.storage == IS_U64 { return "u64"; }
    }
    return "i64";
}

recursive fn vsmt_expr_is_spec_only(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_QUANT { return true; }
    if k == NK_CALL {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let cn = ast_str(g_ast_nodes[n.a as i64].text);
            if sh_bytes_eq(cn, "old") || sh_bytes_eq(cn, "distinct") { return true; }
        }
        let cfid = vsmt_resolve_callee_fn(nid);
        if cfid != NO_ID && (g_ast_fns[cfid as i64].flags & FNF_SPEC) != 0 { return true; }
        let cd = g_ast_calls[n.b as i64];
        var ai: u32 = 0;
        while ai < cd.args_len {
            if vsmt_expr_is_spec_only(g_ast_node_ids[(cd.args_off + ai) as i64]) { return true; }
            ai += 1;
        }
        return false;
    }
    if k == NK_UNARY || k == NK_ASCAST || k == NK_DOT { return vsmt_expr_is_spec_only(n.a); }
    if k == NK_BINARY || k == NK_INDEX { return vsmt_expr_is_spec_only(n.a) || vsmt_expr_is_spec_only(n.b); }
    if k == NK_IFEXPR { return vsmt_expr_is_spec_only(n.a) || vsmt_expr_is_spec_only(n.b) || vsmt_expr_is_spec_only(n.c); }
    return false;
}

fn vsmt_emit_repro_file(dir: const u8[:], src_path: const u8[:], fn_id: u32, sp_id: u32,
                        c: AstContract, cex_vals_nul: const u8[:], out_path: u8[>..]&) -> bool {
    out_path.clear();
    if dir.len == 0 || src_path.len == 0 || cex_vals_nul.len == 0 { return false; }
    var src_buf: u8[>..] = [];
    if !fs_read_source(src_path, src_buf) { return false; }

    let f = g_ast_fns[fn_id as i64];
    let fn_qname = ast_str(f.qname);
    var fname: u8[>..] = "repro_";
    var i:     i64     = 0;
    while i < fn_qname.len {
        let ch = fn_qname[i];
        let is_alnum = (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
                       (ch >= '0' && ch <= '9') || ch == '_';
        fname.push(if is_alnum { ch } else { '_' });
        i += 1;
    }
    fname.append("_L");
    sh_append_i64(fname, c.line);
    fname.append(".k");
    fs_join_path(dir, fname[..], out_path);

    // Neutralize any existing `fn main(` so the repro driver can supply its own `main`.
    var repro: u8[>..] = [];
    var pos:   i64     = 0;
    let main_at = sh_find_sub(src_buf[..], 0, "fn main(");
    if main_at >= 0 {
        repro.append(src_buf[0..main_at]);
        repro.append("fn __k_orig_main_repro(");
        pos = main_at + 8;
    }
    repro.append(src_buf[pos..src_buf.len]);
    repro.append("\n// Auto-generated counterexample repro by `k verify --emit-repro`\n");
    repro.append("fn main() {\n");
    var vpos: i64 = 0;
    var pi:   u32 = 0;
    while pi < f.params_len && vpos < cex_vals_nul.len {
        let zend = sh_find_byte(cex_vals_nul, vpos, 0);
        if zend < 0 { break; }
        let p = g_ast_params[(f.params_off + pi) as i64];
        let pt = vsmt_param_type_id(fn_id, sp_id, pi);
        repro.append("    let ");
        repro.append(ast_str(p.name));
        repro.append(": ");
        repro.append(vsmt_k_scalar_ty_str(pt));
        repro.append(" = ");
        repro.append(cex_vals_nul[vpos..zend]);
        repro.append(";\n");
        vpos = zend + 1;
        pi += 1;
    }
    repro.append("    let result = ");
    repro.append(fn_qname);
    repro.push('(');
    pi = 0;
    while pi < f.params_len {
        if pi > 0 { repro.append(", "); }
        repro.append(ast_str(g_ast_params[(f.params_off + pi) as i64].name));
        pi += 1;
    }
    repro.append(");\n");
    if !vsmt_expr_is_spec_only(c.expr) {
        repro.append("    assert(");
        bce_expr_text_into(repro, c.expr);
        repro.append(");\n");
    } else {
        repro.append("    let _ = result;\n");
    }
    repro.append("}\n");
    return fs_write_making_dirs(out_path[..], repro[..]);
}

fn vsmt_replay_repro(exe_path: const u8[:], repro_path: const u8[:]) -> i8 {
    if exe_path.len == 0 || repro_path.len == 0 { return 0; }
    var argv_nul: u8[>..] = [];
    argv_nul.append(exe_path); argv_nul.push(0);
    argv_nul.append("run"); argv_nul.push(0);
    argv_nul.append("--no-bce"); argv_nul.push(0);
    argv_nul.append(repro_path); argv_nul.push(0);
    var out: u8[>..] = [];
    let rc, rflags = fs_run_proc_capture(argv_nul[..], 15000, 16384, out);
    if (rflags & 1) == 0 || (rflags & 2) != 0 { return 0; }
    return if rc != 0 { 1 } else { -1 };
}

// ============================================================================
// Contract Freeze & Escape-Hatch Guard (`--freeze` / `--check-freeze`)
// ============================================================================

fn vsmt_fn_flags_str(flags: u32, flags2: u32, out: u8[>..]&) {
    out.clear();
    if (flags & FNF_CHECKFREE) != 0 { out.append("cf,"); }
    if (flags & FNF_NOWRAP) != 0 { out.append("nowrap,"); }
    if (flags & FNF_ABORTFREE) != 0 { out.append("af,"); }
    if (flags & FNF_TOTAL) != 0 { out.append("tot,"); }
    if (flags & FNF_PURE) != 0 { out.append("pure,"); }
    if (flags2 & FNF2_BROADCAST) != 0 { out.append("broadcast,"); }
    if (flags2 & FNF2_OPAQUE) != 0 { out.append("opaque,"); }
    if (flags2 & FNF2_PROOF) != 0 { out.append("proof,"); }
    else if (flags & FNF_SPEC) != 0 { out.append("spec,"); }
    if (flags & FNF_MAY_ABORT) != 0 { out.append("may_abort,"); }
    if out.len == 0 { out.append("none"); }
}

fn vsmt_build_fn_record(fid: u32, out: u8[>..]&) {
    let f = g_ast_fns[fid as i64];
    var fstr: u8[>..] = [];
    vsmt_fn_flags_str(f.flags, f.flags2, fstr);
    var payload: u8[>..] = [];
    payload.append("flags=");
    payload.append(fstr[..]);
    var ci: u32 = 0;
    while ci < f.contracts_len {
        let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
        payload.append(if ct.is_ensures { "|ens:" } else { "|req:" });
        if ct.name.len > 0 {
            payload.append(ast_str(ct.name));
            payload.push('=');
        }
        bce_expr_text_into(payload, ct.expr);
        ci += 1;
    }
    if f.decreases != NO_ID {
        payload.append("|dec:");
        bce_expr_text_into(payload, f.decreases);
    }
    var hex: u8[>..] = [];
    sh_sha256_hex(payload[..], hex);
    out.append("FN\t");
    out.append(ast_str(f.qname));
    out.push('\t');
    out.append(fstr[..]);
    out.push('\t');
    out.append(hex[..]);
    out.push('\t');
    out.append(payload[..]);
    out.push('\n');
}

fn vsmt_build_freeze_bundle(sel_fns: const u32[:], prog_ffi: const u32[:], out: u8[>..]&) {
    out.clear();
    out.append("K_VERIFY_LOCK_V1\n");
    var i: i64 = 0;
    while i < sel_fns.len {
        vsmt_build_fn_record(sel_fns[i], out);
        i += 1;
    }
    var si: i64 = 0;
    while si < g_ast_structs.len {
        let st = g_ast_structs[si];
        if st.invs_len > 0 && !st.broken {
            var inv_t: u8[>..] = [];
            var ii:    u32     = 0;
            while ii < st.invs_len {
                if ii > 0 { inv_t.push('|'); }
                let iv = g_ast_contracts[(st.invs_off + ii) as i64];
                if iv.name.len > 0 {
                    inv_t.append(ast_str(iv.name));
                    inv_t.push('=');
                }
                bce_expr_text_into(inv_t, iv.expr);
                ii += 1;
            }
            var hex: u8[>..] = [];
            sh_sha256_hex(inv_t[..], hex);
            out.append("STRUCT\t");
            out.append(ast_str(st.qname));
            out.push('\t');
            out.append(hex[..]);
            out.push('\t');
            out.append(inv_t[..]);
            out.push('\n');
        }
        si += 1;
    }
    var fi: i64 = 0;
    while fi < prog_ffi.len {
        out.append("FFI\t");
        out.append(ast_str(g_ast_fns[prog_ffi[fi] as i64].qname));
        out.push('\n');
        fi += 1;
    }
    var bhex: u8[>..] = [];
    sh_sha256_hex(out[..], bhex);
    out.append("BUNDLE_SHA256\t");
    out.append(bhex[..]);
    out.push('\n');
}

fn vsmt_check_freeze_lock(lock_path: const u8[:], cur_bundle: const u8[:],
                          errs_out: u8[>..]&) -> bool {
    errs_out.clear();
    var old_buf: u8[>..] = [];
    if !fs_read_source(lock_path, old_buf) {
        errs_out.append("ESCAPE_HATCH: cannot read freeze lockfile ");
        errs_out.append(lock_path);
        errs_out.push('\n');
        return false;
    }
    if !sh_starts_with(old_buf[..], "K_VERIFY_LOCK_V1\n") {
        errs_out.append("ESCAPE_HATCH: invalid freeze lockfile header in ");
        errs_out.append(lock_path);
        errs_out.push('\n');
        return false;
    }

    // 1. Verify every frozen FN and STRUCT record is still present verbatim in `cur_bundle`.
    var pos: i64 = 0;
    while pos < old_buf.len {
        var nl = sh_find_byte(old_buf[..], pos, '\n');
        if nl < 0 { nl = old_buf.len; }
        let line = old_buf[pos..nl];
        pos = nl + 1;
        if sh_starts_with(line, "FN\t") {
            let t2 = sh_find_byte(line, 3, '\t');
            let fn_name = if t2 > 3 { line[3..t2] } else { line[3..line.len] };
            var needle: u8[>..] = [];
            needle.append(line);
            needle.push('\n');
            if sh_find_sub(cur_bundle, 0, needle[..]) < 0 {
                errs_out.append("ESCAPE_HATCH: frozen contract/flags weakened or changed on fn ");
                errs_out.append(fn_name);
                errs_out.push('\n');
            }
        } else if sh_starts_with(line, "STRUCT\t") {
            let t2 = sh_find_byte(line, 7, '\t');
            let st_name = if t2 > 7 { line[7..t2] } else { line[7..line.len] };
            var needle: u8[>..] = [];
            needle.append(line);
            needle.push('\n');
            if sh_find_sub(cur_bundle, 0, needle[..]) < 0 {
                errs_out.append("ESCAPE_HATCH: frozen struct invariant modified or removed on ");
                errs_out.append(st_name);
                errs_out.push('\n');
            }
        }
    }

    // 2. Verify NO new `FFI` dependency was introduced compared to the frozen lockfile.
    pos = 0;
    while pos < cur_bundle.len {
        var nl = sh_find_byte(cur_bundle, pos, '\n');
        if nl < 0 { nl = cur_bundle.len; }
        let line = cur_bundle[pos..nl];
        pos = nl + 1;
        if sh_starts_with(line, "FFI\t") {
            var needle: u8[>..] = [];
            needle.append(line);
            needle.push('\n');
            if sh_find_sub(old_buf[..], 0, needle[..]) < 0 {
                errs_out.append("ESCAPE_HATCH: new assumed FFI introduced: ");
                errs_out.append(line[4..line.len]);
                errs_out.push('\n');
            }
        }
    }
    return errs_out.len == 0;
}

fn vsmt_tier_str(st: u8) -> const u8[:] {
    if st == VSMT_SMT_VERIFIED { return "SMT-Verified"; }
    if st == VSMT_COUNTEREXAMPLE { return "Counterexample"; }
    if st == VSMT_VACUOUS { return "Vacuous"; }
    if st == VSMT_WEAK_SPEC { return "Weak-Spec"; }
    if st == VSMT_BOUNDED_CHECKED { return "Bounded-Checked"; }
    if st == VSMT_FAILED { return "Failed"; }
    return "Unknown";
}

// ============================================================================
// CBMC / ESBMC Bounded Model-Checking C11 Harness Generator (`--bmc` / `--emit-bmc`)
// ============================================================================

fn vsmt_c_int_ty(tid: u32) -> const u8[:] {
    if tid == NO_ID || tid >= g_ast_types.len { return "int64_t"; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_BOOL { return "bool"; }
    if t.kind == TY_INT {
        if t.storage == IS_I8 { return "int8_t"; }
        if t.storage == IS_I16 { return "int16_t"; }
        if t.storage == IS_I32 { return "int32_t"; }
        if t.storage == IS_I64 { return "int64_t"; }
        if t.storage == IS_U8 { return "uint8_t"; }
        if t.storage == IS_U16 { return "uint16_t"; }
        if t.storage == IS_U32 { return "uint32_t"; }
        if t.storage == IS_U64 { return "uint64_t"; }
    }
    return "int64_t";
}

fn vsmt_c_nondet_fn(tid: u32) -> const u8[:] {
    if tid == NO_ID || tid >= g_ast_types.len { return "nondet_int64_t"; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_BOOL { return "nondet_bool"; }
    if t.kind == TY_INT {
        if t.storage == IS_I8 { return "nondet_int8_t"; }
        if t.storage == IS_I16 { return "nondet_int16_t"; }
        if t.storage == IS_I32 { return "nondet_int32_t"; }
        if t.storage == IS_I64 { return "nondet_int64_t"; }
        if t.storage == IS_U8 { return "nondet_uint8_t"; }
        if t.storage == IS_U16 { return "nondet_uint16_t"; }
        if t.storage == IS_U32 { return "nondet_uint32_t"; }
        if t.storage == IS_U64 { return "nondet_uint64_t"; }
    }
    return "nondet_int64_t";
}

fn vsmt_bmc_indent(out: u8[>..]&, ind: i32) {
    var i: i32 = 0;
    while i < ind { out.append("    "); i += 1; }
}

fn vsmt_bmc_append_c_ty(out: u8[>..]&, tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len { return false; }
    let tk = g_ast_types[tid as i64].kind;
    if tk == TY_INT || tk == TY_BOOL {
        out.append(vsmt_c_int_ty(tid));
        return true;
    }
    let ok_en, _ = vn_is_fieldless_enum(tid);
    if ok_en {
        out.append("int64_t");
        return true;
    }
    let ok_st, st_id = vn_is_scalar_struct(tid);
    if ok_st {
        out.append("k_bmc_st_");
        sh_append_i64(out, st_id);
        return true;
    }
    return false;
}

fn vsmt_bmc_fn_sig_ok(fid: u32, sp_id: u32) -> bool {
    if fid == NO_ID || sp_id == NO_ID { return false; }
    let sp = g_tc_specs[sp_id as i64];
    if sp.rets_len > 1 { return false; }
    if sp.rets_len == 1 {
        let rt = g_tc_type_ids[sp.rets_off as i64];
        let rk = g_ast_types[rt as i64].kind;
        let ok_en, _ = vn_is_fieldless_enum(rt);
        let ok_st, _ = vn_is_scalar_struct(rt);
        if rk != TY_INT && rk != TY_BOOL && !ok_en && !ok_st { return false; }
    }
    var pi: u32 = 0;
    while pi < sp.params_len {
        let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pt = g_tc_vars[pv as i64].type_id;
        let pk = g_ast_types[pt as i64].kind;
        let ok_en, _ = vn_is_fieldless_enum(pt);
        let ok_st, _ = vn_is_scalar_struct(pt);
        if pk != TY_INT && pk != TY_BOOL && !ok_en && !ok_st && !vsmt_is_supported_slice(pt) {
            return false;
        }
        pi += 1;
    }
    return true;
}

fn vsmt_bmc_is_slice_ident(fn_id: u32, sp_id: u32, nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    if vsmt_is_supported_slice(vsmt_node_ty(nid)) { return true; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_IDENT || fn_id == NO_ID || sp_id == NO_ID { return false; }
    let f = g_ast_fns[fn_id as i64];
    let sp = g_tc_specs[sp_id as i64];
    var pi: u32 = 0;
    while pi < f.params_len && pi < sp.params_len {
        if ast_span_eq(g_ast_params[(f.params_off + pi) as i64].name, n.text) {
            let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
            return vsmt_is_supported_slice(g_tc_vars[pv as i64].type_id);
        }
        pi += 1;
    }
    return false;
}

recursive fn vsmt_bmc_emit_expr(out: u8[>..]&, fn_id: u32, sp_id: u32,
                                inv_prefix: const u8[:], active_en: u32, nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT {
        let v = g_ast_i64s[n.a as i64];
        if (n.flags & NF_FLAG0) != 0 { sh_append_u64(out, v as u64); out.append("ULL"); }
        else { sh_append_i64(out, v); out.append("LL"); }
        return true;
    }
    if k == NK_BOOLLIT {
        out.append(if (n.flags & NF_FLAG0) != 0 { "true" } else { "false" });
        return true;
    }
    if k == NK_IDENT {
        if inv_prefix.len > 0 { out.append(inv_prefix); }
        out.append(ast_str(n.text));
        return true;
    }
    if k == NK_DOT {
        let ok_ev, ev_i = vn_resolve_enum_dot(nid, n, active_en);
        if ok_ev {
            sh_append_i64(out, ev_i);
            out.append("LL");
            return true;
        }
        if ast_span_eq_str(n.text, "len") && vsmt_bmc_is_slice_ident(fn_id, sp_id, n.a) {
            out.append(ast_str(g_ast_nodes[n.a as i64].text));
            out.append("_len");
            return true;
        }
        out.push('(');
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
        out.push('.');
        out.append(ast_str(n.text));
        out.push(')');
        return true;
    }
    if k == NK_INDEX {
        out.push('(');
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
        out.push('[');
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.b) { return false; }
        out.append("])");
        return true;
    }
    if k == NK_STRUCTLIT {
        let ok_st, st_id = vn_is_scalar_struct(vsmt_node_ty(nid));
        if !ok_st { return false; }
        let sl = g_ast_slits[n.b as i64];
        let st = g_ast_structs[st_id as i64];
        out.append("(k_bmc_st_");
        sh_append_i64(out, st_id);
        out.append("){");
        var fcnt: u32 = 0;
        var fi:   u32 = 0;
        while fi < st.fields_len {
            let fl = g_ast_fields[(st.fields_off + fi) as i64];
            if !fl.is_pad {
                if fcnt > 0 { out.append(", "); }
                out.push('.');
                out.append(ast_str(fl.name));
                out.append(" = ");
                var got = false;
                var ii: u32 = 0;
                while ii < sl.inits_len {
                    let ini = g_ast_inits[(sl.inits_off + ii) as i64];
                    if ast_span_eq(ini.name, fl.name) {
                        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, ini.val) { return false; }
                        got = true;
                        break;
                    }
                    ii += 1;
                }
                if !got && sl.spread != NO_ID {
                    out.push('(');
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, sl.spread) { return false; }
                    out.push('.');
                    out.append(ast_str(fl.name));
                    out.push(')');
                    got = true;
                }
                if !got && fl.default_val != NO_ID {
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, fl.default_val) { return false; }
                    got = true;
                }
                if !got {
                    out.append(if g_ast_types[fl.type_id as i64].kind == TY_BOOL { "false" } else { "0LL" });
                }
                fcnt += 1;
            }
            fi += 1;
        }
        out.push('}');
        return true;
    }
    if k == NK_UNARY {
        out.push('(');
        if n.op == TK_MINUS { out.push('-'); }
        else if n.op == TK_NOT { out.push('!'); }
        else if n.op == TK_BITNOT { out.push('~'); }
        else { return false; }
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
        out.push(')');
        return true;
    }
    if k == NK_ASCAST {
        let dt = vn_cast_dst_ty(nid);
        out.append("((");
        out.append(vsmt_c_int_ty(dt));
        out.append(")(");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
        out.append("))");
        return true;
    }
    if k == NK_BINARY {
        out.push('(');
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
        let op = n.op;
        if op == TK_PLUS { out.append(" + "); }
        else if op == TK_MINUS { out.append(" - "); }
        else if op == TK_MUL { out.append(" * "); }
        else if op == TK_DIV { out.append(" / "); }
        else if op == TK_MOD { out.append(" % "); }
        else if op == TK_SHL { out.append(" << "); }
        else if op == TK_SHR { out.append(" >> "); }
        else if op == TK_BITAND { out.append(" & "); }
        else if op == TK_BITOR { out.append(" | "); }
        else if op == TK_XOR { out.append(" ^ "); }
        else if op == TK_LT { out.append(" < "); }
        else if op == TK_LTEQ { out.append(" <= "); }
        else if op == TK_GT { out.append(" > "); }
        else if op == TK_GTEQ { out.append(" >= "); }
        else if op == TK_EQ { out.append(" == "); }
        else if op == TK_NEQ { out.append(" != "); }
        else if op == TK_ANDAND { out.append(" && "); }
        else if op == TK_OROR { out.append(" || "); }
        else { return false; }
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.b) { return false; }
        out.push(')');
        return true;
    }
    if k == NK_IFEXPR && n.c != NO_ID {
        out.push('(');
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
        out.append(" ? ");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.b) { return false; }
        out.append(" : ");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.c) { return false; }
        out.push(')');
        return true;
    }
    if k == NK_BLOCK && n.b == 0 && n.c != NO_ID {
        return vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.c);
    }
    if k == NK_CALL {
        let cfid = vsmt_resolve_callee_fn(nid);
        if cfid != NO_ID && cfid < g_ast_fns.len && g_ast_fns[cfid as i64].contracts_len > 0 {
            let csp = vsmt_find_primary_spec(cfid);
            if !vsmt_bmc_fn_sig_ok(cfid, csp) { return false; }
            let cd = g_ast_calls[n.b as i64];
            out.append("k_bmc_fn_");
            sh_append_i64(out, cfid);
            out.push('(');
            var ai: u32 = 0;
            while ai < cd.args_len {
                if ai > 0 { out.append(", "); }
                let an = g_ast_node_ids[(cd.args_off + ai) as i64];
                let pt = vsmt_param_type_id(cfid, csp, ai);
                if vsmt_is_supported_slice(pt) {
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, an) { return false; }
                    out.append(", ");
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, an) { return false; }
                    out.append("_len");
                } else {
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, an) { return false; }
                }
                ai += 1;
            }
            out.push(')');
            return true;
        }
        return false;
    }
    if k == NK_MATCHEXPR && n.c > 0 {
        let scr_is_en, scr_en_id = vn_is_fieldless_enum(vsmt_node_ty(n.a));
        var ai:    u32 = 0;
        var opens: i32 = 0;
        while ai < n.c {
            let arm = g_ast_arms[(n.b + ai) as i64];
            if arm.is_wildcard || ai + 1 == n.c {
                if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, arm.body) { return false; }
                break;
            }
            out.append("((");
            var pi: u32 = 0;
            while pi < arm.items_len {
                if pi > 0 { out.append(" || "); }
                let pit = g_ast_patitems[(arm.items_off + pi) as i64];
                if pit.hi != NO_ID {
                    out.append("((");
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
                    out.append(" >= ");
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, pit.lo) { return false; }
                    out.append(") && (");
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
                    out.append(if pit.incl { " <= " } else { " < " });
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, pit.hi) { return false; }
                    out.append("))");
                } else {
                    out.push('(');
                    if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, n.a) { return false; }
                    out.append(" == ");
                    var emitted_ev = false;
                    if scr_is_en && pit.lo != NO_ID && g_ast_nodes[pit.lo as i64].kind == NK_IDENT {
                        let ev_i = vn_find_enum_variant(scr_en_id, g_ast_nodes[pit.lo as i64].text);
                        if ev_i >= 0 {
                            sh_append_i64(out, ev_i);
                            out.append("LL");
                            emitted_ev = true;
                        }
                    }
                    if !emitted_ev {
                        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, pit.lo) { return false; }
                    }
                    out.push(')');
                }
                pi += 1;
            }
            out.append(") ? ");
            if !vsmt_bmc_emit_expr(out, fn_id, sp_id, inv_prefix, active_en, arm.body) { return false; }
            out.append(" : ");
            opens += 1;
            ai += 1;
        }
        while opens > 0 { out.push(')'); opens -= 1; }
        return true;
    }
    return false;
}

recursive fn vsmt_bmc_emit_stmt(out: u8[>..]&, fn_id: u32, sp_id: u32, active_en: u32,
                                nid: u32, ind: i32, ret_tail: bool) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if (k == NK_VARDECL || k == NK_BLOCK) && (n.flags & NF_FLAG6) != 0 { return true; }
    if vsmt_is_contract_call(nid) { return true; }
    if k == NK_CALL {
        let bi = if nid < g_tc_nbi.len { g_tc_nbi[nid as i64] } else { B_NONE };
        if bi == B_ASSERT || bi == B_PROVE {
            let cd = g_ast_calls[n.b as i64];
            if cd.args_len >= 1 {
                vsmt_bmc_indent(out, ind);
                out.append("__CPROVER_assert(");
                if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, g_ast_node_ids[cd.args_off as i64]) { return false; }
                out.append(", \"assertion\");\n");
                return true;
            }
        }
        return false;
    }
    if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            if !vsmt_bmc_emit_stmt(out, fn_id, sp_id, active_en, g_ast_node_ids[(n.a + i) as i64], ind, false) { return false; }
            i += 1;
        }
        if n.c != NO_ID {
            return vsmt_bmc_emit_stmt(out, fn_id, sp_id, active_en, n.c, ind, ret_tail);
        }
        return true;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        let dc = bce_vardecl_def_count(nid);
        if dc != 1 || vd.inits_len != 1 { return false; }
        let vid = bce_vardecl_def_at(nid, 0);
        let vty = g_tc_vars[vid as i64].type_id;
        vsmt_bmc_indent(out, ind);
        if !vsmt_bmc_append_c_ty(out, vty) { return false; }
        out.push(' ');
        out.append(ast_str(g_tc_vars[vid as i64].name));
        out.append(" = ");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, g_ast_node_ids[vd.inits_off as i64]) { return false; }
        out.append(";\n");
        return true;
    }
    if k == NK_ASSIGN {
        vsmt_bmc_indent(out, ind);
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, n.a) { return false; }
        if n.op == TK_ASSIGN { out.append(" = "); }
        else if n.op == TK_PLUSEQ { out.append(" += "); }
        else if n.op == TK_MINUSEQ { out.append(" -= "); }
        else if n.op == TK_MULEQ { out.append(" *= "); }
        else { return false; }
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, n.b) { return false; }
        out.append(";\n");
        return true;
    }
    if k == NK_INCDEC {
        vsmt_bmc_indent(out, ind);
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, n.a) { return false; }
        out.append(if n.op == TK_INC { "++;\n" } else { "--;\n" });
        return true;
    }
    if k == NK_RETURN {
        vsmt_bmc_indent(out, ind);
        if n.b == 0 { out.append("return;\n"); return true; }
        if n.b != 1 { return false; }
        out.append("return ");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, g_ast_node_ids[n.a as i64]) { return false; }
        out.append(";\n");
        return true;
    }
    if k == NK_BREAK { vsmt_bmc_indent(out, ind); out.append("break;\n"); return true; }
    if k == NK_CONTINUE { vsmt_bmc_indent(out, ind); out.append("continue;\n"); return true; }
    if k == NK_WHILE {
        vsmt_bmc_indent(out, ind);
        out.append("while ((bool)(");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, n.a) { return false; }
        out.append(")) {\n");
        if !vsmt_bmc_emit_stmt(out, fn_id, sp_id, active_en, n.b, ind + 1, false) { return false; }
        vsmt_bmc_indent(out, ind);
        out.append("}\n");
        return true;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let lvid = if nid < g_tc_nsym.len { g_tc_nsym[nid as i64] } else { NO_ID };
        if lvid == NO_ID { return false; }
        let itn = g_ast_nodes[fd.iter as i64];
        vsmt_bmc_indent(out, ind);
        out.append("for (int64_t ");
        out.append(ast_str(fd.var_name));
        out.append(" = ");
        if itn.kind == NK_RANGEEXPR {
            if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, itn.a) { return false; }
            out.append("; ");
            out.append(ast_str(fd.var_name));
            out.append(" < ");
            if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, itn.b) { return false; }
        } else {
            out.append("0LL; ");
            out.append(ast_str(fd.var_name));
            out.append(" < ");
            if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, fd.iter) { return false; }
        }
        out.append("; ");
        out.append(ast_str(fd.var_name));
        out.append("++) {\n");
        if !vsmt_bmc_emit_stmt(out, fn_id, sp_id, active_en, fd.body, ind + 1, false) { return false; }
        vsmt_bmc_indent(out, ind);
        out.append("}\n");
        return true;
    }
    if k == NK_IFEXPR {
        if ret_tail && n.c != NO_ID {
            vsmt_bmc_indent(out, ind);
            out.append("return ");
            if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, nid) { return false; }
            out.append(";\n");
            return true;
        }
        vsmt_bmc_indent(out, ind);
        out.append("if ((bool)(");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, n.a) { return false; }
        out.append(")) {\n");
        if !vsmt_bmc_emit_stmt(out, fn_id, sp_id, active_en, n.b, ind + 1, ret_tail) { return false; }
        vsmt_bmc_indent(out, ind);
        if n.c != NO_ID {
            out.append("} else {\n");
            if !vsmt_bmc_emit_stmt(out, fn_id, sp_id, active_en, n.c, ind + 1, ret_tail) { return false; }
            vsmt_bmc_indent(out, ind);
        }
        out.append("}\n");
        return true;
    }
    if ret_tail {
        vsmt_bmc_indent(out, ind);
        out.append("return ");
        if !vsmt_bmc_emit_expr(out, fn_id, sp_id, "", active_en, nid) { return false; }
        out.append(";\n");
        return true;
    }
    return false;
}

fn vsmt_bmc_append_fn_sig(out: u8[>..]&, fid: u32, sp_id: u32) {
    let f = g_ast_fns[fid as i64];
    let sp = g_tc_specs[sp_id as i64];
    out.append("static ");
    if sp.rets_len == 1 {
        let _ = vsmt_bmc_append_c_ty(out, g_tc_type_ids[sp.rets_off as i64]);
    } else {
        out.append("void");
    }
    out.append(" k_bmc_fn_");
    sh_append_i64(out, fid);
    out.push('(');
    if sp.params_len == 0 {
        out.append("void");
    } else {
        var pi: u32 = 0;
        while pi < sp.params_len && pi < f.params_len {
            if pi > 0 { out.append(", "); }
            let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
            let pt = g_tc_vars[pv as i64].type_id;
            let pname = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
            if vsmt_is_supported_slice(pt) {
                let et = g_ast_types[pt as i64].sub;
                out.append(vsmt_c_int_ty(et));
                out.append(" *");
                out.append(pname);
                out.append(", int64_t ");
                out.append(pname);
                out.append("_len");
            } else {
                let _ = vsmt_bmc_append_c_ty(out, pt);
                out.push(' ');
                out.append(pname);
            }
            pi += 1;
        }
    }
    out.push(')');
}

fn vsmt_emit_bmc_harness(sel_fns: const u32[:], unwind: i64, out_path: const u8[:]) -> bool, i64 {
    let u_bound = if unwind > 0 { unwind } else { 1 };
    var c: u8[>..] = [];
    c.append("/* Auto-generated by `k verify --emit-bmc` (CBMC/ESBMC C11 Harness, unwind=");
    sh_append_i64(c, u_bound);
    c.append(") */\n#include <stdint.h>\n#include <stdbool.h>\n\n");
    c.append("#define K_BMC_UNWIND ");
    sh_append_i64(c, u_bound);
    c.append("\n#ifndef __CPROVER_assume\n#define __CPROVER_assume(x) do { if (!(x)) return 0; } while (0)\n#endif\n");
    c.append("#ifndef __CPROVER_assert\n#include <assert.h>\n#define __CPROVER_assert(x, msg) assert(x)\n#endif\n\n");
    c.append("extern int8_t nondet_int8_t(void);\nextern int16_t nondet_int16_t(void);\n");
    c.append("extern int32_t nondet_int32_t(void);\nextern int64_t nondet_int64_t(void);\n");
    c.append("extern uint8_t nondet_uint8_t(void);\nextern uint16_t nondet_uint16_t(void);\n");
    c.append("extern uint32_t nondet_uint32_t(void);\nextern uint64_t nondet_uint64_t(void);\n");
    c.append("extern bool nondet_bool(void);\n\n");

    // Emit C11 typedefs for scalar-field structs referenced by selected functions.
    var st_emitted: u8[>..] = [];
    var sti:        i64     = 0;
    while sti < g_ast_structs.len { st_emitted.push(0); sti += 1; }
    var si0: i64 = 0;
    while si0 < g_ast_types.len {
        let ok_st, st_id = vn_is_scalar_struct(si0 as u32);
        if ok_st && st_id < st_emitted.len && st_emitted[st_id as i64] == 0 {
            st_emitted[st_id as i64] = 1;
            let st = g_ast_structs[st_id as i64];
            c.append("typedef struct { ");
            var fi_s: u32 = 0;
            while fi_s < st.fields_len {
                let fl = g_ast_fields[(st.fields_off + fi_s) as i64];
                if !fl.is_pad {
                    c.append(vsmt_c_int_ty(fl.type_id));
                    c.push(' ');
                    c.append(ast_str(fl.name));
                    c.append("; ");
                }
                fi_s += 1;
            }
            c.append("} k_bmc_st_");
            sh_append_i64(c, st_id);
            c.append(";\n");
        }
        si0 += 1;
    }
    c.push('\n');

    var fwd_decls: u8[>..] = [];
    var fn_defs:   u8[>..] = [];
    var harnesses: u8[>..] = [];
    var emitted:   i64     = 0;
    var fi:        i64     = 0;
    while fi < sel_fns.len {
        let fid = sel_fns[fi];
        let f = g_ast_fns[fid as i64];
        let sp_id = vsmt_find_primary_spec(fid);
        if f.contracts_len > 0 && vsmt_bmc_fn_sig_ok(fid, sp_id) {
            let sp = g_tc_specs[sp_id as i64];
            let has_ret = sp.rets_len == 1;
            var active_en: u32 = NO_ID;
            if has_ret {
                let ok_ren, ren_id = vn_is_fieldless_enum(g_tc_type_ids[sp.rets_off as i64]);
                if ok_ren { active_en = ren_id; }
            }
            var pi: u32 = 0;
            while active_en == NO_ID && pi < sp.params_len {
                let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
                let ok_pen, pen_id = vn_is_fieldless_enum(g_tc_vars[pv as i64].type_id);
                if ok_pen { active_en = pen_id; }
                pi += 1;
            }
            var fn_body: u8[>..] = [];
            pi = 0;
            while pi < sp.params_len && pi < f.params_len {
                let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
                let pt = g_tc_vars[pv as i64].type_id;
                let pname = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
                fn_body.append("    (void)");
                fn_body.append(pname);
                fn_body.append(";\n");
                if vsmt_is_supported_slice(pt) {
                    fn_body.append("    (void)");
                    fn_body.append(pname);
                    fn_body.append("_len;\n");
                }
                pi += 1;
            }
            let ok_body = vsmt_bmc_emit_stmt(fn_body, fid, sp_id, active_en, sp.body, 1, has_ret);
            if ok_body {
                vsmt_bmc_append_fn_sig(fwd_decls, fid, sp_id);
                fwd_decls.append(";\n");

                vsmt_bmc_append_fn_sig(fn_defs, fid, sp_id);
                fn_defs.append(" {\n");
                fn_defs.append(fn_body[..]);
                fn_defs.append("}\n\n");

                harnesses.append("static int k_bmc_harness_");
                sh_append_i64(harnesses, emitted);
                harnesses.append("(void) { /* fn ");
                harnesses.append(ast_str(f.qname));
                harnesses.append(" */\n");
                pi = 0;
                while pi < sp.params_len && pi < f.params_len {
                    let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
                    let pt = g_tc_vars[pv as i64].type_id;
                    let pname = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
                    let ok_pen, pen_id = vn_is_fieldless_enum(pt);
                    let ok_pst, pst_id = vn_is_scalar_struct(pt);
                    if vsmt_is_supported_slice(pt) {
                        let et = g_ast_types[pt as i64].sub;
                        harnesses.append("    int64_t ");
                        harnesses.append(pname);
                        harnesses.append("_len = nondet_int64_t();\n    __CPROVER_assume(0LL <= ");
                        harnesses.append(pname);
                        harnesses.append("_len && ");
                        harnesses.append(pname);
                        harnesses.append("_len <= K_BMC_UNWIND);\n    ");
                        harnesses.append(vsmt_c_int_ty(et));
                        harnesses.push(' ');
                        harnesses.append(pname);
                        harnesses.append("[K_BMC_UNWIND];\n    for (int64_t __k_i_");
                        sh_append_i64(harnesses, pi);
                        harnesses.append(" = 0; __k_i_");
                        sh_append_i64(harnesses, pi);
                        harnesses.append(" < ");
                        harnesses.append(pname);
                        harnesses.append("_len; __k_i_");
                        sh_append_i64(harnesses, pi);
                        harnesses.append("++) { ");
                        harnesses.append(pname);
                        harnesses.append("[__k_i_");
                        sh_append_i64(harnesses, pi);
                        harnesses.append("] = ");
                        harnesses.append(vsmt_c_nondet_fn(et));
                        harnesses.append("(); }\n");
                    } else if ok_pst {
                        let pst = g_ast_structs[pst_id as i64];
                        harnesses.append("    k_bmc_st_");
                        sh_append_i64(harnesses, pst_id);
                        harnesses.push(' ');
                        harnesses.append(pname);
                        harnesses.append(";\n");
                        var fi_p: u32 = 0;
                        while fi_p < pst.fields_len {
                            let fl = g_ast_fields[(pst.fields_off + fi_p) as i64];
                            if !fl.is_pad {
                                harnesses.append("    ");
                                harnesses.append(pname);
                                harnesses.push('.');
                                harnesses.append(ast_str(fl.name));
                                harnesses.append(" = ");
                                harnesses.append(vsmt_c_nondet_fn(fl.type_id));
                                harnesses.append("();\n");
                            }
                            fi_p += 1;
                        }
                        if pst.invs_len > 0 {
                            var pfx: u8[>..] = [];
                            pfx.append(pname);
                            pfx.push('.');
                            var ici: u32 = 0;
                            while ici < pst.invs_len {
                                let ic = g_ast_contracts[(pst.invs_off + ici) as i64];
                                if !vsmt_expr_is_spec_only(ic.expr) {
                                    var i_expr: u8[>..] = [];
                                    if vsmt_bmc_emit_expr(i_expr, fid, sp_id, pfx[..], active_en, ic.expr) {
                                        harnesses.append("    __CPROVER_assume(");
                                        harnesses.append(i_expr[..]);
                                        harnesses.append(");\n");
                                    }
                                }
                                ici += 1;
                            }
                        }
                    } else if ok_pen {
                        let pen = g_ast_enums[pen_id as i64];
                        harnesses.append("    int64_t ");
                        harnesses.append(pname);
                        harnesses.append(" = nondet_int64_t();\n    __CPROVER_assume(0LL <= ");
                        harnesses.append(pname);
                        harnesses.append(" && ");
                        harnesses.append(pname);
                        harnesses.append(" <= ");
                        sh_append_i64(harnesses, (pen.vars_len as i64) - 1);
                        harnesses.append("LL);\n");
                    } else {
                        harnesses.append("    ");
                        harnesses.append(vsmt_c_int_ty(pt));
                        harnesses.push(' ');
                        harnesses.append(pname);
                        harnesses.append(" = ");
                        harnesses.append(vsmt_c_nondet_fn(pt));
                        harnesses.append("();\n");
                    }
                    pi += 1;
                }
                var ci: u32 = 0;
                while ci < f.contracts_len {
                    let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
                    if !ct.is_ensures && !vsmt_expr_is_spec_only(ct.expr) {
                        var r_expr: u8[>..] = [];
                        if vsmt_bmc_emit_expr(r_expr, fid, sp_id, "", active_en, ct.expr) {
                            harnesses.append("    __CPROVER_assume(");
                            harnesses.append(r_expr[..]);
                            harnesses.append(");\n");
                        }
                    }
                    ci += 1;
                }
                harnesses.append("    ");
                if has_ret {
                    let _ = vsmt_bmc_append_c_ty(harnesses, g_tc_type_ids[sp.rets_off as i64]);
                    harnesses.append(" result = ");
                }
                harnesses.append("k_bmc_fn_");
                sh_append_i64(harnesses, fid);
                harnesses.push('(');
                pi = 0;
                while pi < sp.params_len && pi < f.params_len {
                    if pi > 0 { harnesses.append(", "); }
                    let pv = g_tc_var_ids[(sp.params_off + pi) as i64];
                    let pt = g_tc_vars[pv as i64].type_id;
                    let pname = ast_str(g_ast_params[(f.params_off + pi) as i64].name);
                    harnesses.append(pname);
                    if vsmt_is_supported_slice(pt) {
                        harnesses.append(", ");
                        harnesses.append(pname);
                        harnesses.append("_len");
                    }
                    pi += 1;
                }
                harnesses.append(");\n");
                ci = 0;
                while ci < f.contracts_len {
                    let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
                    if ct.is_ensures && !vsmt_expr_is_spec_only(ct.expr) {
                        var e_expr: u8[>..] = [];
                        if vsmt_bmc_emit_expr(e_expr, fid, sp_id, "", active_en, ct.expr) {
                            harnesses.append("    __CPROVER_assert(");
                            harnesses.append(e_expr[..]);
                            harnesses.append(", \"ensures");
                            if ct.name.len > 0 { harnesses.push(' '); harnesses.append(ast_str(ct.name)); }
                            harnesses.append("\");\n");
                        }
                    }
                    ci += 1;
                }
                if has_ret { harnesses.append("    (void)result;\n"); }
                harnesses.append("    return 0;\n}\n\n");
                emitted += 1;
            }
        }
        fi += 1;
    }
    if fwd_decls.len > 0 {
        c.append(fwd_decls[..]);
        c.push('\n');
    }
    c.append(fn_defs[..]);
    c.append(harnesses[..]);
    c.append("int main(void) {\n");
    var hi: i64 = 0;
    while hi < emitted {
        c.append("    k_bmc_harness_");
        sh_append_i64(c, hi);
        c.append("();\n");
        hi += 1;
    }
    c.append("    return 0;\n}\n");
    return fs_write_making_dirs(out_path, c[..]), emitted;
}

// Runs `k verify` (BCE + self-closing built-in pure-K prover or optional external SMT solver)
// and formats a strictly tiered verification certificate (text or JSON). Fails closed on any
// Counterexample, Vacuous, Weak-Spec, Unknown, Failed check, or Freeze Escape-Hatch violation.
fn vsmt_sarif_append_result(out: u8[>..]&, cnt: i64&, rule_id: const u8[:],
                            msg: const u8[:], path: const u8[:], line: i64,
                            expr: const u8[:], witness: const u8[:]) {
    if cnt > 0 { out.push(','); }
    out.append("{\"ruleId\":");
    bce_json_append(out, rule_id);
    out.append(",\"level\":\"error\",\"message\":{\"text\":");
    bce_json_append(out, msg);
    out.append("},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":");
    bce_json_append(out, path);
    out.append("},\"region\":{\"startLine\":");
    sh_append_i64(out, if line > 0 { line } else { 1 });
    out.append("}}}]");
    if witness.len > 0 {
        out.append(",\"codeFlows\":[{\"threadFlows\":[{\"locations\":[{\"location\":{\"physicalLocation\":{\"artifactLocation\":{\"uri\":");
        bce_json_append(out, path);
        out.append("},\"region\":{\"startLine\":");
        sh_append_i64(out, if line > 0 { line } else { 1 });
        out.append("}},\"message\":{\"text\":");
        bce_json_append(out, witness);
        out.append("}}}]}]}]");
    }
    if expr.len > 0 || witness.len > 0 {
        out.append(",\"properties\":{");
        var pf = false;
        if expr.len > 0 {
            out.append("\"clauseExpr\":");
            bce_json_append(out, expr);
            pf = true;
        }
        if witness.len > 0 {
            if pf { out.push(','); }
            out.append("\"witness\":");
            bce_json_append(out, witness);
        }
        out.push('}');
    }
    out.push('}');
    cnt += 1;
}

fn vsmt_sarif_rule_for_status(st: u8) -> const u8[:] {
    if st == VSMT_COUNTEREXAMPLE { return "K-VERIFY/counterexample"; }
    if st == VSMT_VACUOUS { return "K-VERIFY/vacuous"; }
    if st == VSMT_WEAK_SPEC { return "K-VERIFY/weak-spec"; }
    return "K-VERIFY/unknown";
}

fn vsmt_repair_hint(st: u8, detail: const u8[:]) -> const u8[:] {
    if st == VSMT_VACUOUS {
        return "requires clauses are unsatisfiable; relax conflicting preconditions";
    }
    if st == VSMT_WEAK_SPEC {
        return "ensures clause is tautological; strengthen it to bind result to input parameters";
    }
    if st == VSMT_COUNTEREXAMPLE {
        if sh_find_sub(detail, 0, "overflow") >= 0 || sh_find_sub(detail, 0, "nowrap") >= 0 {
            return "add requires bounds preventing arithmetic overflow or use wrapping `as!` / checked ops";
        }
        if sh_find_sub(detail, 0, "loop") >= 0 || sh_find_sub(detail, 0, "invariant") >= 0 {
            return "strengthen loop invariant/decreases or handle the counterexample boundary case";
        }
        return "add a requires precondition excluding the counterexample input or fix the implementation branch";
    }
    if st == VSMT_UNKNOWN {
        if sh_find_sub(detail, 0, "loop") >= 0 {
            return "add explicit loop invariant and decreases clauses to help the prover";
        }
        return "simplify nonlinear/quantified terms, add an intermediate assert/lemma, or retry with --solver z3";
    }
    return "inspect the obligation and add missing preconditions or invariants";
}

var g_vsmt_active_emit_smt2: u8[>..] = [];

fn vsmt_emit_smt2_path(dir: const u8[:], fn_id: u32, line: u32, out: u8[>..]&) {
    out.clear();
    var fname: u8[>..] = [];
    let qn = ast_str(g_ast_fns[fn_id as i64].qname);
    var i: i64 = 0;
    while i < qn.len {
        let ch = qn[i];
        if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '_' {
            fname.push(ch);
        } else {
            fname.push('_');
        }
        i += 1;
    }
    fname.append("_L");
    sh_append_i64(fname, line);
    fname.append(".smt2");
    fs_join_path(dir, fname[..], out);
}

fn vsmt_verify_cert_offline(out: u8[>..]&, cert_path: const u8[:], freeze_bundle: const u8[:], json_mode: bool) -> i64 {
    var src_acc: u8[>..] = [];
    var pfi_c:   i64     = 0;
    while pfi_c < g_prog_files.len {
        let fpath = ast_str(g_prog_files[pfi_c].path);
        src_acc.append(fpath);
        src_acc.push(0);
        var sbuf: u8[>..] = [];
        if fs_read_source(fpath, sbuf) { src_acc.append(sbuf[..]); }
        src_acc.push(0);
        pfi_c += 1;
    }
    var src_hash: u8[>..] = [];
    sh_sha256_hex(src_acc[..], src_hash);
    var spec_hash: u8[>..] = [];
    sh_sha256_hex(freeze_bundle, spec_hash);

    var cbuf:   u8[>..] = [];
    var reason: u8[>..] = [];
    var ok_cert = false;
    var cert_sig_got: u8[>..] = [];
    if !fs_read_source(cert_path, cbuf) || cbuf.len == 0 {
        reason.append("cannot read proof certificate file");
    } else {
        let p_key = "\"payload\":";
        let s_key = ",\"certificate_sha256\":\"";
        let pi = sh_find_sub(cbuf[..], 0, p_key);
        let si = if pi >= 0 { sh_find_sub(cbuf[..], pi + p_key.len, s_key) } else { -1 };
        if pi < 0 || si < 0 {
            reason.append("malformed proof certificate JSON (missing payload or certificate_sha256)");
        } else {
            let p_start = pi + p_key.len;
            let p_end = si;
            let sig_start = si + s_key.len;
            let sig_end = sig_start + 64;
            if sig_end >= cbuf.len || cbuf[sig_end] != '"' {
                reason.append("malformed certificate_sha256 digest");
            } else {
                let payload_s = cbuf[p_start..p_end];
                let expect_sig = cbuf[sig_start..sig_end];
                sh_sha256_hex(payload_s, cert_sig_got);
                var want_src: u8[>..] = "\"source_sha256\":\"";
                want_src.append(src_hash[..]);
                want_src.push('"');
                var want_spec: u8[>..] = "\"contracts_sha256\":\"";
                want_spec.append(spec_hash[..]);
                want_spec.push('"');
                if !sh_bytes_eq(cert_sig_got[..], expect_sig) {
                    reason.append("certificate_sha256 mismatch (certificate payload tampered)");
                } else if sh_find_sub(payload_s, 0, "\"schema\":\"klang-proof-cert-v1\"") < 0 {
                    reason.append("unsupported proof certificate schema");
                } else if sh_find_sub(payload_s, 0, want_src[..]) < 0 {
                    reason.append("source_sha256 mismatch (source file modified since certification)");
                } else if sh_find_sub(payload_s, 0, want_spec[..]) < 0 {
                    reason.append("contracts_sha256 mismatch (contracts or functions modified since certification)");
                } else {
                    ok_cert = true;
                }
            }
        }
    }
    if json_mode {
        out.append("{\"ok\":");
        out.append(if ok_cert { "true" } else { "false" });
        out.append(",\"mode\":\"verify-cert\",\"cert_verified\":");
        out.append(if ok_cert { "true" } else { "false" });
        out.append(",\"cert_path\":");
        bce_json_append(out, cert_path);
        out.append(",\"source_sha256\":");
        bce_json_append(out, src_hash[..]);
        out.append(",\"contracts_sha256\":");
        bce_json_append(out, spec_hash[..]);
        if cert_sig_got.len > 0 {
            out.append(",\"certificate_sha256\":");
            bce_json_append(out, cert_sig_got[..]);
        }
        if !ok_cert {
            out.append(",\"error\":");
            bce_json_append(out, reason[..]);
        }
        out.append("}\n");
    } else if ok_cert {
        out.append("proof-cert: VERIFIED ");
        out.append(cert_path);
        out.append(" (source_sha256=");
        out.append(src_hash[..]);
        out.append(")\n");
    } else {
        out.append("proof-cert: FAILED ");
        out.append(cert_path);
        out.append(": ");
        out.append(reason[..]);
        out.push('\n');
    }
    return if ok_cert { 0 } else { 1 };
}

fn comp_verify_smt(out: u8[>..]&, only_prefix: const u8[:], solver_req: const u8[:],
                   freeze_path:    const u8[:], check_freeze_path: const u8[:],
                   emit_repro_dir: const u8[:], emit_bmc_path: const u8[:],
                   sarif_path:     const u8[:], cert_path: const u8[:],
                   exe_path:       const u8[:],
                   opts: VsmtOpts) -> i64 {
    if g_bce_fn_spans.len == 0 {
        var fi0: i64 = 0;
        while fi0 < g_ast_fns.len {
            if g_ast_fns[fi0].body != NO_ID { g_bce_fn_spans.push(bce_span_of_fn(fi0 as u32)); }
            fi0 += 1;
        }
    }
    let use_builtin = !opts.cross_check && (solver_req.len == 0 || sh_bytes_eq(solver_req, "builtin"));
    // Bind the builtin cache to the transitive source and module graph.
    // A callee contract or global constant can change without changing the caller.
    var program_key: u8[>..] = [];
    if use_builtin && !opts.no_cache && g_prog_files.len > 0 && g_prog_input_hashes.len == 64 * g_prog_files.len {
        var inputs: u8[>..] = [];
        inputs.append(g_prog_input_hashes[..]);
        for fi in g_prog_files.len {
            let file = g_prog_files[fi];
            inputs.append(ast_str(file.path));
            inputs.push(0);
            for edge in file.imp_len {
                sh_append_i64(inputs, g_prog_edges[(file.imp_off + edge) as i64]);
                inputs.push(',');
            }
            inputs.push(0);
        }
        sh_sha256_hex(inputs[..], program_key);
    }

    // Link checks in source order per owner. Reverse insertion preserves the
    // first occurrence when duplicate checks are emitted by specializations.
    var first_check: i64[>..]  = [];
    var next_check:  i64[>..]  = [];
    var has_spec:    bool[>..] = [];
    while first_check.len < g_ast_fns.len {
        first_check.push(-1);
        has_spec.push(false);
    }
    while next_check.len < g_bce_claim_checks.len { next_check.push(-1); }
    var ci = g_bce_claim_checks.len;
    while ci > 0 {
        ci -= 1;
        let c = g_bce_claim_checks[ci];
        let w = bce_innermost_span(g_bce_fn_spans[..], c.fileidx, c.line);
        let owner = (if w >= 0 { g_bce_fn_spans[w].fn_id } else { c.fn_id }) as i64;
        if owner >= 0 && owner < first_check.len {
            next_check[ci] = first_check[owner];
            first_check[owner] = ci;
        }
    }

    // Program-wide reachable FFI (Assumed tier).
    var all_seeds: u32[>..] = [];
    var spi0:      i64      = 0;
    while spi0 < g_tc_specs.len {
        let owner = g_tc_specs[spi0].fn_id as i64;
        if owner >= 0 && owner < has_spec.len && (g_tc_specs[spi0].flags & SPF_STALE) == 0 {
            has_spec[owner] = true;
        }
        if (g_tc_specs[spi0].flags & SPF_LIVE) != 0 { all_seeds.push(spi0 as u32); }
        spi0 += 1;
    }
    var prog_ffi: u32[>..] = [];
    bce_collect_reachable_ffi(all_seeds[..], prog_ffi);

    if only_prefix.len == 0 || only_prefix[0] != '@' {
        return vsmt_verify_scope(out, only_prefix, solver_req, freeze_path, check_freeze_path,
                                 emit_repro_dir, emit_bmc_path, sarif_path, cert_path, exe_path,
                                 opts, first_check[..], next_check[..], has_spec[..], prog_ffi[..], program_key[..]);
    }

    // Batch only read-only reports. No scope can overwrite another scope's artifacts.
    if !opts.json_mode || !use_builtin || opts.bmc_mode || opts.replay || opts.no_mutant ||
       freeze_path.len > 0 || emit_repro_dir.len > 0 || emit_bmc_path.len > 0 ||
       sarif_path.len > 0 || cert_path.len > 0 || g_sh_verify_emit_smt2.len > 0 {
        return vsmt_batch_error(out, "batch verification requires --json and builtin without artifact outputs", opts.json_mode);
    }
    var manifest: u8[>..] = [];
    if !read_file(only_prefix[1..], manifest) || manifest.len == 0 {
        return vsmt_batch_error(out, "empty or unreadable verification manifest", true);
    }
    var reports: u8[>..] = [];
    var start:   i64     = 0;
    var count:   i64     = 0;
    var passed = true;
    while start < manifest.len {
        var end = start;
        while end < manifest.len && manifest[end] != '\n' { end += 1; }
        let lo, hi = sh_trim_bounds(manifest[start..end]);
        let prefix = manifest[start + lo..start + hi];
        if prefix.len == 0 || prefix[0] == '@' || sh_find_sub(prefix, 0, "\0") >= 0 {
            return vsmt_batch_error(out, "invalid verification prefix in manifest", true);
        }
        var lock: u8[>..] = [];
        if check_freeze_path.len > 0 {
            var leaf: u8[>..] = "mod_";
            sh_append_i64(leaf, count);
            leaf.append(".lock");
            fs_join_path(check_freeze_path, leaf[..], lock);
        }
        var report: u8[>..] = [];
        let rc = vsmt_verify_scope(report, prefix, solver_req, "", lock[..], "", "", "", "", exe_path,
                                   opts, first_check[..], next_check[..], has_spec[..], prog_ffi[..], program_key[..]);
        if rc != 0 { passed = false; }
        if count > 0 { reports.push(','); }
        reports.append("{\"prefix\":");
        bce_json_append(reports, prefix);
        reports.append(",\"result\":");
        reports.append(report[..]);
        reports.push('}');
        count += 1;
        start = end + 1;
    }
    out.append("{\"ok\":");
    out.append(if passed { "true" } else { "false" });
    out.append(",\"scopes\":[");
    out.append(reports[..]);
    out.append("]}\n");
    return if passed { 0 } else { 1 };
}

fn vsmt_batch_error(out: u8[>..]&, message: const u8[:], json_mode: bool) -> i64 {
    if json_mode {
        out.append("{\"ok\":false,\"error\":");
        bce_json_append(out, message);
        out.append("}\n");
    } else {
        out.append(message);
        out.push('\n');
    }
    return 1;
}

fn vsmt_verify_scope(out: u8[>..]&, only_prefix: const u8[:], solver_req: const u8[:],
                   freeze_path:    const u8[:], check_freeze_path: const u8[:],
                   emit_repro_dir: const u8[:], emit_bmc_path: const u8[:],
                   sarif_path:     const u8[:], cert_path: const u8[:],
                   exe_path:       const u8[:],
                   opts:           VsmtOpts, first_check: const i64[:], next_check: const i64[:],
                   has_spec: const bool[:], prog_ffi: const u32[:], program_key: const u8[:]) -> i64 {
    let use_builtin = !opts.cross_check && (solver_req.len == 0 || sh_bytes_eq(solver_req, "builtin"));
    var solver_path: u8[>..] = [];
    let z3_req = if opts.cross_check && (solver_req.len == 0 || sh_bytes_eq(solver_req, "builtin")) { "z3" } else { solver_req };
    let has_solver = if use_builtin { true } else { vsmt_find_solver(z3_req, solver_path) };
    let solver_label = if opts.cross_check { "cross-check:builtin+z3" } else if use_builtin { "builtin" } else { solver_req };
    var cnt_cross_checked:  i64 = 0;
    var cnt_cross_disagree: i64 = 0;

    // Select user functions (skipping extern, synth_main, and erased `spec fn` from execution;
    // keep erased `spec fn` / `opaque spec fn` in `freeze_fns` so `--freeze` locks them too).
    var sel_fns:    u32[>..] = [];
    var freeze_fns: u32[>..] = [];
    var fi:         i64      = 0;
    while fi < g_ast_fns.len {
        let f = g_ast_fns[fi];
        let fid = fi as u32;
        let is_erased_spec = (f.flags & FNF_SPEC) != 0 && (f.flags2 & FNF2_PROOF) == 0;
        if f.body == NO_ID || (f.flags & (FNF_EXTERN | FNF_SYNTH_MAIN)) != 0 {
            fi += 1;
            continue;
        }
        let qn = ast_str(f.qname);
        if only_prefix.len > 0 {
            if !sh_starts_with(qn, only_prefix) { fi += 1; continue; }
        } else if bce_fn_is_stdlib(fid) {
            fi += 1;
            continue;
        }
        if is_erased_spec {
            freeze_fns.push(fid);
            fi += 1;
            continue;
        }
        if (f.flags & (FNF_CHECKFREE | FNF_NOWRAP)) != 0 || f.contracts_len > 0 || has_spec[fi] {
            sel_fns.push(fid);
            freeze_fns.push(fid);
        }
        fi += 1;
    }

    var cnt_comp_proved:  i64                = 0;
    var cnt_smt_verified: i64                = 0;
    var cnt_bmc_checked:  i64                = 0;
    var cnt_cached:       i64                = 0;
    var cnt_cex:          i64                = 0;
    var cnt_vacuous:      i64                = 0;
    var cnt_weak:         i64                = 0;
    var cnt_unknown:      i64                = 0;
    var cnt_failed:       i64                = 0;
    var prof_entries:     VsmtProfEntry[>..] = [];
    var prof_total_us:    i64                = 0;

    var replay_tmp_dir: u8[>..] = [];
    let need_tmp_repro = opts.replay && emit_repro_dir.len == 0;
    if need_tmp_repro { let _ = fs_make_temp_dir("k_repro_", replay_tmp_dir); }
    defer { if need_tmp_repro && replay_tmp_dir.len > 0 { fs_remove_all(replay_tmp_dir[..]); } }

    // V20 (S-029): Offline cryptographic verification of a proof certificate without re-running solver.
    if g_sh_verify_check_cert.len > 0 {
        var cert_fb: u8[>..] = [];
        vsmt_build_freeze_bundle(freeze_fns[..], prog_ffi[..], cert_fb);
        return vsmt_verify_cert_offline(out, g_sh_verify_check_cert[..], cert_fb[..], opts.json_mode);
    }

    var cnt_smt2_emitted: i64     = 0;
    var body_out:         u8[>..] = [];
    var sarif_res:        u8[>..] = [];
    var sarif_cnt:        i64     = 0;
    var idx:              i64     = 0;
    while idx < sel_fns.len {
        let fid = sel_fns[idx];
        let f = g_ast_fns[fid as i64];
        let path = if f.fileidx >= 0 && f.fileidx < g_prog_files.len { ast_str(g_prog_files[f.fileidx as i64].path) } else { "<input>" };
        // Deduplicate within this selected function only.
        var uniq_idx: i64[>..] = [];
        var ccnt = first_check[fid as i64];
        while ccnt >= 0 {
            let c = g_bce_claim_checks[ccnt];
            var dup = false;
            var uj: i64 = 0;
            while uj < uniq_idx.len {
                let ui = uniq_idx[uj];
                let prev = g_bce_claim_checks[ui];
                if prev.fileidx == c.fileidx && prev.line == c.line &&
                   prev.col == c.col && prev.kind == c.kind && prev.proven == c.proven &&
                   ast_span_eq_str(prev.why, ast_str(c.why)) {
                    dup = true;
                    break;
                }
                uj += 1;
            }
            if !dup { uniq_idx.push(ccnt); }
            ccnt = next_check[ccnt];
        }

        var fn_specs: u32[>..] = [];
        vsmt_collect_fn_specs(fid, fn_specs);
        let primary_sp = if fn_specs.len > 0 { fn_specs[0] } else { NO_ID };

        // Hash each specialization's transitive proof dependencies once per function,
        // reusing the 64-byte SHA-256 prefix across all `ensures` clauses.
        var bkey_state: u8[>..] = [];
        var bkey_pool:  u8[>..] = [];
        if use_builtin && !opts.no_cache && fn_specs.len > 0 {
            var bs_i: i64 = 0;
            while bs_i < fn_specs.len { bkey_state.push(0); bs_i += 1; }
            bkey_pool.resize(fn_specs.len * 64, 0);
        }
        var smt_pool:    u8[>..]            = [];
        var smt_results: VsmtClauseRes[>..] = [];
        var smt_lines:   u32[>..]           = [];
        var ec:          u32                = 0;
        while ec < f.contracts_len {
            let ct = g_ast_contracts[(f.contracts_off + ec) as i64];
            if ct.is_ensures {
                var bce_failed_here = false;
                var bce_proved_here = false;
                var ui: i64 = 0;
                while ui < uniq_idx.len {
                    let chk = g_bce_claim_checks[uniq_idx[ui]];
                    if chk.kind == BCK_ENSURE && chk.line == ct.line {
                        if chk.proven { bce_proved_here = true; }
                        else { bce_failed_here = true; }
                    }
                    ui += 1;
                }
                var cdetail:  u8[>..] = [];
                var cex_args: u8[>..] = [];
                var was_cached = false;
                var cstatus = VSMT_UNKNOWN;
                var fail_sp = primary_sp;
                let prof_t0 = clock_ns();
                g_vn_last_cubes = 0;
                g_vn_last_vars = 0;
                g_vn_last_fm_rows = 0;
                g_vn_last_quants = 0;
                if fn_specs.len > 0 {
                    // V12 (S-018): Verify EVERY live specialization (e.g. both `f<i64>` and `f<u8>`).
                    // Fail closed immediately if ANY specialization fails!
                    var all_cached = true;
                    var any_bmc = false;
                    var sp_i: i64 = 0;
                    while sp_i < fn_specs.len {
                        let cur_sp = fn_specs[sp_i];
                        var sp_det: u8[>..] = [];
                        var sp_cex: u8[>..] = [];
                        var sp_cch = false;
                        var sp_st = VSMT_UNKNOWN;
                        if g_sh_verify_emit_smt2.len > 0 {
                            vsmt_emit_smt2_path(g_sh_verify_emit_smt2[..], fid, ct.line, g_vsmt_active_emit_smt2);
                        } else {
                            g_vsmt_active_emit_smt2.clear();
                        }
                        if opts.cross_check {
                            cnt_cross_checked += 1;
                            var b_det: u8[>..] = []; var b_cex: u8[>..] = [];
                            let b_st = vn_verify_ensure_clause(fid, cur_sp, ct, opts.no_mutant, b_det, b_cex);
                            var z_det: u8[>..] = []; var z_cex: u8[>..] = []; var z_cch = false;
                            let z_st = vsmt_verify_ensure_clause(fid, cur_sp, ct,
                                                                 if has_solver { solver_path[..] } else { "" },
                                                                 opts, z_det, z_cex, z_cch);
                            if g_vsmt_active_emit_smt2.len > 0 && file_exists(g_vsmt_active_emit_smt2[..]) {
                                cnt_smt2_emitted += 1;
                            }
                            if b_st != z_st { cnt_cross_disagree += 1; }
                            if b_st == VSMT_SMT_VERIFIED && z_st == VSMT_SMT_VERIFIED {
                                sp_st = VSMT_SMT_VERIFIED;
                                sp_det.append("cross-checked (builtin+z3 agree): ");
                                sp_det.append(b_det[..]);
                            } else if (b_st == VSMT_SMT_VERIFIED && z_st == VSMT_COUNTEREXAMPLE) ||
                                      (z_st == VSMT_SMT_VERIFIED && b_st == VSMT_COUNTEREXAMPLE) {
                                sp_st = VSMT_COUNTEREXAMPLE;
                                sp_det.append("CROSS-CHECK SOUNDNESS DISAGREEMENT: builtin=");
                                sp_det.append(vsmt_tier_str(b_st));
                                sp_det.append(" vs z3=");
                                sp_det.append(vsmt_tier_str(z_st));
                                if z_cex.len > 0 { sp_cex.append(z_cex[..]); } else if b_cex.len > 0 { sp_cex.append(b_cex[..]); }
                            } else if b_st == z_st && (b_st == VSMT_COUNTEREXAMPLE || b_st == VSMT_VACUOUS || b_st == VSMT_WEAK_SPEC) {
                                sp_st = b_st;
                                sp_det.append("cross-checked (builtin+z3 agree): ");
                                sp_det.append(z_det[..]);
                                if z_cex.len > 0 { sp_cex.append(z_cex[..]); } else { sp_cex.append(b_cex[..]); }
                            } else if b_st == VSMT_COUNTEREXAMPLE || z_st == VSMT_COUNTEREXAMPLE {
                                sp_st = VSMT_COUNTEREXAMPLE;
                                sp_det.append("cross-check counterexample (builtin=");
                                sp_det.append(vsmt_tier_str(b_st));
                                sp_det.append(", z3=");
                                sp_det.append(vsmt_tier_str(z_st));
                                sp_det.append("): ");
                                sp_det.append(if z_st == VSMT_COUNTEREXAMPLE { z_det[..] } else { b_det[..] });
                                if z_cex.len > 0 { sp_cex.append(z_cex[..]); } else { sp_cex.append(b_cex[..]); }
                            } else if b_st == VSMT_VACUOUS || z_st == VSMT_VACUOUS {
                                sp_st = VSMT_VACUOUS;
                                sp_det.append(if z_st == VSMT_VACUOUS { z_det[..] } else { b_det[..] });
                            } else if b_st == VSMT_WEAK_SPEC || z_st == VSMT_WEAK_SPEC {
                                sp_st = VSMT_WEAK_SPEC;
                                sp_det.append(if z_st == VSMT_WEAK_SPEC { z_det[..] } else { b_det[..] });
                            } else {
                                sp_st = VSMT_UNKNOWN;
                                sp_det.append("cross-check mismatch (builtin=");
                                sp_det.append(vsmt_tier_str(b_st));
                                sp_det.append(", z3=");
                                sp_det.append(vsmt_tier_str(z_st));
                                sp_det.append(")");
                            }
                        } else if use_builtin {
                            var cfile: u8[>..] = [];
                            var can_c = false;
                            if !opts.no_cache {
                                // Modular definition-addressed `builtin-v10` proof cache:
                                // isolates proofs from comments, unrelated functions, and non-spec
                                // callee body edits while remaining fail-closed on any contract,
                                // revealed spec, const global, struct invariant, or broadcast change.
                                if sp_i < bkey_state.len {
                                    if bkey_state[sp_i] == 0 {
                                        var pfx: u8[>..] = [];
                                        ds_build_modular_proof_prefix(fid, cur_sp, opts.no_mutant, pfx);
                                        if pfx.len == 64 {
                                            var pk: i64 = 0;
                                            let base = sp_i * 64;
                                            while pk < 64 {
                                                bkey_pool[base + pk] = pfx[pk];
                                                pk += 1;
                                            }
                                            bkey_state[sp_i] = 1;
                                        } else {
                                            bkey_state[sp_i] = 2;
                                        }
                                    }
                                    if bkey_state[sp_i] == 1 {
                                        var bkey: u8[>..] = [];
                                        let base = sp_i * 64;
                                        ds_finalize_modular_proof_key(bkey_pool[base..base + 64], ec, bkey);
                                        if bkey.len > 0 {
                                            can_c = vsmt_cache_path("builtin", 0, bkey[..], cfile);
                                        }
                                    }
                                }
                            }
                            if can_c && file_exists(cfile[..]) {
                                var cbuf: u8[>..] = [];
                                if fs_read_source(cfile[..], cbuf) && cbuf.len > 65 && cbuf[64] == '\n' {
                                    var digest: u8[>..] = [];
                                    sh_sha256_hex(cbuf[65..], digest);
                                    if sh_bytes_eq(digest[..], cbuf[..64]) {
                                        sp_det.append(cbuf[65..]);
                                        sp_det.append(" (cached)");
                                        sp_cch = true;
                                        sp_st = VSMT_SMT_VERIFIED;
                                    }
                                }
                            }
                            if !sp_cch {
                                sp_st = vn_verify_ensure_clause(fid, cur_sp, ct, opts.no_mutant, sp_det, sp_cex);
                                if sp_st == VSMT_SMT_VERIFIED && can_c {
                                    var cdata: u8[>..] = [];
                                    sh_sha256_hex(sp_det[..], cdata);
                                    cdata.push('\n');
                                    cdata.append(sp_det[..]);
                                    if fs_make_dirs(fs_dir_of(cfile[..])) {
                                        let _ = write_file_atomic(cfile[..], cdata[..]);
                                    }
                                }
                            }
                            if g_vsmt_active_emit_smt2.len > 0 {
                                var e_det: u8[>..] = []; var e_cex: u8[>..] = []; var e_cch = false;
                                let _ = vsmt_verify_ensure_clause(fid, cur_sp, ct, "", opts, e_det, e_cex, e_cch);
                                if file_exists(g_vsmt_active_emit_smt2[..]) { cnt_smt2_emitted += 1; }
                            }
                        } else {
                            sp_st = vsmt_verify_ensure_clause(fid, cur_sp, ct,
                                                              if has_solver { solver_path[..] } else { "" },
                                                              opts, sp_det, sp_cex, sp_cch);
                            if g_vsmt_active_emit_smt2.len > 0 && file_exists(g_vsmt_active_emit_smt2[..]) {
                                cnt_smt2_emitted += 1;
                            }
                        }
                        g_vsmt_active_emit_smt2.clear();
                        if opts.bmc_mode && sp_st == VSMT_UNKNOWN {
                            var bdet: u8[>..] = [];
                            var bcex: u8[>..] = [];
                            let bst = vn_verify_ensure_clause_ex(fid, cur_sp, ct, opts.no_mutant, opts.bmc_unwind, bdet, bcex);
                            if bst == VSMT_SMT_VERIFIED {
                                sp_st = VSMT_BOUNDED_CHECKED;
                                sp_det.clear();
                                sp_det.append("bounded-checked (builtin, unwind=");
                                sh_append_i64(sp_det, opts.bmc_unwind);
                                sp_det.append("): ");
                                sp_det.append(bdet[..]);
                            } else if bst == VSMT_COUNTEREXAMPLE || bst == VSMT_VACUOUS || bst == VSMT_WEAK_SPEC {
                                sp_st = bst;
                                sp_det.clear();
                                sp_det.append(bdet[..]);
                                sp_cex.clear();
                                sp_cex.append(bcex[..]);
                            } else if bdet.len > 0 {
                                sp_det.clear();
                                sp_det.append(bdet[..]);
                            }
                        }
                        if !sp_cch { all_cached = false; }
                        if sp_st == VSMT_BOUNDED_CHECKED { any_bmc = true; }
                        if sp_st != VSMT_SMT_VERIFIED && sp_st != VSMT_BOUNDED_CHECKED {
                            cstatus = sp_st;
                            cdetail.clear();
                            if fn_specs.len > 1 {
                                cdetail.append("[spec #");
                                sh_append_i64(cdetail, sp_i + 1);
                                cdetail.push('/');
                                sh_append_i64(cdetail, fn_specs.len);
                                cdetail.append("] ");
                            }
                            cdetail.append(sp_det[..]);
                            cex_args.clear();
                            cex_args.append(sp_cex[..]);
                            fail_sp = cur_sp;
                            was_cached = false;
                            break;
                        }
                        if sp_i == 0 {
                            cdetail.append(sp_det[..]);
                        }
                        sp_i += 1;
                    }
                    if sp_i == fn_specs.len {
                        cstatus = if any_bmc { VSMT_BOUNDED_CHECKED } else { VSMT_SMT_VERIFIED };
                        was_cached = all_cached && !any_bmc;
                        if fn_specs.len > 1 {
                            cdetail.append(" [all ");
                            sh_append_i64(cdetail, fn_specs.len);
                            cdetail.append(" specs]");
                        }
                    }
                } else {
                    cdetail.append("no specialization available for SMT translation");
                }
                let spec_err = sh_find_sub(cdetail[..], 0, "narrowing or sign-changing cast inside contract spec") >= 0;
                let use_smt = bce_failed_here || !bce_proved_here || spec_err ||
                              cstatus == VSMT_SMT_VERIFIED || cstatus == VSMT_BOUNDED_CHECKED ||
                              cstatus == VSMT_COUNTEREXAMPLE ||
                              cstatus == VSMT_VACUOUS || cstatus == VSMT_WEAK_SPEC;
                if use_smt {
                    var repro_p: u8[>..] = [];
                    var rep_st:  i8      = 0;
                    if cstatus == VSMT_COUNTEREXAMPLE && cex_args.len > 0 {
                        let rdir = if emit_repro_dir.len > 0 { emit_repro_dir } else { replay_tmp_dir[..] };
                        if rdir.len > 0 && vsmt_emit_repro_file(rdir, path, fid, fail_sp, ct, cex_args[..], repro_p) {
                            if opts.replay {
                                rep_st = vsmt_replay_repro(exe_path, repro_p[..]);
                                if rep_st == 1 { cdetail.append(" [replay: CONFIRMED abort]"); }
                                else if rep_st == -1 { cdetail.append(" [replay: did not abort]"); }
                            }
                            if emit_repro_dir.len == 0 { repro_p.clear(); }
                        }
                    }
                    let no = smt_pool.len;
                    smt_pool.append(ast_str(ct.name));
                    let nl2 = smt_pool.len - no;
                    let eo = smt_pool.len;
                    bce_expr_text_into(smt_pool, ct.expr);
                    let el2 = smt_pool.len - eo;
                    let do2 = smt_pool.len;
                    smt_pool.append(cdetail[..]);
                    let dl2 = smt_pool.len - do2;
                    let ro2 = smt_pool.len;
                    smt_pool.append(repro_p[..]);
                    let rl2 = smt_pool.len - ro2;
                    if cstatus == VSMT_SMT_VERIFIED {
                        cnt_smt_verified += 1;
                        if was_cached { cnt_cached += 1; }
                    } else if cstatus == VSMT_BOUNDED_CHECKED { cnt_bmc_checked += 1; }
                    else if cstatus == VSMT_COUNTEREXAMPLE { cnt_cex += 1; }
                    else if cstatus == VSMT_VACUOUS { cnt_vacuous += 1; }
                    else if cstatus == VSMT_WEAK_SPEC { cnt_weak += 1; }
                    else { cnt_unknown += 1; }
                    if opts.show_profile {
                        var el_us = (clock_ns() - prof_t0) / 1000;
                        if el_us < 0 { el_us = 0; }
                        prof_total_us += el_us;
                        prof_entries.push(VsmtProfEntry {
                            fn_id:      fid,
                            line:       ct.line,
                            tier:       cstatus,
                            cached:     was_cached,
                            elapsed_us: el_us,
                            cubes:      g_vn_last_cubes,
                            vars:       g_vn_last_vars,
                            fm_rows:    g_vn_last_fm_rows,
                            quants:     g_vn_last_quants,
                        });
                    }
                    smt_lines.push(ct.line);
                    smt_results.push(VsmtClauseRes {
                        name_o:   no, name_l: nl2,
                        expr_o:   eo, expr_l: el2,
                        detail_o: do2, detail_l: dl2,
                        repro_o:  ro2, repro_l: rl2,
                        line:     ct.line, status: cstatus,
                        cached:   was_cached, replay_st: rep_st,
                    });
                }
            }
            ec += 1;
        }

        let fn_is_af = (f.flags & FNF_ABORTFREE) != 0;
        let fn_is_cf = (f.flags & FNF_CHECKFREE) != 0;

        if opts.json_mode {
            if idx > 0 { body_out.push(','); }
            body_out.append("{\"name\":");
            bce_json_append(body_out, ast_str(f.qname));
            body_out.append(",\"file\":");
            bce_json_append(body_out, path);
            body_out.append(",\"line\":");
            sh_append_i64(body_out, f.line);
            body_out.append(",\"obligations\":[");
            var ob_cnt: i64 = 0;
            var ui:     i64 = 0;
            while ui < uniq_idx.len {
                let cidx = uniq_idx[ui];
                let chk = g_bce_claim_checks[cidx];
                var handled_smt = false;
                if chk.kind == BCK_ENSURE {
                    var sl: i64 = 0;
                    while sl < smt_lines.len {
                        if smt_lines[sl] == chk.line { handled_smt = true; break; }
                        sl += 1;
                    }
                }
                if handled_smt { ui += 1; continue; }
                let rt_guarded = !chk.proven &&
                    ((chk.kind == BCK_REQUIRE && !fn_is_af && sh_find_sub(ast_str(chk.why), 0, "aliases") < 0) ||
                     ((chk.kind == BCK_INDEX || chk.kind == BCK_SLICE || chk.kind == BCK_INDEX_CAST) && !fn_is_cf));
                if chk.proven { cnt_comp_proved += 1; }
                else if !rt_guarded {
                    cnt_failed += 1;
                    if sarif_path.len > 0 {
                        vsmt_sarif_append_result(sarif_res, sarif_cnt, "K-VERIFY/failed", ast_str(chk.why), path, chk.line, "", "");
                    }
                }
                if ob_cnt > 0 { body_out.push(','); }
                body_out.append("{\"tier\":");
                bce_json_append(body_out, if chk.proven { "Compiler-Proved" } else if rt_guarded { "Runtime-Guarded" } else { "Failed" });
                body_out.append(",\"kind\":");
                bce_json_append(body_out, bce_check_kind_str(chk.kind));
                body_out.append(",\"line\":");
                sh_append_i64(body_out, chk.line);
                body_out.append(",\"detail\":");
                bce_json_append(body_out, ast_str(chk.why));
                body_out.push('}');
                ob_cnt += 1;
                ui += 1;
            }
            var si2: i64 = 0;
            while si2 < smt_results.len {
                let sr = smt_results[si2];
                if sarif_path.len > 0 && sr.status != VSMT_SMT_VERIFIED && sr.status != VSMT_BOUNDED_CHECKED {
                    vsmt_sarif_append_result(sarif_res, sarif_cnt, vsmt_sarif_rule_for_status(sr.status),
                                             smt_pool[sr.detail_o..(sr.detail_o + sr.detail_l)], path, sr.line,
                                             smt_pool[sr.expr_o..(sr.expr_o + sr.expr_l)],
                                             if sr.repro_l > 0 { smt_pool[sr.repro_o..(sr.repro_o + sr.repro_l)] } else { "" });
                }
                if ob_cnt > 0 { body_out.push(','); }
                body_out.append("{\"tier\":");
                bce_json_append(body_out, vsmt_tier_str(sr.status));
                body_out.append(",\"solver\":");
                bce_json_append(body_out, solver_label);
                body_out.append(",\"cached\":");
                body_out.append(if sr.cached { "true" } else { "false" });
                body_out.append(",\"kind\":\"ensures\",\"clause\":");
                bce_json_append(body_out, smt_pool[sr.name_o..(sr.name_o + sr.name_l)]);
                body_out.append(",\"expr\":");
                bce_json_append(body_out, smt_pool[sr.expr_o..(sr.expr_o + sr.expr_l)]);
                body_out.append(",\"line\":");
                sh_append_i64(body_out, sr.line);
                body_out.append(",\"detail\":");
                bce_json_append(body_out, smt_pool[sr.detail_o..(sr.detail_o + sr.detail_l)]);
                if sr.status != VSMT_SMT_VERIFIED && sr.status != VSMT_BOUNDED_CHECKED {
                    body_out.append(",\"hint\":");
                    bce_json_append(body_out, vsmt_repair_hint(sr.status, smt_pool[sr.detail_o..(sr.detail_o + sr.detail_l)]));
                }
                if sr.repro_l > 0 {
                    body_out.append(",\"repro\":");
                    bce_json_append(body_out, smt_pool[sr.repro_o..(sr.repro_o + sr.repro_l)]);
                }
                if sr.replay_st != 0 {
                    body_out.append(",\"replay_confirmed\":");
                    body_out.append(if sr.replay_st == 1 { "true" } else { "false" });
                }
                body_out.push('}');
                ob_cnt += 1;
                si2 += 1;
            }
            body_out.append("]}");
        } else {
            body_out.append("fn ");
            body_out.append(ast_str(f.qname));
            body_out.append(" (");
            body_out.append(path);
            body_out.push(':');
            sh_append_i64(body_out, f.line);
            body_out.append(")\n");
            var ui: i64 = 0;
            while ui < uniq_idx.len {
                let cidx = uniq_idx[ui];
                let chk = g_bce_claim_checks[cidx];
                var handled_smt = false;
                if chk.kind == BCK_ENSURE {
                    var sl: i64 = 0;
                    while sl < smt_lines.len {
                        if smt_lines[sl] == chk.line { handled_smt = true; break; }
                        sl += 1;
                    }
                }
                if handled_smt { ui += 1; continue; }
                let rt_guarded = !chk.proven &&
                    ((chk.kind == BCK_REQUIRE && !fn_is_af && sh_find_sub(ast_str(chk.why), 0, "aliases") < 0) ||
                     ((chk.kind == BCK_INDEX || chk.kind == BCK_SLICE || chk.kind == BCK_INDEX_CAST) && !fn_is_cf));
                if chk.proven { cnt_comp_proved += 1; }
                else if !rt_guarded {
                    cnt_failed += 1;
                    if sarif_path.len > 0 {
                        vsmt_sarif_append_result(sarif_res, sarif_cnt, "K-VERIFY/failed", ast_str(chk.why), path, chk.line, "", "");
                    }
                }
                body_out.append(if chk.proven { "  [Compiler-Proved] " } else if rt_guarded { "  [Runtime-Guarded] " } else { "  [Failed] " });
                body_out.append(bce_check_kind_str(chk.kind));
                body_out.append(" line ");
                sh_append_i64(body_out, chk.line);
                body_out.append(": ");
                body_out.append(ast_str(chk.why));
                body_out.push('\n');
                ui += 1;
            }
            var si2: i64 = 0;
            while si2 < smt_results.len {
                let sr = smt_results[si2];
                if sarif_path.len > 0 && sr.status != VSMT_SMT_VERIFIED && sr.status != VSMT_BOUNDED_CHECKED {
                    vsmt_sarif_append_result(sarif_res, sarif_cnt, vsmt_sarif_rule_for_status(sr.status),
                                             smt_pool[sr.detail_o..(sr.detail_o + sr.detail_l)], path, sr.line,
                                             smt_pool[sr.expr_o..(sr.expr_o + sr.expr_l)],
                                             if sr.repro_l > 0 { smt_pool[sr.repro_o..(sr.repro_o + sr.repro_l)] } else { "" });
                }
                body_out.append("  [");
                body_out.append(vsmt_tier_str(sr.status));
                body_out.append(" (");
                body_out.append(solver_label);
                body_out.append(")] ensures ");
                if sr.name_l > 0 {
                    body_out.append(smt_pool[sr.name_o..(sr.name_o + sr.name_l)]);
                    body_out.append(": ");
                }
                body_out.append(smt_pool[sr.expr_o..(sr.expr_o + sr.expr_l)]);
                body_out.append(" (line ");
                sh_append_i64(body_out, sr.line);
                body_out.append(") -> ");
                body_out.append(smt_pool[sr.detail_o..(sr.detail_o + sr.detail_l)]);
                if sr.repro_l > 0 {
                    body_out.append(" [repro: ");
                    body_out.append(smt_pool[sr.repro_o..(sr.repro_o + sr.repro_l)]);
                    body_out.push(']');
                }
                body_out.push('\n');
                si2 += 1;
            }
        }
        idx += 1;
    }

    // Check if any un-discharged BCE hard failure remains (excluding ensures handled by SMT).
    var undis_cf: i64 = 0;
    var cfi:      i64 = 0;
    while cfi < g_bce_cf_fails.len {
        let cf = g_bce_cf_fails[cfi];
        let msg = ast_str(cf.msg);
        if sh_find_sub(msg, 0, "ensures ") >= 0 && sh_find_sub(msg, 0, "failed:") >= 0 {
            // Covered by SMT results above.
        } else {
            undis_cf += 1;
        }
        cfi += 1;
    }

    // Contract Freeze & Escape-Hatch Guard.
    var freeze_bundle: u8[>..] = [];
    var freeze_errs:   u8[>..] = [];
    var freeze_ok = true;
    var freeze_written = false;
    if freeze_path.len > 0 || check_freeze_path.len > 0 || cert_path.len > 0 {
        vsmt_build_freeze_bundle(freeze_fns[..], prog_ffi[..], freeze_bundle);
    }
    if check_freeze_path.len > 0 {
        freeze_ok = vsmt_check_freeze_lock(check_freeze_path, freeze_bundle[..], freeze_errs);
    }

    var bmc_written = false;
    var bmc_fns:    i64     = 0;
    var bmc_status: u8      = 0; // 0=not run, 1=passed, 2=failed, 3=unknown
    var bmc_engine: u8[>..] = [];
    var bmc_detail: u8[>..] = [];
    if emit_bmc_path.len > 0 || opts.bmc_mode {
        var bmc_p:   u8[>..] = [];
        var bmc_tmp: u8[>..] = [];
        if emit_bmc_path.len > 0 {
            bmc_p.append(emit_bmc_path);
        } else if fs_make_temp_dir("k_bmc_", bmc_tmp) {
            fs_join_path(bmc_tmp[..], "k_bmc_harness.c", bmc_p);
        }
        if bmc_p.len > 0 {
            let ok_w, n_em = vsmt_emit_bmc_harness(sel_fns[..], opts.bmc_unwind, bmc_p[..]);
            bmc_written = ok_w;
            bmc_fns = n_em;
            if opts.bmc_mode {
                var cbmc_path: u8[>..] = [];
                if !use_builtin && ok_w && vsmt_find_solver("cbmc", cbmc_path) {
                    bmc_engine.append("cbmc");
                    var ustr: u8[>..] = [];
                    sh_append_i64(ustr, opts.bmc_unwind);
                    var argv_b: u8[>..] = [];
                    argv_b.append(cbmc_path[..]); argv_b.push(0);
                    argv_b.append("--unwind"); argv_b.push(0);
                    argv_b.append(ustr[..]); argv_b.push(0);
                    argv_b.append("--bounds-check"); argv_b.push(0);
                    argv_b.append("--signed-overflow-check"); argv_b.push(0);
                    argv_b.append(bmc_p[..]); argv_b.push(0);
                    var b_out: u8[>..] = [];
                    let brc, bfl = fs_run_proc_capture(argv_b[..], opts.timeout_ms + 5000, 32768, b_out);
                    if (bfl & 1) != 0 && (bfl & 2) == 0 && brc == 0 {
                        bmc_status = 1;
                        bmc_detail.append("cbmc verified");
                    } else {
                        bmc_status = 2;
                        bmc_detail.append("cbmc check failed");
                    }
                } else {
                    bmc_engine.append("builtin-bmc");
                    bmc_status = vn_verify_bmc_program(sel_fns[..], opts.bmc_unwind, bmc_detail);
                }
            }
        }
        if bmc_tmp.len > 0 { fs_remove_all(bmc_tmp[..]); }
    }

    // A misspelled prefix or a removed contract must not certify an empty scope.
    let total_obligations = cnt_comp_proved + cnt_smt_verified + cnt_bmc_checked + cnt_cex +
                            cnt_vacuous + cnt_weak + cnt_unknown + cnt_failed;
    let empty_scope = only_prefix.len > 0 && total_obligations == 0 && !(opts.bmc_mode && bmc_status == 1);
    let ok_all = !empty_scope && cnt_cex == 0 && cnt_vacuous == 0 && cnt_weak == 0 &&
                 cnt_unknown == 0 && cnt_failed == 0 && undis_cf == 0 &&
                 !g_bce_budget_hit && freeze_ok && (!opts.bmc_mode || bmc_status == 1);

    if freeze_path.len > 0 && ok_all {
        if fs_write_making_dirs(freeze_path, freeze_bundle[..]) {
            freeze_written = true;
        } else {
            freeze_errs.append("ESCAPE_HATCH: failed to write freeze lockfile ");
            freeze_errs.append(freeze_path);
            freeze_errs.push('\n');
            freeze_ok = false;
        }
    }
    let final_ok = ok_all && freeze_ok;

    // V16.2: Emit SARIF 2.1.0 report if requested (both pass and fail).
    var sarif_written = false;
    if sarif_path.len > 0 {
        var sarif: u8[>..] = [];
        sarif.append("{\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"k verify\",\"informationUri\":\"https://kense-labs.github.io/klang/\",\"rules\":[{\"id\":\"K-VERIFY/counterexample\",\"shortDescription\":{\"text\":\"Contract postcondition or safety obligation violated (counterexample found)\"}},{\"id\":\"K-VERIFY/vacuous\",\"shortDescription\":{\"text\":\"Precondition is unsatisfiable (vacuous truth)\"}},{\"id\":\"K-VERIFY/weak-spec\",\"shortDescription\":{\"text\":\"Postcondition is tautological (planted mutant survived)\"}},{\"id\":\"K-VERIFY/unknown\",\"shortDescription\":{\"text\":\"Verification obligation could not be discharged\"}},{\"id\":\"K-VERIFY/failed\",\"shortDescription\":{\"text\":\"Compile-time claim check failed\"}}]}},\"results\":[");
        sarif.append(sarif_res[..]);
        sarif.append("]}]}\n");
        sarif_written = fs_write_making_dirs(sarif_path, sarif[..]);
    }

    // V16.3: Emit tamper-evident SHA-256 Proof Certificate ONLY when verification fully succeeded!
    var cert_written = false;
    if cert_path.len > 0 && final_ok {
        var src_acc: u8[>..] = [];
        var pfi_c:   i64     = 0;
        while pfi_c < g_prog_files.len {
            let fpath = ast_str(g_prog_files[pfi_c].path);
            src_acc.append(fpath);
            src_acc.push(0);
            var sbuf: u8[>..] = [];
            if fs_read_source(fpath, sbuf) {
                src_acc.append(sbuf[..]);
            }
            src_acc.push(0);
            pfi_c += 1;
        }
        var src_hash: u8[>..] = [];
        sh_sha256_hex(src_acc[..], src_hash);
        var spec_hash: u8[>..] = [];
        sh_sha256_hex(freeze_bundle[..], spec_hash);

        var payload: u8[>..] = [];
        payload.append("{\"schema\":\"klang-proof-cert-v1\",\"solver\":");
        bce_json_append(payload, solver_label);
        payload.append(",\"source_sha256\":");
        bce_json_append(payload, src_hash[..]);
        payload.append(",\"contracts_sha256\":");
        bce_json_append(payload, spec_hash[..]);
        payload.append(",\"summary\":{\"compiler_proved\":");
        sh_append_i64(payload, cnt_comp_proved);
        payload.append(",\"smt_verified\":");
        sh_append_i64(payload, cnt_smt_verified);
        payload.append(",\"bounded_checked\":");
        sh_append_i64(payload, cnt_bmc_checked);
        payload.append(",\"assumed_ffi\":");
        sh_append_i64(payload, prog_ffi.len);
        payload.append("},\"functions\":[");
        var fi_c: i64 = 0;
        while fi_c < sel_fns.len {
            if fi_c > 0 { payload.push(','); }
            bce_json_append(payload, ast_str(g_ast_fns[sel_fns[fi_c] as i64].qname));
            fi_c += 1;
        }
        payload.append("]}");

        var cert_sig: u8[>..] = [];
        sh_sha256_hex(payload[..], cert_sig);
        var cert_doc: u8[>..] = [];
        cert_doc.append("{\"schema\":\"klang-proof-cert-v1\",\"payload\":");
        cert_doc.append(payload[..]);
        cert_doc.append(",\"certificate_sha256\":");
        bce_json_append(cert_doc, cert_sig[..]);
        cert_doc.append("}\n");
        cert_written = fs_write_making_dirs(cert_path, cert_doc[..]);
    }

    if opts.json_mode {
        out.append("{\"ok\":");
        out.append(if final_ok { "true" } else { "false" });
        if empty_scope { out.append(",\"error\":\"no proof obligations for --only prefix\""); }
        out.append(",\"solver\":");
        bce_json_append(out, solver_label);
        out.append(",\"summary\":{\"compiler_proved\":");
        sh_append_i64(out, cnt_comp_proved);
        out.append(",\"smt_verified\":");
        sh_append_i64(out, cnt_smt_verified);
        out.append(",\"bounded_checked\":");
        sh_append_i64(out, cnt_bmc_checked);
        out.append(",\"cached_hits\":");
        sh_append_i64(out, cnt_cached);
        out.append(",\"counterexamples\":");
        sh_append_i64(out, cnt_cex);
        out.append(",\"vacuous\":");
        sh_append_i64(out, cnt_vacuous);
        out.append(",\"weak_spec\":");
        sh_append_i64(out, cnt_weak);
        out.append(",\"unknown\":");
        sh_append_i64(out, cnt_unknown);
        out.append(",\"failed\":");
        sh_append_i64(out, cnt_failed + undis_cf);
        out.append(",\"assumed_ffi\":");
        sh_append_i64(out, prog_ffi.len);
        if opts.cross_check {
            out.append(",\"cross_checked\":");
            sh_append_i64(out, cnt_cross_checked);
            out.append(",\"cross_disagreements\":");
            sh_append_i64(out, cnt_cross_disagree);
        }
        if opts.show_stats {
            out.append(",\"stats\":{\"functions\":");
            sh_append_i64(out, sel_fns.len);
            out.append(",\"total_obligations\":");
            sh_append_i64(out, total_obligations);
            out.append(",\"solver\":");
            bce_json_append(out, solver_label);
            out.push('}');
        }
        if opts.show_profile {
            // Sort profile entries descending by elapsed_us (insertion sort — small N)
            var pi_s: i64 = 1;
            while pi_s < prof_entries.len {
                let key_p = prof_entries[pi_s];
                var pj_s = pi_s - 1;
                while pj_s >= 0 && prof_entries[pj_s].elapsed_us < key_p.elapsed_us {
                    prof_entries[pj_s + 1] = prof_entries[pj_s];
                    pj_s -= 1;
                }
                prof_entries[pj_s + 1] = key_p;
                pi_s += 1;
            }
            var slow_cnt: i64 = 0;
            var pi_c:     i64 = 0;
            while pi_c < prof_entries.len {
                if prof_entries[pi_c].elapsed_us >= 50000 { slow_cnt += 1; }
                pi_c += 1;
            }
            out.append(",\"profile\":{\"total_us\":");
            sh_append_i64(out, prof_total_us);
            out.append(",\"slow_threshold_us\":50000,\"slow_count\":");
            sh_append_i64(out, slow_cnt);
            out.append(",\"obligations\":[");
            pi_c = 0;
            while pi_c < prof_entries.len {
                let pe = prof_entries[pi_c];
                if pi_c > 0 { out.push(','); }
                out.append("{\"function\":");
                bce_json_append(out, ast_str(g_ast_fns[pe.fn_id as i64].qname));
                out.append(",\"line\":");
                sh_append_i64(out, pe.line);
                out.append(",\"tier\":");
                bce_json_append(out, vsmt_tier_str(pe.tier));
                out.append(",\"elapsed_us\":");
                sh_append_i64(out, pe.elapsed_us);
                out.append(",\"cubes\":");
                sh_append_i64(out, pe.cubes);
                out.append(",\"vars\":");
                sh_append_i64(out, pe.vars);
                out.append(",\"fm_rows\":");
                sh_append_i64(out, pe.fm_rows);
                out.append(",\"quant_insts\":");
                sh_append_i64(out, pe.quants);
                out.append(",\"cached\":");
                out.append(if pe.cached { "true" } else { "false" });
                out.append(",\"slow\":");
                out.append(if pe.elapsed_us >= 50000 { "true}" } else { "false}" });
                pi_c += 1;
            }
            out.append("]}");
        }
        out.append(",\"freeze_ok\":");
        out.append(if freeze_ok { "true" } else { "false" });
        if freeze_written {
            out.append(",\"freeze_written\":");
            bce_json_append(out, freeze_path);
        }
        if sarif_written {
            out.append(",\"sarif_written\":");
            bce_json_append(out, sarif_path);
        }
        if cert_written {
            out.append(",\"proof_cert_written\":");
            bce_json_append(out, cert_path);
        }
        if g_sh_verify_emit_smt2.len > 0 {
            out.append(",\"smt2_emitted\":");
            sh_append_i64(out, cnt_smt2_emitted);
        }
        if emit_bmc_path.len > 0 || opts.bmc_mode {
            out.append(",\"bmc_unwind\":");
            sh_append_i64(out, opts.bmc_unwind);
            out.append(",\"bmc_harnesses\":");
            sh_append_i64(out, bmc_fns);
            if emit_bmc_path.len > 0 && bmc_written {
                out.append(",\"bmc_harness_path\":");
                bce_json_append(out, emit_bmc_path);
            }
            if opts.bmc_mode {
                out.append(",\"bmc_engine\":");
                bce_json_append(out, bmc_engine[..]);
                out.append(",\"bmc_tier\":");
                bce_json_append(out, if bmc_status == 1 { "Bounded-Checked" } else if bmc_status == 3 { "Unknown" } else { "Counterexample" });
            }
        }
        out.append("},\"escape_hatches\":");
        bce_json_append(out, freeze_errs[..]);
        out.append(",\"assumed_ffi\":[");
        var pfi: i64 = 0;
        while pfi < prog_ffi.len {
            let ef = g_ast_fns[prog_ffi[pfi] as i64];
            if pfi > 0 { out.push(','); }
            out.append("{\"tier\":\"Assumed (FFI)\",\"name\":");
            bce_json_append(out, ast_str(ef.qname));
            out.append(",\"line\":");
            sh_append_i64(out, ef.line);
            out.push('}');
            pfi += 1;
        }
        out.append("],\"functions\":[");
        out.append(body_out[..]);
        out.append("]}\n");
    } else {
        if empty_scope { out.append("error: no proof obligations for --only prefix\n"); }
        out.append(body_out[..]);
        if prog_ffi.len > 0 {
            out.append("assumed_ffi:\n");
            var pfi: i64 = 0;
            while pfi < prog_ffi.len {
                let ef = g_ast_fns[prog_ffi[pfi] as i64];
                out.append("  [Assumed (FFI)] extern fn ");
                out.append(ast_str(ef.qname));
                out.push('\n');
                pfi += 1;
            }
        }
        if freeze_errs.len > 0 {
            out.append(freeze_errs[..]);
        }
        if freeze_written {
            out.append("freeze: wrote ");
            out.append(freeze_path);
            out.push('\n');
        }
        if sarif_written {
            out.append("sarif: wrote ");
            out.append(sarif_path);
            out.push('\n');
        }
        if cert_written {
            out.append("proof-cert: wrote ");
            out.append(cert_path);
            out.push('\n');
        }
        if opts.cross_check {
            out.append("cross-check: checked=");
            sh_append_i64(out, cnt_cross_checked);
            out.append(" disagreements=");
            sh_append_i64(out, cnt_cross_disagree);
            out.push('\n');
        }
        if opts.show_stats {
            out.append("stats: functions=");
            sh_append_i64(out, sel_fns.len);
            out.append(" obligations=");
            sh_append_i64(out, total_obligations);
            out.append(" solver=");
            out.append(solver_label);
            out.push('\n');
        }
        if opts.show_profile {
            var pi_s: i64 = 1;
            while pi_s < prof_entries.len {
                let key_p = prof_entries[pi_s];
                var pj_s = pi_s - 1;
                while pj_s >= 0 && prof_entries[pj_s].elapsed_us < key_p.elapsed_us {
                    prof_entries[pj_s + 1] = prof_entries[pj_s];
                    pj_s -= 1;
                }
                prof_entries[pj_s + 1] = key_p;
                pi_s += 1;
            }
            out.append("profile: total_us=");
            sh_append_i64(out, prof_total_us);
            out.append(" obligations=");
            sh_append_i64(out, prof_entries.len);
            out.push('\n');
            var pi_c: i64 = 0;
            while pi_c < prof_entries.len {
                let pe = prof_entries[pi_c];
                out.append("  ");
                out.append(ast_str(g_ast_fns[pe.fn_id as i64].qname));
                out.push(':');
                sh_append_i64(out, pe.line);
                out.append("  ");
                sh_append_i64(out, pe.elapsed_us);
                out.append("us  cubes=");
                sh_append_i64(out, pe.cubes);
                out.append(" vars=");
                sh_append_i64(out, pe.vars);
                out.append(" fm_rows=");
                sh_append_i64(out, pe.fm_rows);
                out.append(" quants=");
                sh_append_i64(out, pe.quants);
                if pe.cached { out.append(" [cached]"); }
                if pe.elapsed_us >= 50000 { out.append(" [SLOW >= 50ms]"); }
                out.push('\n');
                pi_c += 1;
            }
        }
        if g_sh_verify_emit_smt2.len > 0 {
            out.append("smt2: emitted ");
            sh_append_i64(out, cnt_smt2_emitted);
            out.append(" file(s) -> ");
            out.append(g_sh_verify_emit_smt2[..]);
            out.push('\n');
        }
        if emit_bmc_path.len > 0 && bmc_written {
            out.append("bmc: wrote C11 harness (");
            sh_append_i64(out, bmc_fns);
            out.append(" fn(s), unwind=");
            sh_append_i64(out, opts.bmc_unwind);
            out.append(") -> ");
            out.append(emit_bmc_path);
            out.push('\n');
        }
        if opts.bmc_mode {
            out.append("bmc: ");
            if bmc_status == 1 {
                out.append("[Bounded-Checked (");
                out.append(bmc_engine[..]);
                out.append(", unwind=");
                sh_append_i64(out, opts.bmc_unwind);
                out.append(")] ");
                out.append(bmc_detail[..]);
                out.push('\n');
            } else if bmc_status == 3 {
                out.append("[Unknown (");
                out.append(bmc_engine[..]);
                out.append(")] ");
                out.append(bmc_detail[..]);
                out.push('\n');
            } else {
                out.append("[Counterexample (");
                out.append(bmc_engine[..]);
                out.append(")] ");
                out.append(bmc_detail[..]);
                out.push('\n');
            }
        }
        out.append("summary: compiler_proved=");
        sh_append_i64(out, cnt_comp_proved);
        out.append(" smt_verified=");
        sh_append_i64(out, cnt_smt_verified);
        if cnt_bmc_checked > 0 {
            out.append(" bounded_checked=");
            sh_append_i64(out, cnt_bmc_checked);
        }
        out.append(" cached=");
        sh_append_i64(out, cnt_cached);
        out.append(" counterexamples=");
        sh_append_i64(out, cnt_cex);
        out.append(" vacuous=");
        sh_append_i64(out, cnt_vacuous);
        out.append(" weak_spec=");
        sh_append_i64(out, cnt_weak);
        out.append(" unknown=");
        sh_append_i64(out, cnt_unknown);
        out.append(" failed=");
        sh_append_i64(out, cnt_failed + undis_cf);
        out.append(" assumed_ffi=");
        sh_append_i64(out, prog_ffi.len);
        out.push('\n');
    }
    return if final_ok { 0 } else { 1 };
}

// Verify all `nowrap fn` functions are statically overflow-free using K's zero-dependency
// pure-K native prover (`vn_verify_nowrap_fn`). Records claims for `k claims`/`k verify`
// and pushes compile-time failures to `g_bce_cf_fails` so `k check`/`k build`/`k run` fail closed.
fn vsmt_check_nowrap_fns(record_claims: bool) {
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let f = g_ast_fns[fi];
        if (f.flags & FNF_NOWRAP) != 0 && f.body != NO_ID && (f.flags & (FNF_EXTERN | FNF_SPEC | FNF_SYNTH_MAIN)) == 0 {
            let fid = fi as u32;
            var fn_specs: u32[>..] = [];
            vsmt_collect_fn_specs(fid, fn_specs);
            var sp_i: i64 = 0;
            while sp_i < fn_specs.len {
                let sp = fn_specs[sp_i];
                var det: u8[>..] = [];
                let st = vn_verify_nowrap_fn(fid, sp, det);
                let ok = st == VSMT_SMT_VERIFIED;
                if record_claims {
                    g_bce_claim_checks.push(BceClaimCheck {
                        spec_id: sp,
                        fn_id:   fid,
                        fileidx: f.fileidx,
                        line:    f.line,
                        col:     f.col,
                        kind:    BCK_PROVE,
                        proven:  ok,
                        why:     ast_text_add(det[..]),
                    });
                }
                if !ok {
                    var msg: u8[>..] = "nowrap fn `";
                    msg.append(ast_str(f.qname));
                    msg.append("` overflow check failed: ");
                    msg.append(det[..]);
                    g_bce_cf_fails.push(BceKeptCheck {
                        fileidx: f.fileidx,
                        line:    f.line,
                        col:     f.col,
                        why:     ast_text_add(det[..]),
                        msg:     ast_text_add(msg[..]),
                    });
                    break;
                }
                sp_i += 1;
            }
        }
        fi += 1;
    }
}

// Automatically discharge BCE `ensures` failures during `k check`/`k build`/`k run` using K's
// zero-dependency built-in pure-K prover (`verify_native.k`). Runs ONLY when BCE's linear
// domain could not prove an `ensures` clause, and fails closed on Counterexample/Vacuous/Weak-Spec/Unknown.
fn vsmt_discharge_bce_ensures_with_native(discharge_ensures: bool) {
    if g_bce_cf_fails.len == 0 { return; }
    var keep: BceKeptCheck[>..] = [];
    var i:    i64               = 0;
    while i < g_bce_cf_fails.len {
        let cf = g_bce_cf_fails[i];
        let msg = ast_str(cf.msg);
        var discharged = false;
        if discharge_ensures && sh_find_sub(msg, 0, "ensures ") >= 0 && sh_find_sub(msg, 0, "failed:") >= 0 {
            var fi: i64 = 0;
            while fi < g_ast_fns.len && !discharged {
                let f = g_ast_fns[fi];
                if f.contracts_len > 0 && f.fileidx == cf.fileidx && (f.flags & (FNF_EXTERN | FNF_SPEC)) == 0 {
                    var ci: u32 = 0;
                    while ci < f.contracts_len {
                        let ct = g_ast_contracts[(f.contracts_off + ci) as i64];
                        if ct.is_ensures && ct.line == cf.line {
                            var fn_specs: u32[>..] = [];
                            vsmt_collect_fn_specs(fi as u32, fn_specs);
                            if fn_specs.len > 0 {
                                var all_ok = true;
                                var sp_i: i64 = 0;
                                while sp_i < fn_specs.len {
                                    var det: u8[>..] = [];
                                    var cex: u8[>..] = [];
                                    let st = vn_verify_ensure_clause(fi as u32, fn_specs[sp_i], ct, false, det, cex);
                                    if st != VSMT_SMT_VERIFIED { all_ok = false; break; }
                                    sp_i += 1;
                                }
                                if all_ok { discharged = true; }
                            }
                            break;
                        }
                        ci += 1;
                    }
                }
                fi += 1;
            }
        } else if (sh_find_sub(msg, 0, "struct ") >= 0 && sh_find_sub(msg, 0, " invariant ") >= 0 && sh_find_sub(msg, 0, "failed:") >= 0) ||
                  sh_find_sub(msg, 0, "call aliases arguments required to be ") >= 0 {
            let is_alias = sh_find_sub(msg, 0, "call aliases arguments required to be ") >= 0;
            var best_fi:   i64 = -1;
            var best_line: i64 = -1;
            var fi:        i64 = 0;
            while fi < g_ast_fns.len {
                let f = g_ast_fns[fi];
                if f.fileidx == cf.fileidx && (f.flags & (FNF_EXTERN | FNF_SPEC)) == 0 && f.body != NO_ID && f.line <= cf.line && f.line > best_line {
                    best_fi = fi;
                    best_line = f.line;
                }
                fi += 1;
            }
            if best_fi >= 0 {
                var fn_specs: u32[>..] = [];
                vsmt_collect_fn_specs(best_fi as u32, fn_specs);
                if fn_specs.len > 0 {
                    var all_ok = true;
                    var sp_i: i64 = 0;
                    while sp_i < fn_specs.len {
                        var det: u8[>..] = [];
                        let st = vn_verify_nowrap_fn(best_fi as u32, fn_specs[sp_i], det);
                        if st != VSMT_SMT_VERIFIED { all_ok = false; break; }
                        sp_i += 1;
                    }
                    if all_ok {
                        discharged = true;
                        var ci2: i64 = 0;
                        while ci2 < g_bce_claim_checks.len {
                            let is_match = if is_alias {
                                g_bce_claim_checks[ci2].kind == BCK_REQUIRE &&
                                sh_find_sub(ast_str(g_bce_claim_checks[ci2].why), 0, "aliases") >= 0
                            } else {
                                g_bce_claim_checks[ci2].kind == BCK_INVARIANT
                            };
                            if is_match && !g_bce_claim_checks[ci2].proven &&
                               g_bce_claim_checks[ci2].fileidx == cf.fileidx && g_bce_claim_checks[ci2].line == cf.line {
                                g_bce_claim_checks[ci2].proven = true;
                            }
                            ci2 += 1;
                        }
                    }
                }
            }
        }
        if !discharged { keep.push(cf); }
        i += 1;
    }
    if keep.len < g_bce_cf_fails.len {
        g_bce_cf_fails.clear();
        var ki: i64 = 0;
        while ki < keep.len { g_bce_cf_fails.push(keep[ki]); ki += 1; }
    }
}
