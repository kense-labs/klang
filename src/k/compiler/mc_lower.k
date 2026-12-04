// Pure-K native AArch64 AST-to-machine-code backend (Milestone 5 Phase 1).
// Compiles typechecked, optimized, BCE-verified K AST directly into standalone
// Apple Silicon ARM64 Mach-O executables via mc_arm64.k + mc_macho.k:
// ZERO C emission, ZERO clang/gcc/cl, ZERO ld, ZERO codesign, ZERO C runtime headers.

import strutil;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .bce_terms;
import .mc_arm64;
import .mc_macho;

const MC_SC_PLAIN: u8 = 0;
const MC_SC_FN:    u8 = 1;
const MC_SC_LOOP:  u8 = 2;
const MC_SC_BLOCK: u8 = 3;
const MC_SC_IB:    u8 = 4;

struct McScope {
    kind:       u8  = MC_SC_PLAIN,
    brk_lbl:    u32 = NO_ID,
    cnt_lbl:    u32 = NO_ID,
    ib_fn:      u32 = NO_ID,
    defer_base: i64 = 0,
    val_slot:   i64 = 0,
    val_ty:     u32 = NO_ID,
}

// Public output buffers consumed by cli_main.k when `--backend=native` is active.
var g_mc_bin_out: u8[>..] = [];
var g_mc_err:     u8[>..] = [];
var g_mc_failed:  bool    = false;

// Lowering state (flat global arenas — §7.8 recursion-safe)
var g_mc_var_off:      i64[>..<]     = [];
var g_mc_var_kind:     u8[>..<]      = []; // 0=unset, 1=local_val, 2=local_ptr(param by-addr), 3=global_bss
var g_mc_spec_lbl:     u32[>..<]     = []; // label per SpecId (NO_ID = not live)
var g_mc_live_specs:   u32[>..<]     = [];
var g_mc_scopes:       McScope[>..<] = [];
var g_mc_defers:       u32[>..<]     = [];
var g_mc_call_args:    u32[>..<]     = [];
var g_mc_cur_spec:     u32           = NO_ID;
var g_mc_cur_epilogue: u32           = NO_ID;
var g_mc_cur_ret_slot: i64           = 0;  // fp-relative slot saving caller's x8 indirect return pointer
var g_mc_frame_bytes:  i64           = 0;  // positive size of locals+temps below x29

// Imported libSystem.B.dylib symbol indices
var g_mc_imp_write:    u32 = 0;
var g_mc_imp_exit:     u32 = 0;
var g_mc_imp_malloc:   u32 = 0;
var g_mc_imp_realloc:  u32 = 0;
var g_mc_imp_free:     u32 = 0;
var g_mc_imp_memcpy:   u32 = 0;
var g_mc_imp_memmove:  u32 = 0;
var g_mc_imp_memset:   u32 = 0;
var g_mc_imp_snprintf: u32 = 0;

// In-binary pure-K AArch64 runtime helper labels
var g_mc_rt_write_all:    u32 = NO_ID;
var g_mc_rt_print_str:    u32 = NO_ID;
var g_mc_rt_print_nl:     u32 = NO_ID;
var g_mc_rt_print_u64:    u32 = NO_ID;
var g_mc_rt_print_i64:    u32 = NO_ID;
var g_mc_rt_print_bool:   u32 = NO_ID;
var g_mc_rt_print_f64:    u32 = NO_ID;
var g_mc_rt_abort:        u32 = NO_ID;
var g_mc_rt_vec_ensure:   u32 = NO_ID;
var g_mc_rt_slice_eq:     u32 = NO_ID;
var g_mc_rt_init_globals: u32 = NO_ID;

// Rodata offsets for runtime strings
var g_mc_ro_nl:       i64 = 0;
var g_mc_ro_true:     i64 = 0;
var g_mc_ro_false:    i64 = 0;
var g_mc_ro_f64_fmt:  i64 = 0;
var g_mc_ro_err_pfx:  i64 = 0;
var g_mc_ro_err_oob:  i64 = 0;
var g_mc_ro_err_div0: i64 = 0;
var g_mc_ro_err_asrt: i64 = 0;

fn mc_fail(fileidx: i32, line: u32, msg: const u8[:]) {
    if g_mc_failed { return; }
    g_mc_failed = true;
    g_mc_err.clear();
    if fileidx >= 0 && fileidx < g_prog_files.len {
        g_mc_err.append(ast_str(g_prog_files[fileidx as i64].path));
        if line > 0 {
            g_mc_err.push(':');
            sh_append_i64(g_mc_err, line);
        }
        g_mc_err.append(": ");
    }
    g_mc_err.append("error: native backend: ");
    g_mc_err.append(msg);
    g_mc_err.push('\n');
}

// ---- Type Sizing & Layout (100% decoupled from C codegen) ------------------

fn mc_int_bytes(sto: i8) -> i64 {
    if sto == IS_I8 || sto == IS_U8 { return 1; }
    if sto == IS_I16 || sto == IS_U16 { return 2; }
    if sto == IS_I32 || sto == IS_U32 { return 4; }
    8
}

fn mc_int_signed(sto: i8) -> bool {
    sto >= IS_I8 && sto <= IS_I64
}

fn mc_is_flt(tid: u32) -> bool {
    tid != NO_ID && g_ast_types[tid as i64].kind == TY_FLT
}

fn mc_is_f32(tid: u32) -> bool {
    tid != NO_ID && g_ast_types[tid as i64].kind == TY_FLT && g_ast_types[tid as i64].storage == FS_F32
}

fn mc_is_void(tid: u32) -> bool {
    tid == NO_ID || g_ast_types[tid as i64].kind == TY_VOID
}

fn mc_is_scalar(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let k = g_ast_types[tid as i64].kind;
    k == TY_INT || k == TY_FLT || k == TY_BOOL || k == TY_REF
}

fn mc_is_growable(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let t = g_ast_types[tid as i64];
    t.kind == TY_ARRAY && (t.akind == AK_GROW || t.akind == AK_GROWSHRINK || t.akind == AK_VAR)
}

fn mc_arr_count(tid: u32) -> i64 {
    let det = g_ast_types[tid as i64].detail_id as i64;
    if det >= 0 && det < g_tc_ty_size.len && g_tc_ty_size[det] >= 0 { return g_tc_ty_size[det]; }
    0
}

fn mc_align_up(v: i64, al: i64) -> i64 {
    let a = if al > 1 { al } else { 1 };
    let r = v % a;
    if r == 0 { v } else { v + (a - r) }
}

recursive fn mc_find_sinst(tid: u32) -> u32 {
    if tid < g_tc_ty_inst.len && g_tc_ty_inst[tid as i64] != NO_ID {
        return g_tc_ty_inst[tid as i64];
    }
    let t = g_ast_types[tid as i64];
    var cur = g_tc_st_insts[t.sub as i64];
    while cur != NO_ID {
        let inst = g_tc_sinsts[cur as i64];
        if inst.args_len == t.args_len { return cur; }
        cur = inst.next_inst;
    }
    NO_ID
}

recursive fn mc_find_einst(tid: u32) -> u32 {
    if tid < g_tc_ty_inst.len && g_tc_ty_inst[tid as i64] != NO_ID {
        return g_tc_ty_inst[tid as i64];
    }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_VARIANT {
        return mc_find_einst(t.sub);
    }
    var cur = g_tc_en_insts[t.sub as i64];
    while cur != NO_ID {
        let inst = g_tc_einsts[cur as i64];
        if inst.args_len == t.args_len { return cur; }
        cur = inst.next_inst;
    }
    NO_ID
}

recursive fn mc_type_align(tid: u32) -> i64 {
    if tid == NO_ID { return 1; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT { return mc_int_bytes(t.storage); }
    if t.kind == TY_FLT { return if t.storage == FS_F32 { 4 } else { 8 }; }
    if t.kind == TY_BOOL || t.kind == TY_VOID { return 1; }
    if t.kind == TY_REF || t.kind == TY_SLICE || t.kind == TY_ENUM { return 8; }
    if t.kind == TY_ARRAY {
        if t.akind == AK_FIXED { return mc_type_align(t.sub); }
        return 8;
    }
    if t.kind == TY_STRUCT {
        let si = mc_find_sinst(tid);
        if si == NO_ID { return 8; }
        let inst = g_tc_sinsts[si as i64];
        var al: i64 = 1;
        var i:  u32 = 0;
        while i < inst.ftypes_len {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            if ft != NO_ID {
                let fa = mc_type_align(ft);
                if fa > al { al = fa; }
            }
            i += 1;
        }
        return al;
    }
    8
}

recursive fn mc_type_size(tid: u32) -> i64 {
    if tid == NO_ID { return 0; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_VOID { return 0; }
    if t.kind == TY_BOOL { return 1; }
    if t.kind == TY_INT { return mc_int_bytes(t.storage); }
    if t.kind == TY_FLT { return if t.storage == FS_F32 { 4 } else { 8 }; }
    if t.kind == TY_REF { return 8; }
    if t.kind == TY_SLICE { return 16; }
    if t.kind == TY_ARRAY {
        if t.akind == AK_FIXED {
            return mc_arr_count(tid) * mc_type_size(t.sub);
        }
        if t.akind == AK_LIMITED {
            return mc_align_up(mc_arr_count(tid) * mc_type_size(t.sub), 8) + 8;
        }
        return 24; // { ptr: u64, len: i64, cap: i64 }
    }
    if t.kind == TY_STRUCT {
        let si = mc_find_sinst(tid);
        if si == NO_ID { return 8; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var off:    i64 = 0;
        var max_al: i64 = 1;
        var i:      u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if f.is_pad {
                if f.pad_size > 0 { off += f.pad_size; }
            } else {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                let fa = mc_type_align(ft);
                if fa > max_al { max_al = fa; }
                off = mc_align_up(off, fa);
                off += mc_type_size(ft);
            }
            i += 1;
        }
        let sz = mc_align_up(off, max_al);
        return if sz > 0 { sz } else { 1 };
    }
    if t.kind == TY_ENUM {
        let ei = mc_find_einst(tid);
        if ei == NO_ID { return 8; }
        let ein = g_tc_einsts[ei as i64];
        var max_pay: i64 = 0;
        var vi:      u32 = 0;
        while vi < ein.vft_len {
            let run = g_tc_vruns[(ein.vft_off + vi) as i64];
            var pay: i64 = 0;
            var fi:  u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID {
                    let fa = mc_type_align(ft);
                    pay = mc_align_up(pay, fa) + mc_type_size(ft);
                }
                fi += 1;
            }
            if pay > max_pay { max_pay = pay; }
            vi += 1;
        }
        return mc_align_up(8 + max_pay, 8);
    }
    if t.kind == TY_VARIANT {
        let ei = mc_find_einst(tid);
        if ei == NO_ID { return 0; }
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var pay: i64 = 0;
        var fi:  u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID {
                let fa = mc_type_align(ft);
                pay = mc_align_up(pay, fa) + mc_type_size(ft);
            }
            fi += 1;
        }
        return mc_align_up(pay, 8);
    }
    8
}

// Returns byte offset and field TypeId for field index `fi` in TY_STRUCT or TY_VARIANT.
recursive fn mc_field_offset(tid: u32, target_fi: i32) -> i64, u32 {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_VARIANT {
        let ei = mc_find_einst(tid);
        if ei == NO_ID { return 0, NO_ID; }
        let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + t.variant_idx) as i64];
        var off: i64 = 0;
        var fi:  u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID {
                let fa = mc_type_align(ft);
                off = mc_align_up(off, fa);
                if (fi as i32) == target_fi { return off, ft; }
                off += mc_type_size(ft);
            }
            fi += 1;
        }
        return 0, NO_ID;
    }
    let si = mc_find_sinst(tid);
    if si == NO_ID { return 0, NO_ID; }
    let inst = g_tc_sinsts[si as i64];
    let st = g_ast_structs[inst.st_id as i64];
    var off: i64 = 0;
    var i:   u32 = 0;
    while i < st.fields_len {
        let f = g_ast_fields[(st.fields_off + i) as i64];
        if f.is_pad {
            if f.pad_size > 0 { off += f.pad_size; }
        } else {
            let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
            let fa = mc_type_align(ft);
            off = mc_align_up(off, fa);
            if (i as i32) == target_fi { return off, ft; }
            off += mc_type_size(ft);
        }
        i += 1;
    }
    return 0, NO_ID;
}

fn mc_f64_bits(v: f64) -> u64 {
    var a: f64[1] = [v];
    let b = bytes_of(a);
    var u: u64 = 0;
    for i in 0..8 { u |= (b[i] as u64) << ((i * 8) as u64); }
    u
}

fn mc_f32_bits(v: f32) -> u32 {
    var a: f32[1] = [v];
    let b = bytes_of(a);
    var u: u32 = 0;
    for i in 0..4 { u |= (b[i] as u32) << ((i * 8) as u32); }
    u
}

// Allocate stack slot in current function frame; returns negative fp_off from x29.
fn mc_alloc_slot(size: i64, align: i64) -> i64 {
    let al = if align > 8 { align } else { 8 };
    let sz = if size > 0 { size } else { 8 };
    g_mc_frame_bytes = mc_align_up(g_mc_frame_bytes + sz, al);
    -g_mc_frame_bytes
}

// ---- Low-level ARM64 Data Movement Helpers ---------------------------------

fn mc_narrow_int(reg: u32, sto: i8) {
    if sto == IS_I8 { a64_sxtb(reg, reg); }
    else if sto == IS_I16 { a64_sxth(reg, reg); }
    else if sto == IS_I32 { a64_sxtw(reg, reg); }
    else if sto == IS_U8 { a64_uxtb(reg, reg); }
    else if sto == IS_U16 { a64_uxth(reg, reg); }
    else if sto == IS_U32 { a64_uxtw(reg, reg); }
}

fn mc_load_scalar_at(rt: u32, base: u32, off: i64, tid: u32) {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT {
        a64_ld_mem(rt, base, off, mc_int_bytes(t.storage), mc_int_signed(t.storage));
    } else if t.kind == TY_FLT {
        a64_ld_mem(rt, base, off, if t.storage == FS_F32 { 4 } else { 8 }, false);
    } else if t.kind == TY_BOOL {
        a64_ld_mem(rt, base, off, 1, false);
    } else {
        a64_ld_mem(rt, base, off, 8, false);
    }
}

fn mc_store_scalar_at(rt: u32, base: u32, off: i64, tid: u32) {
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT {
        a64_st_mem(rt, base, off, mc_int_bytes(t.storage));
    } else if t.kind == TY_FLT {
        a64_st_mem(rt, base, off, if t.storage == FS_F32 { 4 } else { 8 });
    } else if t.kind == TY_BOOL {
        a64_st_mem(rt, base, off, 1);
    } else {
        a64_st_mem(rt, base, off, 8);
    }
}

// Copy `nbytes` from [src_reg] to [dst_reg]; may clobber X0..X3, X16, X17.
fn mc_emit_memcpy(dst_reg: u32, src_reg: u32, nbytes: i64) {
    if nbytes <= 0 { return; }
    if nbytes <= 32 {
        if dst_reg != R_X9 { a64_mov(R_X9, dst_reg); }
        if src_reg != R_X10 { a64_mov(R_X10, src_reg); }
        var off: i64 = 0;
        while off + 8 <= nbytes {
            a64_ld_mem(R_X11, R_X10, off, 8, false);
            a64_st_mem(R_X11, R_X9, off, 8);
            off += 8;
        }
        while off + 4 <= nbytes {
            a64_ld_mem(R_X11, R_X10, off, 4, false);
            a64_st_mem(R_X11, R_X9, off, 4);
            off += 4;
        }
        while off < nbytes {
            a64_ld_mem(R_X11, R_X10, off, 1, false);
            a64_st_mem(R_X11, R_X9, off, 1);
            off += 1;
        }
        return;
    }
    if dst_reg != R_X0 {
        if src_reg == R_X0 { a64_mov(R_X10, R_X0); a64_mov(R_X0, dst_reg); a64_mov(R_X1, R_X10); }
        else { a64_mov(R_X0, dst_reg); if src_reg != R_X1 { a64_mov(R_X1, src_reg); } }
    } else if src_reg != R_X1 {
        a64_mov(R_X1, src_reg);
    }
    a64_mov_i64(R_X2, nbytes);
    a64_bl_import(g_mc_imp_memcpy);
}

// Zero-fill `nbytes` at [dst_reg]; may clobber X0..X2, X9, X16.
fn mc_emit_zero(dst_reg: u32, nbytes: i64) {
    if nbytes <= 0 { return; }
    if nbytes <= 32 {
        if dst_reg != R_X9 { a64_mov(R_X9, dst_reg); }
        var off: i64 = 0;
        while off + 8 <= nbytes { a64_st_mem(R_XZR, R_X9, off, 8); off += 8; }
        while off + 4 <= nbytes { a64_st_mem(R_XZR, R_X9, off, 4); off += 4; }
        while off < nbytes { a64_st_mem(R_XZR, R_X9, off, 1); off += 1; }
        return;
    }
    if dst_reg != R_X0 { a64_mov(R_X0, dst_reg); }
    a64_mov_i64(R_X1, 0);
    a64_mov_i64(R_X2, nbytes);
    a64_bl_import(g_mc_imp_memset);
}

// ---- Pure-K In-Binary AArch64 Runtime Helpers ------------------------------

fn mc_emit_runtime_helpers() {
    g_mc_imp_write = mc_intern_import("_write");
    g_mc_imp_exit = mc_intern_import("_exit");
    g_mc_imp_malloc = mc_intern_import("_malloc");
    g_mc_imp_realloc = mc_intern_import("_realloc");
    g_mc_imp_free = mc_intern_import("_free");
    g_mc_imp_memcpy = mc_intern_import("_memcpy");
    g_mc_imp_memmove = mc_intern_import("_memmove");
    g_mc_imp_memset = mc_intern_import("_memset");
    g_mc_imp_snprintf = mc_intern_import("_snprintf");

    g_mc_ro_nl = mc_rodata_add("\n");
    g_mc_ro_true = mc_rodata_add("true");
    g_mc_ro_false = mc_rodata_add("false");
    g_mc_ro_f64_fmt = mc_rodata_add("%.15g");
    g_mc_ro_err_pfx = mc_rodata_add("klang runtime error: ");
    g_mc_ro_err_oob = mc_rodata_add("index out of bounds");
    g_mc_ro_err_div0 = mc_rodata_add("division by zero");
    g_mc_ro_err_asrt = mc_rodata_add("assertion failed");

    g_mc_rt_write_all = mc_new_label();
    g_mc_rt_print_str = mc_new_label();
    g_mc_rt_print_nl = mc_new_label();
    g_mc_rt_print_u64 = mc_new_label();
    g_mc_rt_print_i64 = mc_new_label();
    g_mc_rt_print_bool = mc_new_label();
    g_mc_rt_print_f64 = mc_new_label();
    g_mc_rt_abort = mc_new_label();
    g_mc_rt_vec_ensure = mc_new_label();
    g_mc_rt_slice_eq = mc_new_label();
    g_mc_rt_init_globals = mc_new_label();

    // 1. __k_rt_write_all(x0=fd, x1=ptr, x2=len)
    mc_bind_label(g_mc_rt_write_all);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_stp_pre(R_X21, R_X22, R_SP, -16);
    a64_mov(R_X19, R_X0); // fd
    a64_mov(R_X20, R_X1); // ptr
    a64_mov(R_X21, R_X2); // rem
    let wa_loop = mc_new_label();
    let wa_done = mc_new_label();
    mc_bind_label(wa_loop);
    a64_cmp_imm(R_X21, 0);
    a64_bcond_lbl(CC_LE, wa_done);
    a64_mov(R_X0, R_X19);
    a64_mov(R_X1, R_X20);
    a64_mov(R_X2, R_X21);
    a64_bl_import(g_mc_imp_write);
    a64_cmp_imm(R_X0, 0);
    a64_bcond_lbl(CC_LE, wa_done);
    a64_add_reg(R_X20, R_X20, R_X0);
    a64_sub_reg(R_X21, R_X21, R_X0);
    a64_b_lbl(wa_loop);
    mc_bind_label(wa_done);
    a64_ldp_post(R_X21, R_X22, R_SP, 16);
    a64_ldp_post(R_X19, R_X20, R_SP, 16);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();

    // 2. __k_rt_print_str(x0=ptr, x1=len)
    mc_bind_label(g_mc_rt_print_str);
    a64_mov(R_X2, R_X1);
    a64_mov(R_X1, R_X0);
    a64_mov_i64(R_X0, 1);
    a64_b_lbl(g_mc_rt_write_all);

    // 3. __k_rt_print_nl()
    mc_bind_label(g_mc_rt_print_nl);
    a64_mov_i64(R_X0, 1);
    a64_adrp_add(R_X1, REL_RODATA, g_mc_ro_nl);
    a64_mov_i64(R_X2, 1);
    a64_b_lbl(g_mc_rt_write_all);

    // 4. __k_rt_print_u64(x0=val)
    mc_bind_label(g_mc_rt_print_u64);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_sub_imm(R_SP, R_SP, 32, false);
    // x1 = end ptr (sp + 32), x2 = cur ptr, x3 = 10
    a64_add_imm(R_X1, R_SP, 32, false);
    a64_mov(R_X2, R_X1);
    a64_mov_i64(R_X3, 10);
    let pu_loop = mc_new_label();
    mc_bind_label(pu_loop);
    a64_udiv(R_X4, R_X0, R_X3);          // q = val / 10
    a64_msub(R_X5, R_X4, R_X3, R_X0);    // r = val - q*10
    a64_add_imm(R_X5, R_X5, 48, false);  // '0' + r
    a64_sub_imm(R_X2, R_X2, 1, false);
    a64_st_mem(R_X5, R_X2, 0, 1);
    a64_mov(R_X0, R_X4);
    a64_cbnz_lbl(R_X0, pu_loop);
    a64_sub_reg(R_X2, R_X1, R_X2);       // len = end - cur -> oops keep cur!
    // Recompute cleanly: cur = end - len
    a64_sub_reg(R_X1, R_X1, R_X2);       // ptr = cur
    a64_mov_i64(R_X0, 1);
    a64_bl_lbl(g_mc_rt_write_all);
    a64_mov_sp(R_SP, R_X29);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();

    // 5. __k_rt_print_i64(x0=val)
    mc_bind_label(g_mc_rt_print_i64);
    let pi_pos = mc_new_label();
    a64_cmp_imm(R_X0, 0);
    a64_bcond_lbl(CC_GE, pi_pos);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_neg(R_X19, R_X0); // unsigned magnitude (works even for INT64_MIN!)
    // Write '-' from stack
    a64_sub_imm(R_SP, R_SP, 16, false);
    a64_mov_i64(R_X9, 45); // '-'
    a64_st_mem(R_X9, R_SP, 0, 1);
    a64_mov_i64(R_X0, 1);
    a64_mov_sp(R_X1, R_SP);
    a64_mov_i64(R_X2, 1);
    a64_bl_lbl(g_mc_rt_write_all);
    a64_add_imm(R_SP, R_SP, 16, false);
    a64_mov(R_X0, R_X19);
    a64_bl_lbl(g_mc_rt_print_u64);
    a64_ldp_post(R_X19, R_X20, R_SP, 16);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();
    mc_bind_label(pi_pos);
    a64_b_lbl(g_mc_rt_print_u64);

    // 6. __k_rt_print_bool(x0=val)
    mc_bind_label(g_mc_rt_print_bool);
    let pb_false = mc_new_label();
    a64_cbz_lbl(R_X0, pb_false);
    a64_mov_i64(R_X0, 1);
    a64_adrp_add(R_X1, REL_RODATA, g_mc_ro_true);
    a64_mov_i64(R_X2, 4);
    a64_b_lbl(g_mc_rt_write_all);
    mc_bind_label(pb_false);
    a64_mov_i64(R_X0, 1);
    a64_adrp_add(R_X1, REL_RODATA, g_mc_ro_false);
    a64_mov_i64(R_X2, 5);
    a64_b_lbl(g_mc_rt_write_all);

    // 7. __k_rt_print_f64(x0=f64_bits) — uses Apple ARM64 variadic ABI (vararg on [sp+0])
    mc_bind_label(g_mc_rt_print_f64);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_sub_imm(R_SP, R_SP, 80, false);
    a64_str64_uoff(R_X0, R_SP, 0);          // vararg 0: double bits on stack
    a64_add_imm(R_X0, R_SP, 16, false);     // buf[64]
    a64_mov_i64(R_X1, 64);
    a64_adrp_add(R_X2, REL_RODATA, g_mc_ro_f64_fmt);
    a64_bl_import(g_mc_imp_snprintf);
    let pf_done = mc_new_label();
    a64_cmp_imm(R_X0, 0);
    a64_bcond_lbl(CC_LE, pf_done);
    a64_mov(R_X2, R_X0);
    a64_mov_i64(R_X0, 1);
    a64_add_imm(R_X1, R_SP, 16, false);
    a64_bl_lbl(g_mc_rt_write_all);
    mc_bind_label(pf_done);
    a64_mov_sp(R_SP, R_X29);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();

    // 8. __k_rt_abort(x0=msg_ptr, x1=msg_len)
    mc_bind_label(g_mc_rt_abort);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_mov(R_X19, R_X0);
    a64_mov(R_X20, R_X1);
    a64_mov_i64(R_X0, 2);
    a64_adrp_add(R_X1, REL_RODATA, g_mc_ro_err_pfx);
    a64_mov_i64(R_X2, 21);
    a64_bl_lbl(g_mc_rt_write_all);
    a64_mov_i64(R_X0, 2);
    a64_mov(R_X1, R_X19);
    a64_mov(R_X2, R_X20);
    a64_bl_lbl(g_mc_rt_write_all);
    a64_mov_i64(R_X0, 2);
    a64_adrp_add(R_X1, REL_RODATA, g_mc_ro_nl);
    a64_mov_i64(R_X2, 1);
    a64_bl_lbl(g_mc_rt_write_all);
    a64_mov_i64(R_X0, 1);
    a64_bl_import(g_mc_imp_exit);
    a64_ret();

    // 9. __k_rt_vec_ensure(x0=hdr_ptr, x1=elem_sz, x2=need_cap)
    // Header layout: +0 ptr (u64), +8 len (i64), +16 cap (i64)
    mc_bind_label(g_mc_rt_vec_ensure);
    a64_ld_mem(R_X9, R_X0, 16, 8, false); // cap
    let ve_ok = mc_new_label();
    a64_cmp_reg(R_X2, R_X9);
    a64_bcond_lbl(CC_LE, ve_ok);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_stp_pre(R_X21, R_X22, R_SP, -16);
    a64_mov(R_X19, R_X0); // hdr
    a64_mov(R_X20, R_X1); // elem_sz
    // new_cap = max(need_cap, max(8, cap * 2))
    a64_add_reg(R_X21, R_X9, R_X9);
    a64_mov_i64(R_X10, 8);
    let ve_c1 = mc_new_label();
    a64_cmp_reg(R_X21, R_X10);
    a64_bcond_lbl(CC_GE, ve_c1);
    a64_mov(R_X21, R_X10);
    mc_bind_label(ve_c1);
    let ve_c2 = mc_new_label();
    a64_cmp_reg(R_X21, R_X2);
    a64_bcond_lbl(CC_GE, ve_c2);
    a64_mov(R_X21, R_X2);
    mc_bind_label(ve_c2);
    a64_ld_mem(R_X0, R_X19, 0, 8, false); // old ptr (may be NULL)
    a64_mul(R_X1, R_X21, R_X20);          // total bytes
    a64_bl_import(g_mc_imp_realloc);
    a64_st_mem(R_X0, R_X19, 0, 8);
    a64_st_mem(R_X21, R_X19, 16, 8);
    a64_ldp_post(R_X21, R_X22, R_SP, 16);
    a64_ldp_post(R_X19, R_X20, R_SP, 16);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    mc_bind_label(ve_ok);
    a64_ret();

    // 10. __k_rt_slice_eq(x0=p1, x1=n1, x2=p2, x3=n2, x4=elem_sz) -> x0 (0 or 1)
    mc_bind_label(g_mc_rt_slice_eq);
    let se_no = mc_new_label();
    let se_yes = mc_new_label();
    let se_loop = mc_new_label();
    a64_cmp_reg(R_X1, R_X3);
    a64_bcond_lbl(CC_NE, se_no);
    a64_mul(R_X1, R_X1, R_X4); // total bytes
    a64_mov_i64(R_X5, 0);
    mc_bind_label(se_loop);
    a64_cmp_reg(R_X5, R_X1);
    a64_bcond_lbl(CC_GE, se_yes);
    a64_add_reg(R_X6, R_X0, R_X5);
    a64_add_reg(R_X7, R_X2, R_X5);
    a64_ld_mem(R_X9, R_X6, 0, 1, false);
    a64_ld_mem(R_X10, R_X7, 0, 1, false);
    a64_cmp_reg(R_X9, R_X10);
    a64_bcond_lbl(CC_NE, se_no);
    a64_add_imm(R_X5, R_X5, 1, false);
    a64_b_lbl(se_loop);
    mc_bind_label(se_yes);
    a64_mov_i64(R_X0, 1);
    a64_ret();
    mc_bind_label(se_no);
    a64_mov_i64(R_X0, 0);
    a64_ret();
}

// ---- Spec Reachability Collection ------------------------------------------

recursive fn mc_mark_spec_live(sp_id: u32) {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len { return; }
    if g_mc_spec_lbl[sp_id as i64] != NO_ID { return; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags & FNF_EXTERN) != 0 { return; }
    g_mc_spec_lbl[sp_id as i64] = mc_new_label();
    g_mc_live_specs.push(sp_id);
    if sp.body != NO_ID { mc_scan_calls_in(sp.body); }
}

recursive fn mc_scan_calls_in(nid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK || k == NK_EARLYBLOCK {
        var i: u32 = 0;
        while i < n.b { mc_scan_calls_in(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        mc_scan_calls_in(n.c);
        return;
    }
    if k == NK_IFEXPR {
        mc_scan_calls_in(n.a); mc_scan_calls_in(n.b); mc_scan_calls_in(n.c); return;
    }
    if k == NK_WHILE || k == NK_ASSIGN || k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR {
        mc_scan_calls_in(n.a); mc_scan_calls_in(n.b); return;
    }
    if k == NK_LOOPEXPR || k == NK_UNARY || k == NK_DOT || k == NK_ASCAST || k == NK_INCDEC ||
       k == NK_BREAK || k == NK_DEFER {
        mc_scan_calls_in(n.a); return;
    }
    if k == NK_SLICEEXPR {
        mc_scan_calls_in(n.a); mc_scan_calls_in(n.b); mc_scan_calls_in(n.c); return;
    }
    if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b { mc_scan_calls_in(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        return;
    }
    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len { mc_scan_calls_in(g_ast_node_ids[(vd.inits_off + i) as i64]); i += 1; }
        return;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        mc_scan_calls_in(fd.iter); mc_scan_calls_in(fd.body); return;
    }
    if k == NK_MATCHEXPR {
        mc_scan_calls_in(n.a);
        var ai: u32 = 0;
        while ai < n.c {
            mc_scan_calls_in(g_ast_arms[(n.b + ai) as i64].body);
            ai += 1;
        }
        return;
    }
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        var i: u32 = 0;
        while i < sl.inits_len { mc_scan_calls_in(g_ast_inits[(sl.inits_off + i) as i64].val); i += 1; }
        mc_scan_calls_in(sl.spread);
        return;
    }
    if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG0) != 0 { mc_scan_calls_in(n.a); }
        else {
            var i: u32 = 0;
            while i < n.b { mc_scan_calls_in(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        }
        return;
    }
    if k == NK_CALL {
        mc_scan_calls_in(n.a);
        let cd = g_ast_calls[n.b as i64];
        var i: u32 = 0;
        while i < cd.args_len { mc_scan_calls_in(g_ast_node_ids[(cd.args_off + i) as i64]); i += 1; }
        if bce_has_cinfo(nid) {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.spec_id != NO_ID { mc_mark_spec_live(ci.spec_id); }
            var di: u32 = 0;
            while di < ci.dispatch_len {
                mc_mark_spec_live(g_tc_spec_ids[(ci.dispatch_off + di) as i64]);
                di += 1;
            }
            if ci.fv_body != NO_ID { mc_scan_calls_in(ci.fv_body); }
        } else if g_tc_nsym[nid as i64] != NO_ID && g_tc_nbi[nid as i64] == B_NONE {
            mc_mark_spec_live(g_tc_nsym[nid as i64]);
        }
        return;
    }
    if k == NK_INLINEBLOCK {
        mc_scan_calls_in(n.c);
    }
}

// ---- Variable & Array-View Address Helpers ---------------------------------

fn mc_ensure_local_slot(vid: u32) -> i64 {
    let idx = vid as i64;
    if g_mc_var_kind[idx] != 0 { return g_mc_var_off[idx]; }
    let ty = g_tc_vars[idx].type_id;
    let sz = mc_type_size(ty);
    let al = mc_type_align(ty);
    let off = mc_alloc_slot(sz, al);
    g_mc_var_off[idx] = off;
    g_mc_var_kind[idx] = 1;
    off
}

// Load address of variable `vid` into `rd` (for ref-param slot, loads pointer stored in slot).
fn mc_emit_var_addr(rd: u32, vid: u32) {
    let idx = vid as i64;
    let kind = g_mc_var_kind[idx];
    if kind == 3 {
        a64_adrp_add(rd, REL_BSS, g_mc_var_off[idx]);
        return;
    }
    let off = mc_ensure_local_slot(vid);
    if g_mc_var_kind[idx] == 2 {
        a64_ld_mem(rd, R_X29, off, 8, false);
    } else {
        a64_add_off(rd, R_X29, off);
    }
}

// Given base pointer in `base_reg` to an array/slice of type `ty`, load (elem_ptr -> x0, len -> x1).
fn mc_load_view_from_addr(base_reg: u32, ty: u32) {
    if g_mc_failed || ty == NO_ID { return; }
    let t = g_ast_types[ty as i64];
    if base_reg != R_X9 { a64_mov(R_X9, base_reg); }
    if t.kind == TY_SLICE {
        a64_ld_mem(R_X0, R_X9, 0, 8, false);
        a64_ld_mem(R_X1, R_X9, 8, 8, true);
        return;
    }
    if t.kind == TY_ARRAY {
        if t.akind == AK_FIXED {
            a64_mov(R_X0, R_X9);
            a64_mov_i64(R_X1, mc_arr_count(ty));
            return;
        }
        if t.akind == AK_LIMITED {
            let len_off = mc_align_up(mc_arr_count(ty) * mc_type_size(t.sub), 8);
            a64_mov(R_X0, R_X9);
            a64_ld_mem(R_X1, R_X9, len_off, 8, true);
            return;
        }
        // AK_GROW / AK_GROWSHRINK / AK_VAR: { ptr, len, cap }
        a64_ld_mem(R_X0, R_X9, 0, 8, false);
        a64_ld_mem(R_X1, R_X9, 8, 8, true);
        return;
    }
}

// Emit defers from top of g_mc_defers down to `target_base` (LIFO).
recursive fn mc_emit_defers_down_to(target_base: i64) {
    var i = g_mc_defers.len - 1;
    while i >= target_base {
        mc_lower_stmt(g_mc_defers[i]);
        i -= 1;
    }
}

// ---- Core Recursive Lowering: Address, Scalar, Aggregate, Statement --------

// Compute address of lvalue `nid` into X0. Returns the pointee TypeId (dereferencing TY_REF if `auto_deref`).
recursive fn mc_eval_addr(nid: u32, auto_deref: bool) -> u32 {
    if g_mc_failed { return NO_ID; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    var ty = tc_get_node_ty(nid);

    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        let vty = g_tc_vars[vid as i64].type_id;
        mc_emit_var_addr(R_X0, vid);
        if auto_deref && vty != NO_ID && g_ast_types[vty as i64].kind == TY_REF {
            a64_ld_mem(R_X0, R_X0, 0, 8, false);
            return g_ast_types[vty as i64].sub;
        }
        return vty;
    }
    if k == NK_DOT {
        let base_ty = mc_eval_addr(n.a, true);
        if g_mc_failed { return NO_ID; }
        let fi = g_tc_naux[nid as i64] as i32;
        let foff, fty = mc_field_offset(base_ty, fi);
        if foff != 0 { a64_add_off(R_X0, R_X0, foff); }
        if auto_deref && fty != NO_ID && g_ast_types[fty as i64].kind == TY_REF {
            a64_ld_mem(R_X0, R_X0, 0, 8, false);
            return g_ast_types[fty as i64].sub;
        }
        return fty;
    }
    if k == NK_INDEX {
        // Evaluate container address, extract (ptr, len), evaluate index, bounds-check, compute ptr + idx * elem_sz
        let base_ty = mc_eval_addr(n.a, true);
        if g_mc_failed { return NO_ID; }
        let elem_ty = g_ast_types[base_ty as i64].sub;
        let esz = mc_type_size(elem_ty);
        mc_load_view_from_addr(R_X0, base_ty);
        let p_slot = mc_alloc_slot(8, 8);
        let l_slot = mc_alloc_slot(8, 8);
        a64_st_mem(R_X0, R_X29, p_slot, 8);
        a64_st_mem(R_X1, R_X29, l_slot, 8);

        let idx_ty = tc_get_node_ty(n.b);
        mc_eval_scalar(n.b, idx_ty);
        // Bounds check: (u64)idx >= (u64)len -> abort
        a64_ld_mem(R_X1, R_X29, l_slot, 8, true);
        let ok_lbl = mc_new_label();
        a64_cmp_reg(R_X0, R_X1);
        a64_bcond_lbl(CC_LO, ok_lbl);
        a64_adrp_add(R_X0, REL_RODATA, g_mc_ro_err_oob);
        a64_mov_i64(R_X1, 19);
        a64_bl_lbl(g_mc_rt_abort);
        mc_bind_label(ok_lbl);

        a64_mov_i64(R_X2, esz);
        a64_mul(R_X0, R_X0, R_X2);
        a64_ld_mem(R_X1, R_X29, p_slot, 8, false);
        a64_add_reg(R_X0, R_X1, R_X0);
        if auto_deref && elem_ty != NO_ID && g_ast_types[elem_ty as i64].kind == TY_REF {
            a64_ld_mem(R_X0, R_X0, 0, 8, false);
            return g_ast_types[elem_ty as i64].sub;
        }
        return elem_ty;
    }
    if k == NK_SLICEEXPR {
        if ty == NO_ID || g_ast_types[ty as i64].kind != TY_SLICE {
            var base_t = tc_get_node_ty(n.a);
            if base_t != NO_ID && g_ast_types[base_t as i64].kind == TY_REF {
                base_t = g_ast_types[base_t as i64].sub;
            }
            if base_t != NO_ID {
                ty = tc_slice_of(g_ast_types[base_t as i64].sub, n.fileidx, n.line, n.col, false);
            }
        }
    }
    if ty == NO_ID {
        mc_fail(n.fileidx, n.line, "internal: missing type on lvalue/rvalue expression");
        return NO_ID;
    }
    // Materialize rvalue into a temp stack slot and return its address
    let sz = mc_type_size(ty);
    let slot = mc_alloc_slot(sz, mc_type_align(ty));
    a64_add_off(R_X0, R_X29, slot);
    mc_eval_into(nid, ty, slot);
    a64_add_off(R_X0, R_X29, slot);
    if auto_deref && ty != NO_ID && g_ast_types[ty as i64].kind == TY_REF {
        a64_ld_mem(R_X0, R_X0, 0, 8, false);
        return g_ast_types[ty as i64].sub;
    }
    ty
}

// Helper: evaluate scalar expression `nid` into X0 (raw 64-bit value or IEEE-754 float bits).
recursive fn mc_eval_scalar(nid: u32, want_ty: u32) {
    if g_mc_failed { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let nt = tc_get_node_ty(nid);
    let et = if want_ty != NO_ID && !mc_is_void(want_ty) { want_ty } else { nt };

    // Auto-ref flag: caller expects T& pointing to this lvalue
    if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_AUTOREF) != 0 &&
       et != NO_ID && g_ast_types[et as i64].kind == TY_REF {
        let _ = mc_eval_addr(nid, false);
        return;
    }

    if k == NK_INTLIT {
        a64_mov_i64(R_X0, g_ast_i64s[n.a as i64]);
        if et != NO_ID && g_ast_types[et as i64].kind == TY_FLT {
            // Int literal in float context
            a64_scvtf_d_x(0, R_X0);
            if mc_is_f32(et) {
                a64_fcvt_s_from_d(0, 0);
                a64_fmov_w_from_s(R_X0, 0);
            } else {
                a64_fmov_x_from_d(R_X0, 0);
            }
        }
        return;
    }
    if k == NK_FLTLIT {
        let v = g_ast_f64s[n.a as i64];
        if mc_is_f32(et) {
            a64_mov_u64(R_X0, mc_f32_bits(v as f32));
        } else {
            a64_mov_u64(R_X0, mc_f64_bits(v));
        }
        return;
    }
    if k == NK_BOOLLIT {
        a64_mov_i64(R_X0, if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 });
        return;
    }
    if k == NK_NULLLIT {
        a64_mov_i64(R_X0, 0);
        return;
    }
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        let vty = g_tc_vars[vid as i64].type_id;
        mc_emit_var_addr(R_X0, vid);
        let want_ref = et != NO_ID && g_ast_types[et as i64].kind == TY_REF;
        if vty != NO_ID && g_ast_types[vty as i64].kind == TY_REF {
            a64_ld_mem(R_X0, R_X0, 0, 8, false);
            if !want_ref {
                mc_load_scalar_at(R_X0, R_X0, 0, g_ast_types[vty as i64].sub);
            }
        } else {
            mc_load_scalar_at(R_X0, R_X0, 0, vty);
        }
        if (g_tc_nflags[nid as i64] & TCNF_TOFLOAT) != 0 && mc_is_flt(et) {
            let signed = vty != NO_ID && g_ast_types[vty as i64].kind == TY_INT && mc_int_signed(g_ast_types[vty as i64].storage);
            if mc_is_f32(et) {
                if signed { a64_scvtf_s_x(0, R_X0); } else { a64_ucvtf_s_x(0, R_X0); }
                a64_fmov_w_from_s(R_X0, 0);
            } else {
                if signed { a64_scvtf_d_x(0, R_X0); } else { a64_ucvtf_d_x(0, R_X0); }
                a64_fmov_x_from_d(R_X0, 0);
            }
        }
        return;
    }
    if k == NK_DOT {
        let mem = g_tc_nbi[nid as i64];
        if mem == B_LEN || mem == B_CAP {
            let base_ty = mc_eval_addr(n.a, true);
            if mem == B_CAP && g_ast_types[base_ty as i64].kind == TY_ARRAY {
                a64_mov_i64(R_X0, mc_arr_count(base_ty));
                return;
            }
            mc_load_view_from_addr(R_X0, base_ty);
            a64_mov(R_X0, R_X1);
            return;
        }
        let want_ref = et != NO_ID && g_ast_types[et as i64].kind == TY_REF;
        let fty = mc_eval_addr(nid, !want_ref);
        mc_load_scalar_at(R_X0, R_X0, 0, if want_ref { et } else { fty });
        return;
    }
    if k == NK_INDEX {
        let want_ref = et != NO_ID && g_ast_types[et as i64].kind == TY_REF;
        let ety = mc_eval_addr(nid, !want_ref);
        mc_load_scalar_at(R_X0, R_X0, 0, if want_ref { et } else { ety });
        return;
    }
    if k == NK_UNARY {
        if n.op == TK_BITAND {
            let _ = mc_eval_addr(n.a, false);
            return;
        }
        mc_eval_scalar(n.a, et);
        if n.op == TK_MINUS {
            if mc_is_flt(et) {
                if mc_is_f32(et) {
                    a64_fmov_s_from_w(0, R_X0); a64_fneg_s(0, 0); a64_fmov_w_from_s(R_X0, 0);
                } else {
                    a64_fmov_d_from_x(0, R_X0); a64_fneg_d(0, 0); a64_fmov_x_from_d(R_X0, 0);
                }
            } else {
                a64_neg(R_X0, R_X0);
                if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                    mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
                }
            }
        } else if n.op == TK_NOT {
            a64_cmp_imm(R_X0, 0);
            a64_cset(R_X0, CC_EQ);
        } else if n.op == TK_BITNOT {
            a64_mvn(R_X0, R_X0);
            if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
            }
        }
        return;
    }
    if k == NK_BINARY {
        let op = n.op;
        // Short-circuit && / ||
        if op == TK_ANDAND || op == TK_OROR {
            let done_lbl = mc_new_label();
            mc_eval_scalar(n.a, g_tc_prim_bool);
            a64_cmp_imm(R_X0, 0);
            a64_cset(R_X0, CC_NE);
            if op == TK_ANDAND { a64_cbz_lbl(R_X0, done_lbl); }
            else { a64_cbnz_lbl(R_X0, done_lbl); }
            mc_eval_scalar(n.b, g_tc_prim_bool);
            a64_cmp_imm(R_X0, 0);
            a64_cset(R_X0, CC_NE);
            mc_bind_label(done_lbl);
            return;
        }
        // Optional coalesce ??
        if op == TK_QQUESTION {
            let done_lbl = mc_new_label();
            let lt = tc_get_node_ty(n.a);
            mc_eval_scalar(n.a, lt);
            let coal_deref = (g_tc_nflags[nid as i64] & TCNF_COALESCE_DEREF) != 0;
            let null_lbl = mc_new_label();
            a64_cbz_lbl(R_X0, null_lbl);
            if coal_deref && lt != NO_ID && g_ast_types[lt as i64].kind == TY_REF {
                mc_load_scalar_at(R_X0, R_X0, 0, g_ast_types[lt as i64].sub);
            }
            a64_b_lbl(done_lbl);
            mc_bind_label(null_lbl);
            mc_eval_scalar(n.b, et);
            mc_bind_label(done_lbl);
            return;
        }

        let lt_raw = tc_get_node_ty(n.a);
        let rt_raw = tc_get_node_ty(n.b);
        let lt = if lt_raw != NO_ID && g_ast_types[lt_raw as i64].kind == TY_REF &&
                    (g_ast_nodes[n.b as i64].kind != NK_NULLLIT && g_ast_nodes[n.a as i64].kind != NK_NULLLIT) {
            g_ast_types[lt_raw as i64].sub
        } else { lt_raw };

        // Slice / array byte equality
        if (op == TK_EQ || op == TK_NEQ) && lt != NO_ID &&
           (g_ast_types[lt as i64].kind == TY_SLICE || g_ast_types[lt as i64].kind == TY_ARRAY) {
            let lty = mc_eval_addr(n.a, true);
            mc_load_view_from_addr(R_X0, lty);
            let s_p1 = mc_alloc_slot(8, 8);
            let s_n1 = mc_alloc_slot(8, 8);
            a64_st_mem(R_X0, R_X29, s_p1, 8);
            a64_st_mem(R_X1, R_X29, s_n1, 8);
            let rty = mc_eval_addr(n.b, true);
            mc_load_view_from_addr(R_X0, rty);
            a64_mov(R_X2, R_X0);
            a64_mov(R_X3, R_X1);
            a64_ld_mem(R_X0, R_X29, s_p1, 8, false);
            a64_ld_mem(R_X1, R_X29, s_n1, 8, true);
            a64_mov_i64(R_X4, mc_type_size(g_ast_types[lty as i64].sub));
            a64_bl_lbl(g_mc_rt_slice_eq);
            if op == TK_NEQ {
                a64_cmp_imm(R_X0, 0);
                a64_cset(R_X0, CC_EQ);
            }
            return;
        }

        // Standard scalar binary op: evaluate LHS -> temp slot, RHS -> X1, reload LHS -> X0
        let op_ty = if op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ {
            if lt != NO_ID && !mc_is_void(lt) { lt } else { rt_raw }
        } else { et };
        mc_eval_scalar(n.a, op_ty);
        let lhs_slot = mc_alloc_slot(8, 8);
        a64_st_mem(R_X0, R_X29, lhs_slot, 8);
        mc_eval_scalar(n.b, if op == TK_SHL || op == TK_SHR { rt_raw } else { op_ty });
        a64_mov(R_X1, R_X0);
        a64_ld_mem(R_X0, R_X29, lhs_slot, 8, false);

        if mc_is_flt(op_ty) {
            let f32m = mc_is_f32(op_ty);
            if f32m {
                a64_fmov_s_from_w(0, R_X0);
                a64_fmov_s_from_w(1, R_X1);
            } else {
                a64_fmov_d_from_x(0, R_X0);
                a64_fmov_d_from_x(1, R_X1);
            }
            if op == TK_PLUS { if f32m { a64_fadd_s(0, 0, 1); } else { a64_fadd_d(0, 0, 1); } }
            else if op == TK_MINUS { if f32m { a64_fsub_s(0, 0, 1); } else { a64_fsub_d(0, 0, 1); } }
            else if op == TK_MUL { if f32m { a64_fmul_s(0, 0, 1); } else { a64_fmul_d(0, 0, 1); } }
            else if op == TK_DIV { if f32m { a64_fdiv_s(0, 0, 1); } else { a64_fdiv_d(0, 0, 1); } }
            else {
                if f32m { a64_fcmp_s(0, 1); } else { a64_fcmp_d(0, 1); }
                if op == TK_EQ { a64_cset(R_X0, CC_EQ); }
                else if op == TK_NEQ { a64_cset(R_X0, CC_NE); }
                else if op == TK_LT { a64_cset(R_X0, CC_MI); }
                else if op == TK_LTEQ { a64_cset(R_X0, CC_LS); }
                else if op == TK_GT { a64_cset(R_X0, CC_GT); }
                else if op == TK_GTEQ { a64_cset(R_X0, CC_GE); }
                return;
            }
            if f32m { a64_fmov_w_from_s(R_X0, 0); } else { a64_fmov_x_from_d(R_X0, 0); }
            return;
        }

        let is_signed = op_ty != NO_ID && g_ast_types[op_ty as i64].kind == TY_INT &&
                        mc_int_signed(g_ast_types[op_ty as i64].storage);
        if op == TK_PLUS { a64_add_reg(R_X0, R_X0, R_X1); }
        else if op == TK_MINUS { a64_sub_reg(R_X0, R_X0, R_X1); }
        else if op == TK_MUL { a64_mul(R_X0, R_X0, R_X1); }
        else if op == TK_DIV || op == TK_MOD {
            let ok_d = mc_new_label();
            a64_cbnz_lbl(R_X1, ok_d);
            a64_adrp_add(R_X0, REL_RODATA, g_mc_ro_err_div0);
            a64_mov_i64(R_X1, 16);
            a64_bl_lbl(g_mc_rt_abort);
            mc_bind_label(ok_d);
            if is_signed { a64_sdiv(R_X2, R_X0, R_X1); } else { a64_udiv(R_X2, R_X0, R_X1); }
            if op == TK_DIV { a64_mov(R_X0, R_X2); }
            else { a64_msub(R_X0, R_X2, R_X1, R_X0); }
        } else if op == TK_BITAND { a64_and_reg(R_X0, R_X0, R_X1); }
        else if op == TK_BITOR { a64_orr_reg(R_X0, R_X0, R_X1); }
        else if op == TK_XOR { a64_eor_reg(R_X0, R_X0, R_X1); }
        else if op == TK_SHL { a64_lslv(R_X0, R_X0, R_X1); }
        else if op == TK_SHR { if is_signed { a64_asrv(R_X0, R_X0, R_X1); } else { a64_lsrv(R_X0, R_X0, R_X1); } }
        else {
            a64_cmp_reg(R_X0, R_X1);
            if op == TK_EQ { a64_cset(R_X0, CC_EQ); }
            else if op == TK_NEQ { a64_cset(R_X0, CC_NE); }
            else if op == TK_LT { a64_cset(R_X0, if is_signed { CC_LT } else { CC_LO }); }
            else if op == TK_LTEQ { a64_cset(R_X0, if is_signed { CC_LE } else { CC_LS }); }
            else if op == TK_GT { a64_cset(R_X0, if is_signed { CC_GT } else { CC_HI }); }
            else if op == TK_GTEQ { a64_cset(R_X0, if is_signed { CC_GE } else { CC_HS }); }
            return;
        }
        if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
            mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
        }
        return;
    }
    if k == NK_ASCAST {
        let st = tc_get_node_ty(n.a);
        let stt = g_ast_types[st as i64];
        let ttt = g_ast_types[et as i64];
        mc_eval_scalar(n.a, st);
        if ttt.kind == TY_INT {
            if stt.kind == TY_FLT {
                let s_f32 = stt.storage == FS_F32;
                let dst_s = mc_int_signed(ttt.storage);
                if s_f32 {
                    a64_fmov_s_from_w(0, R_X0);
                    if dst_s { a64_fcvtzs_x_s(R_X0, 0); } else { a64_fcvtzu_x_s(R_X0, 0); }
                } else {
                    a64_fmov_d_from_x(0, R_X0);
                    if dst_s { a64_fcvtzs_x_d(R_X0, 0); } else { a64_fcvtzu_x_d(R_X0, 0); }
                }
            }
            mc_narrow_int(R_X0, ttt.storage);
        } else if ttt.kind == TY_FLT {
            let d_f32 = ttt.storage == FS_F32;
            if stt.kind == TY_INT {
                let src_s = mc_int_signed(stt.storage);
                if d_f32 {
                    if src_s { a64_scvtf_s_x(0, R_X0); } else { a64_ucvtf_s_x(0, R_X0); }
                    a64_fmov_w_from_s(R_X0, 0);
                } else {
                    if src_s { a64_scvtf_d_x(0, R_X0); } else { a64_ucvtf_d_x(0, R_X0); }
                    a64_fmov_x_from_d(R_X0, 0);
                }
            } else if stt.kind == TY_FLT && stt.storage != ttt.storage {
                if d_f32 {
                    a64_fmov_d_from_x(0, R_X0); a64_fcvt_s_from_d(0, 0); a64_fmov_w_from_s(R_X0, 0);
                } else {
                    a64_fmov_s_from_w(0, R_X0); a64_fcvt_d_from_s(0, 0); a64_fmov_x_from_d(R_X0, 0);
                }
            }
        } else if ttt.kind == TY_BOOL {
            a64_cmp_imm(R_X0, 0);
            a64_cset(R_X0, CC_NE);
        }
        return;
    }
    if k == NK_CALL {
        mc_eval_call(nid, 0, NO_ID);
        return;
    }
    if k == NK_BLOCK || k == NK_IFEXPR || k == NK_MATCHEXPR || k == NK_EARLYBLOCK ||
       k == NK_LOOPEXPR || k == NK_INLINEBLOCK {
        let slot = mc_alloc_slot(8, 8);
        mc_eval_into(nid, et, slot);
        if !mc_is_void(et) { mc_load_scalar_at(R_X0, R_X29, slot, et); }
        return;
    }
    mc_fail(n.fileidx, n.line, "unsupported scalar expression in native backend");
}

// Lower ANY expression `nid` directly into frame slot `dst_slot` (negative fp_off from x29).
recursive fn mc_eval_into(nid: u32, dst_ty: u32, dst_slot: i64) {
    if g_mc_failed { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let nt = tc_get_node_ty(nid);
    let ty = if dst_ty != NO_ID && !mc_is_void(dst_ty) { dst_ty } else { nt };

    if mc_is_void(ty) {
        if k == NK_CALL { mc_eval_call(nid, 0, NO_ID); return; }
        if k == NK_BLOCK { mc_lower_block(nid, false, NO_ID, 0); return; }
        if k == NK_EARLYBLOCK { mc_lower_early_block(nid, false, NO_ID, 0); return; }
        if k == NK_INLINEBLOCK { mc_lower_inline_block(nid, false, NO_ID, 0); return; }
        if k == NK_IFEXPR { mc_lower_if(nid, false, NO_ID, 0); return; }
        if k == NK_MATCHEXPR { mc_lower_match(nid, false, NO_ID, 0); return; }
        if k == NK_LOOPEXPR { mc_lower_loop_expr(nid, false, NO_ID, 0); return; }
        mc_lower_stmt(nid);
        return;
    }

    if k == NK_BLOCK { mc_lower_block(nid, true, ty, dst_slot); return; }
    if k == NK_EARLYBLOCK { mc_lower_early_block(nid, true, ty, dst_slot); return; }
    if k == NK_INLINEBLOCK { mc_lower_inline_block(nid, true, ty, dst_slot); return; }
    if k == NK_IFEXPR { mc_lower_if(nid, true, ty, dst_slot); return; }
    if k == NK_MATCHEXPR { mc_lower_match(nid, true, ty, dst_slot); return; }
    if k == NK_LOOPEXPR { mc_lower_loop_expr(nid, true, ty, dst_slot); return; }

    if mc_is_scalar(ty) {
        mc_eval_scalar(nid, ty);
        mc_store_scalar_at(R_X0, R_X29, dst_slot, ty);
        return;
    }

    // String literal -> slice {ptr, len} or growable u8[>..]
    if k == NK_STRLIT {
        let s = ast_str(n.text);
        let ro = mc_rodata_add(s);
        let tt = g_ast_types[ty as i64];
        if tt.kind == TY_SLICE {
            a64_adrp_add(R_X0, REL_RODATA, ro);
            a64_mov_i64(R_X1, s.len);
            a64_st_mem(R_X0, R_X29, dst_slot, 8);
            a64_st_mem(R_X1, R_X29, dst_slot + 8, 8);
            return;
        }
        if mc_is_growable(ty) {
            a64_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, 24);
            if s.len > 0 {
                a64_add_off(R_X0, R_X29, dst_slot);
                a64_mov_i64(R_X1, 1);
                a64_mov_i64(R_X2, s.len);
                a64_bl_lbl(g_mc_rt_vec_ensure);
                a64_ld_mem(R_X0, R_X29, dst_slot, 8, false);
                a64_adrp_add(R_X1, REL_RODATA, ro);
                a64_mov_i64(R_X2, s.len);
                a64_bl_import(g_mc_imp_memcpy);
                a64_mov_i64(R_X9, s.len);
                a64_st_mem(R_X9, R_X29, dst_slot + 8, 8);
            }
            return;
        }
        if tt.kind == TY_ARRAY {
            let sz = mc_type_size(ty);
            a64_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, sz);
            if s.len > 0 {
                a64_add_off(R_X0, R_X29, dst_slot);
                a64_adrp_add(R_X1, REL_RODATA, ro);
                a64_mov_i64(R_X2, s.len);
                a64_bl_import(g_mc_imp_memcpy);
            }
            if tt.akind == AK_LIMITED {
                let lo = mc_align_up(mc_arr_count(ty), 8);
                a64_mov_i64(R_X9, s.len);
                a64_st_mem(R_X9, R_X29, dst_slot + lo, 8);
            }
            return;
        }
    }

    // Slice expression a[lo..hi]
    if k == NK_SLICEEXPR {
        let base_ty = mc_eval_addr(n.a, true);
        if g_mc_failed { return; }
        let elem_ty = g_ast_types[base_ty as i64].sub;
        let esz = mc_type_size(elem_ty);
        mc_load_view_from_addr(R_X0, base_ty);
        let p_slot = mc_alloc_slot(8, 8);
        let l_slot = mc_alloc_slot(8, 8);
        a64_st_mem(R_X0, R_X29, p_slot, 8);
        a64_st_mem(R_X1, R_X29, l_slot, 8);

        let lo_slot = mc_alloc_slot(8, 8);
        if n.b != NO_ID {
            mc_eval_scalar(n.b, tc_get_node_ty(n.b));
            if (n.flags & NF_FLAG0) != 0 {
                a64_ld_mem(R_X1, R_X29, l_slot, 8, true);
                a64_sub_reg(R_X0, R_X1, R_X0);
            }
        } else {
            a64_mov_i64(R_X0, 0);
        }
        a64_st_mem(R_X0, R_X29, lo_slot, 8);

        if n.c != NO_ID {
            mc_eval_scalar(n.c, tc_get_node_ty(n.c));
            if (n.flags & NF_FLAG1) != 0 {
                a64_ld_mem(R_X1, R_X29, l_slot, 8, true);
                a64_sub_reg(R_X0, R_X1, R_X0);
            }
        } else {
            a64_ld_mem(R_X0, R_X29, l_slot, 8, true);
        }
        // X0 = hi, X1 = lo, X2 = len; check 0 <= lo <= hi <= len
        a64_ld_mem(R_X1, R_X29, lo_slot, 8, true);
        a64_ld_mem(R_X2, R_X29, l_slot, 8, true);
        let bad_sl = mc_new_label();
        let ok_sl = mc_new_label();
        a64_cmp_imm(R_X1, 0); a64_bcond_lbl(CC_LT, bad_sl);
        a64_cmp_reg(R_X0, R_X1); a64_bcond_lbl(CC_LT, bad_sl);
        a64_cmp_reg(R_X0, R_X2); a64_bcond_lbl(CC_GT, bad_sl);
        a64_b_lbl(ok_sl);
        mc_bind_label(bad_sl);
        a64_adrp_add(R_X0, REL_RODATA, g_mc_ro_err_oob);
        a64_mov_i64(R_X1, 19);
        a64_bl_lbl(g_mc_rt_abort);
        mc_bind_label(ok_sl);

        a64_sub_reg(R_X3, R_X0, R_X1); // new_len = hi - lo
        a64_mov_i64(R_X4, esz);
        a64_mul(R_X4, R_X1, R_X4);
        a64_ld_mem(R_X5, R_X29, p_slot, 8, false);
        a64_add_reg(R_X5, R_X5, R_X4);
        a64_st_mem(R_X5, R_X29, dst_slot, 8);
        a64_st_mem(R_X3, R_X29, dst_slot + 8, 8);
        return;
    }

    // Struct literal (including enum variant construction)
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        let sz = mc_type_size(ty);
        a64_add_off(R_X0, R_X29, dst_slot);
        mc_emit_zero(R_X0, sz);

        let tt = g_ast_types[ty as i64];
        if tt.kind == TY_ENUM || tt.kind == TY_VARIANT {
            let vi = if nt != NO_ID && g_ast_types[nt as i64].kind == TY_VARIANT {
                g_ast_types[nt as i64].variant_idx
            } else if tt.kind == TY_VARIANT {
                tt.variant_idx
            } else {
                g_tc_naux[nid as i64]
            };
            let base_off: i64 = if tt.kind == TY_ENUM {
                a64_mov_i64(R_X9, vi);
                a64_st_mem(R_X9, R_X29, dst_slot, 4);
                8
            } else { 0 };
            let ei = mc_find_einst(ty);
            let run = g_tc_vruns[(g_tc_einsts[ei as i64].vft_off + vi) as i64];
            let en = g_ast_enums[g_tc_einsts[ei as i64].en_id as i64];
            let vdecl = g_ast_variants[(en.vars_off + vi) as i64];
            var foff: i64 = base_off;
            var fi:   u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID {
                    let fa = mc_type_align(ft);
                    foff = mc_align_up(foff, fa);
                    let f = g_ast_fields[(vdecl.fields_off + fi) as i64];
                    var val_nid = f.default_val;
                    var ii: u32 = 0;
                    while ii < sl.inits_len {
                        let fin = g_ast_inits[(sl.inits_off + ii) as i64];
                        if ast_span_eq(fin.name, f.name) { val_nid = fin.val; break; }
                        ii += 1;
                    }
                    if val_nid != NO_ID {
                        mc_eval_into(val_nid, ft, dst_slot + foff);
                    }
                    foff += mc_type_size(ft);
                }
                fi += 1;
            }
            return;
        }

        let si = mc_find_sinst(ty);
        if si == NO_ID { mc_fail(n.fileidx, n.line, "unresolved struct instance"); return; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        if sl.spread != NO_ID {
            mc_eval_into(sl.spread, ty, dst_slot);
        }
        var fi: u32 = 0;
        while fi < st.fields_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                let foff, ft = mc_field_offset(ty, fi as i32);
                var val_nid = if sl.spread == NO_ID { f.default_val } else { NO_ID };
                var ii: u32 = 0;
                while ii < sl.inits_len {
                    let fin = g_ast_inits[(sl.inits_off + ii) as i64];
                    if ast_span_eq(fin.name, f.name) { val_nid = fin.val; break; }
                    ii += 1;
                }
                if val_nid != NO_ID {
                    mc_eval_into(val_nid, ft, dst_slot + foff);
                }
            }
            fi += 1;
        }
        return;
    }

    // Enum unit variant constant (e.g. Color::Red)
    if k == NK_DOT && (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 {
        let sz = mc_type_size(ty);
        a64_add_off(R_X0, R_X29, dst_slot);
        mc_emit_zero(R_X0, sz);
        let vi = g_tc_naux[nid as i64];
        a64_mov_i64(R_X9, vi);
        a64_st_mem(R_X9, R_X29, dst_slot, 4);
        return;
    }

    // Array literal [a, b, c] or [v; N] or []
    if k == NK_ARRAYLIT {
        let tt = g_ast_types[ty as i64];
        let elem_ty = tt.sub;
        let esz = mc_type_size(elem_ty);
        if mc_is_growable(ty) {
            a64_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, 24);
            let cnt = if (n.flags & NF_FLAG0) != 0 {
                let ok_c, cv = tc_const_int(n.b);
                if ok_c { cv } else { 0 }
            } else { n.b as i64 };
            if cnt > 0 {
                a64_add_off(R_X0, R_X29, dst_slot);
                a64_mov_i64(R_X1, esz);
                a64_mov_i64(R_X2, cnt);
                a64_bl_lbl(g_mc_rt_vec_ensure);
                a64_mov_i64(R_X9, cnt);
                a64_st_mem(R_X9, R_X29, dst_slot + 8, 8);
                let tmp = mc_alloc_slot(esz, mc_type_align(elem_ty));
                if (n.flags & NF_FLAG0) != 0 {
                    mc_eval_into(n.a, elem_ty, tmp);
                    var ci: i64 = 0;
                    while ci < cnt {
                        a64_ld_mem(R_X0, R_X29, dst_slot, 8, false);
                        if ci * esz != 0 { a64_add_off(R_X0, R_X0, ci * esz); }
                        a64_add_off(R_X1, R_X29, tmp);
                        mc_emit_memcpy(R_X0, R_X1, esz);
                        ci += 1;
                    }
                } else {
                    var ci: u32 = 0;
                    while ci < n.b {
                        mc_eval_into(g_ast_node_ids[(n.a + ci) as i64], elem_ty, tmp);
                        a64_ld_mem(R_X0, R_X29, dst_slot, 8, false);
                        if ci * esz != 0 { a64_add_off(R_X0, R_X0, ci * esz); }
                        a64_add_off(R_X1, R_X29, tmp);
                        mc_emit_memcpy(R_X0, R_X1, esz);
                        ci += 1;
                    }
                }
            }
            return;
        }
        // Fixed or limited array (or slice literal backed by temp array)
        let cnt = if (n.flags & NF_FLAG0) != 0 {
            let ok_c, cv = tc_const_int(n.b);
            if ok_c { cv } else { mc_arr_count(ty) }
        } else { n.b as i64 };
        var target_slot = dst_slot;
        if tt.kind == TY_SLICE {
            target_slot = mc_alloc_slot(cnt * esz, mc_type_align(elem_ty));
        } else {
            a64_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, mc_type_size(ty));
        }
        if (n.flags & NF_FLAG0) != 0 {
            if cnt > 0 {
                mc_eval_into(n.a, elem_ty, target_slot);
                var ci: i64 = 1;
                while ci < cnt {
                    a64_add_off(R_X0, R_X29, target_slot + ci * esz);
                    a64_add_off(R_X1, R_X29, target_slot);
                    mc_emit_memcpy(R_X0, R_X1, esz);
                    ci += 1;
                }
            }
        } else {
            var ci: u32 = 0;
            while ci < n.b {
                mc_eval_into(g_ast_node_ids[(n.a + ci) as i64], elem_ty, target_slot + ci * esz);
                ci += 1;
            }
        }
        if tt.kind == TY_SLICE {
            a64_add_off(R_X0, R_X29, target_slot);
            a64_mov_i64(R_X1, cnt);
            a64_st_mem(R_X0, R_X29, dst_slot, 8);
            a64_st_mem(R_X1, R_X29, dst_slot + 8, 8);
        } else if tt.akind == AK_LIMITED {
            let lo = mc_align_up(mc_arr_count(ty) * esz, 8);
            a64_mov_i64(R_X9, cnt);
            a64_st_mem(R_X9, R_X29, dst_slot + lo, 8);
        }
        return;
    }

    if k == NK_CALL {
        mc_eval_call(nid, dst_slot, ty);
        return;
    }
    if k == NK_ASCAST {
        let st = tc_get_node_ty(n.a);
        if g_ast_types[ty as i64].kind == TY_ENUM && st != NO_ID && g_ast_types[st as i64].kind == TY_VARIANT {
            let vi = g_ast_types[st as i64].variant_idx;
            a64_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, mc_type_size(ty));
            a64_mov_i64(R_X9, vi);
            a64_st_mem(R_X9, R_X29, dst_slot, 4);
            mc_eval_into(n.a, st, dst_slot + 8);
            return;
        }
        if g_ast_types[ty as i64].kind == TY_SLICE && st != NO_ID && g_ast_types[st as i64].kind == TY_ARRAY {
            let src_ty = mc_eval_addr(n.a, true);
            mc_load_view_from_addr(R_X0, src_ty);
            a64_st_mem(R_X0, R_X29, dst_slot, 8);
            a64_st_mem(R_X1, R_X29, dst_slot + 8, 8);
            return;
        }
        mc_eval_into(n.a, ty, dst_slot);
        return;
    }
    // Lvalue copy (or array-to-slice coercion) — guard against rvalue ping-pong!
    if k != NK_IDENT && k != NK_DOT && k != NK_INDEX {
        mc_fail(n.fileidx, n.line, "unsupported aggregate expression in native backend");
        return;
    }
    let src_ty = mc_eval_addr(nid, true);
    if g_mc_failed { return; }
    if g_ast_types[ty as i64].kind == TY_SLICE && g_ast_types[src_ty as i64].kind == TY_ARRAY {
        mc_load_view_from_addr(R_X0, src_ty);
        a64_st_mem(R_X0, R_X29, dst_slot, 8);
        a64_st_mem(R_X1, R_X29, dst_slot + 8, 8);
        return;
    }
    let sz = mc_type_size(ty);
    a64_mov(R_X1, R_X0);
    a64_add_off(R_X0, R_X29, dst_slot);
    mc_emit_memcpy(R_X0, R_X1, sz);
}

// ---- Builtin & Function Calls ----------------------------------------------

recursive fn mc_emit_print_arg(arg_nid: u32) {
    let ty = tc_get_node_ty(arg_nid);
    if ty == NO_ID { return; }
    let t0 = g_ast_types[ty as i64];
    let eff_ty = if t0.kind == TY_REF { t0.sub } else { ty };
    let t = g_ast_types[eff_ty as i64];
    if t.kind == TY_INT {
        mc_eval_scalar(arg_nid, eff_ty);
        if mc_int_signed(t.storage) { a64_bl_lbl(g_mc_rt_print_i64); }
        else { a64_bl_lbl(g_mc_rt_print_u64); }
        return;
    }
    if t.kind == TY_BOOL {
        mc_eval_scalar(arg_nid, eff_ty);
        a64_bl_lbl(g_mc_rt_print_bool);
        return;
    }
    if t.kind == TY_FLT {
        mc_eval_scalar(arg_nid, eff_ty);
        if t.storage == FS_F32 {
            a64_fmov_s_from_w(0, R_X0);
            a64_fcvt_d_from_s(0, 0);
            a64_fmov_x_from_d(R_X0, 0);
        }
        a64_bl_lbl(g_mc_rt_print_f64);
        return;
    }
    if (t.kind == TY_SLICE || t.kind == TY_ARRAY) &&
       g_ast_types[t.sub as i64].kind == TY_INT && g_ast_types[t.sub as i64].storage == IS_U8 {
        let base_ty = mc_eval_addr(arg_nid, true);
        mc_load_view_from_addr(R_X0, base_ty);
        a64_bl_lbl(g_mc_rt_print_str);
        return;
    }
    let an = g_ast_nodes[arg_nid as i64];
    mc_fail(an.fileidx, an.line, "unsupported argument type for print() in native backend");
}

recursive fn mc_eval_call(call_nid: u32, ret_slot: i64, ret_ty: u32) {
    if g_mc_failed { return; }
    let n = g_ast_nodes[call_nid as i64];
    let cd = g_ast_calls[n.b as i64];
    let bi = g_tc_nbi[call_nid as i64];

    // ---- Builtins ----
    if bi != B_NONE {
        let abase = g_mc_call_args.len;
        bce_call_push_argnodes(call_nid, g_mc_call_args);
        let acnt = g_mc_call_args.len - abase;

        if bi == B_PRINT {
            var ai: i64 = 0;
            while ai < acnt {
                mc_emit_print_arg(g_mc_call_args[abase + ai]);
                ai += 1;
            }
            a64_bl_lbl(g_mc_rt_print_nl);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_ASSERT {
            let cond_nid = g_mc_call_args[abase];
            mc_eval_scalar(cond_nid, tc_get_node_ty(cond_nid));
            let ok_l = mc_new_label();
            a64_cbnz_lbl(R_X0, ok_l);
            a64_adrp_add(R_X0, REL_RODATA, g_mc_ro_err_asrt);
            a64_mov_i64(R_X1, 16);
            a64_bl_lbl(g_mc_rt_abort);
            mc_bind_label(ok_l);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_ABORT {
            let msg_nid = g_mc_call_args[abase];
            let mty = mc_eval_addr(msg_nid, true);
            mc_load_view_from_addr(R_X0, mty);
            a64_bl_lbl(g_mc_rt_abort);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_EXIT {
            let c_nid = g_mc_call_args[abase];
            mc_eval_scalar(c_nid, tc_get_node_ty(c_nid));
            a64_bl_import(g_mc_imp_exit);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_FILE {
            let p = if n.fileidx >= 0 && n.fileidx < g_prog_files.len {
                ast_str(g_prog_files[n.fileidx as i64].path)
            } else { "" };
            let ro = mc_rodata_add(p);
            a64_adrp_add(R_X0, REL_RODATA, ro);
            a64_mov_i64(R_X1, p.len);
            if ret_ty != NO_ID {
                a64_st_mem(R_X0, R_X29, ret_slot, 8);
                a64_st_mem(R_X1, R_X29, ret_slot + 8, 8);
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_LINE {
            a64_mov_i64(R_X0, n.line);
            if ret_ty != NO_ID { a64_st_mem(R_X0, R_X29, ret_slot, 8); }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_COPY {
            let src_nid = g_mc_call_args[abase];
            if ret_ty != NO_ID { mc_eval_into(src_nid, ret_ty, ret_slot); }
            else { mc_eval_scalar(src_nid, tc_get_node_ty(call_nid)); }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_DEFAULT {
            let dty = tc_get_node_ty(call_nid);
            if mc_is_scalar(dty) {
                a64_mov_i64(R_X0, 0);
                if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, dty); }
            } else if ret_ty != NO_ID {
                a64_add_off(R_X0, R_X29, ret_slot);
                mc_emit_zero(R_X0, mc_type_size(dty));
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_LEN || bi == B_CAP {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            if bi == B_CAP && g_ast_types[recv_ty as i64].kind == TY_ARRAY {
                a64_mov_i64(R_X0, mc_arr_count(recv_ty));
            } else {
                mc_load_view_from_addr(R_X0, recv_ty);
                a64_mov(R_X0, R_X1);
            }
            if ret_ty != NO_ID { a64_st_mem(R_X0, R_X29, ret_slot, 8); }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_PUSH {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let hdr_slot = mc_alloc_slot(8, 8);
            a64_st_mem(R_X0, R_X29, hdr_slot, 8);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            let val_slot = mc_alloc_slot(esz, mc_type_align(elem_ty));
            mc_eval_into(g_mc_call_args[abase + 1], elem_ty, val_slot);
            if mc_is_growable(recv_ty) {
                a64_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                a64_ld_mem(R_X2, R_X0, 8, 8, true); // len
                a64_add_imm(R_X2, R_X2, 1, false);  // len + 1
                a64_mov_i64(R_X1, esz);
                a64_bl_lbl(g_mc_rt_vec_ensure);
                a64_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                a64_ld_mem(R_X0, R_X9, 0, 8, false); // ptr
                a64_ld_mem(R_X1, R_X9, 8, 8, true);  // old len
                a64_add_imm(R_X2, R_X1, 1, false);
                a64_st_mem(R_X2, R_X9, 8, 8);
                a64_mov_i64(R_X3, esz);
                a64_mul(R_X1, R_X1, R_X3);
                a64_add_reg(R_X0, R_X0, R_X1); // &ptr[old_len]
                let res_ptr_slot = mc_alloc_slot(8, 8);
                a64_st_mem(R_X0, R_X29, res_ptr_slot, 8);
                a64_add_off(R_X1, R_X29, val_slot);
                mc_emit_memcpy(R_X0, R_X1, esz);
                a64_ld_mem(R_X0, R_X29, res_ptr_slot, 8, false);
                if ret_ty != NO_ID { a64_st_mem(R_X0, R_X29, ret_slot, 8); }
            } else {
                mc_fail(n.fileidx, n.line, "push() on limited array not yet implemented in native backend");
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_APPEND {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let hdr_slot = mc_alloc_slot(8, 8);
            a64_st_mem(R_X0, R_X29, hdr_slot, 8);
            let src_ty = mc_eval_addr(g_mc_call_args[abase + 1], true);
            mc_load_view_from_addr(R_X0, src_ty);
            let sp_slot = mc_alloc_slot(8, 8);
            let sn_slot = mc_alloc_slot(8, 8);
            a64_st_mem(R_X0, R_X29, sp_slot, 8);
            a64_st_mem(R_X1, R_X29, sn_slot, 8);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            if mc_is_growable(recv_ty) {
                let skip_l = mc_new_label();
                a64_cbz_lbl(R_X1, skip_l);
                a64_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                a64_ld_mem(R_X2, R_X0, 8, 8, true);
                a64_add_reg(R_X2, R_X2, R_X1); // len + sn
                a64_mov_i64(R_X1, esz);
                a64_bl_lbl(g_mc_rt_vec_ensure);
                a64_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                a64_ld_mem(R_X0, R_X9, 0, 8, false);
                a64_ld_mem(R_X10, R_X9, 8, 8, true);
                a64_ld_mem(R_X11, R_X29, sn_slot, 8, true);
                a64_add_reg(R_X12, R_X10, R_X11);
                a64_st_mem(R_X12, R_X9, 8, 8);
                a64_mov_i64(R_X3, esz);
                a64_mul(R_X10, R_X10, R_X3);
                a64_add_reg(R_X0, R_X0, R_X10);
                a64_ld_mem(R_X1, R_X29, sp_slot, 8, false);
                a64_mul(R_X2, R_X11, R_X3);
                a64_bl_import(g_mc_imp_memcpy);
                mc_bind_label(skip_l);
            } else {
                mc_fail(n.fileidx, n.line, "append() on limited array not yet implemented in native backend");
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_CLEAR {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            if mc_is_growable(recv_ty) {
                a64_st_mem(R_XZR, R_X0, 8, 8);
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_POP {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            if mc_is_growable(recv_ty) {
                a64_ld_mem(R_X1, R_X0, 8, 8, true);
                let ok_p = mc_new_label();
                a64_cmp_imm(R_X1, 0);
                a64_bcond_lbl(CC_GT, ok_p);
                a64_adrp_add(R_X0, REL_RODATA, g_mc_ro_err_oob);
                a64_mov_i64(R_X1, 19);
                a64_bl_lbl(g_mc_rt_abort);
                mc_bind_label(ok_p);
                a64_sub_imm(R_X1, R_X1, 1, false);
                a64_st_mem(R_X1, R_X0, 8, 8);
                a64_ld_mem(R_X2, R_X0, 0, 8, false);
                a64_mov_i64(R_X3, esz);
                a64_mul(R_X1, R_X1, R_X3);
                a64_add_reg(R_X1, R_X2, R_X1);
                if mc_is_scalar(elem_ty) {
                    mc_load_scalar_at(R_X0, R_X1, 0, elem_ty);
                    if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, elem_ty); }
                } else if ret_ty != NO_ID {
                    a64_add_off(R_X0, R_X29, ret_slot);
                    mc_emit_memcpy(R_X0, R_X1, esz);
                }
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        g_mc_call_args.pop_n(acnt);
        mc_fail(n.fileidx, n.line, "unsupported builtin in native backend");
        return;
    }

    // ---- Regular / Generic / Extern Function Calls ----
    let has_ci = bce_has_cinfo(call_nid);
    let sp_id = if has_ci { g_tc_calls[g_tc_naux[call_nid as i64] as i64].spec_id } else { g_tc_nsym[call_nid as i64] };
    if sp_id == NO_ID || sp_id >= g_tc_specs.len {
        mc_fail(n.fileidx, n.line, "unresolved call target in native backend");
        return;
    }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    let is_ext = (sf.flags & FNF_EXTERN) != 0;
    let abase = g_mc_call_args.len;
    bce_call_push_argnodes(call_nid, g_mc_call_args);
    let acnt = g_mc_call_args.len - abase;

    let nparams = if is_ext { sf.params_len } else { sp.params_len };
    if nparams > 8 {
        g_mc_call_args.pop_n(acnt);
        mc_fail(n.fileidx, n.line, "functions with >8 parameters not yet supported in native backend");
        return;
    }

    // Evaluate all arguments into temporary frame slots first (safe across nested calls!)
    var arg_slots:   i64[8] = [0; 8];
    var arg_is_addr: u8[8]  = [0; 8];
    var pi:          u32    = 0;
    while pi < nparams {
        let pty = if pi < sp.argtypes_len {
            g_tc_type_ids[(sp.argtypes_off + pi) as i64]
        } else {
            g_ast_params[(sf.params_off + pi) as i64].type_id
        };
        let a_nid = if pi < acnt { g_mc_call_args[abase + pi] }
                    else { g_ast_params[(sf.params_off + pi) as i64].default_val };
        if mc_is_scalar(pty) {
            let sl = mc_alloc_slot(8, 8);
            arg_slots[pi as i64] = sl;
            if a_nid != NO_ID { mc_eval_scalar(a_nid, pty); }
            else { a64_mov_i64(R_X0, 0); }
            a64_st_mem(R_X0, R_X29, sl, 8);
        } else {
            let sz = mc_type_size(pty);
            let sl = mc_alloc_slot(sz, mc_type_align(pty));
            arg_slots[pi as i64] = sl;
            arg_is_addr[pi as i64] = 1;
            if a_nid != NO_ID { mc_eval_into(a_nid, pty, sl); }
            else { a64_add_off(R_X0, R_X29, sl); mc_emit_zero(R_X0, sz); }
        }
        pi += 1;
    }
    g_mc_call_args.pop_n(acnt);

    // Load argument registers X0..X7 (and D0..D7 / S0..S7 for extern C ABI)
    if is_ext {
        var gp_i: u32 = 0;
        var fp_i: u32 = 0;
        pi = 0;
        while pi < nparams {
            let pty = if pi < sp.argtypes_len {
                g_tc_type_ids[(sp.argtypes_off + pi) as i64]
            } else {
                g_ast_params[(sf.params_off + pi) as i64].type_id
            };
            if mc_is_flt(pty) {
                a64_ld_mem(R_X16, R_X29, arg_slots[pi as i64], 8, false);
                if mc_is_f32(pty) { a64_fmov_s_from_w(fp_i, R_X16); }
                else { a64_fmov_d_from_x(fp_i, R_X16); }
                fp_i += 1;
            } else {
                a64_ld_mem(gp_i, R_X29, arg_slots[pi as i64], 8, false);
                gp_i += 1;
            }
            pi += 1;
        }
        // Build Mach-O C symbol name ("_" + cname/name)
        var imp: u32 = 0;
        {
            var sym: u8[>..] = "_";
            if sf.cname.len > 0 { sym.append(ast_str(sf.cname)); }
            else { sym.append(ast_str(sf.name)); }
            imp = mc_intern_import(sym[..]);
        }
        a64_bl_import(imp);
        if sp.rets_len > 0 {
            let r0 = g_tc_type_ids[sp.rets_off as i64];
            if mc_is_flt(r0) {
                if mc_is_f32(r0) { a64_fmov_w_from_s(R_X0, 0); }
                else { a64_fmov_x_from_d(R_X0, 0); }
            }
            if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, r0); }
        }
        return;
    }

    // Internal K function call: x0..x7 = scalar value or address of aggregate; x8 = indirect ret ptr if needed
    pi = 0;
    while pi < sp.params_len {
        if arg_is_addr[pi as i64] != 0 {
            a64_add_off(pi, R_X29, arg_slots[pi as i64]);
        } else {
            a64_ld_mem(pi, R_X29, arg_slots[pi as i64], 8, false);
        }
        pi += 1;
    }
    let needs_sret = sp.rets_len > 1 || (sp.rets_len == 1 && !mc_is_scalar(g_tc_type_ids[sp.rets_off as i64]));
    if needs_sret {
        if ret_ty != NO_ID {
            a64_add_off(R_X8, R_X29, ret_slot);
        } else {
            var tot: i64 = 0;
            var ri:  u32 = 0;
            while ri < sp.rets_len {
                let rti = g_tc_type_ids[(sp.rets_off + ri) as i64];
                tot = mc_align_up(tot, mc_type_align(rti)) + mc_type_size(rti);
                ri += 1;
            }
            let tmp_r = mc_alloc_slot(tot, 8);
            a64_add_off(R_X8, R_X29, tmp_r);
        }
    }
    let lbl = g_mc_spec_lbl[sp_id as i64];
    if lbl == NO_ID {
        mc_fail(n.fileidx, n.line, "internal: callee specialization missing native label");
        return;
    }
    a64_bl_lbl(lbl);
    if !needs_sret && sp.rets_len == 1 && ret_ty != NO_ID {
        mc_store_scalar_at(R_X0, R_X29, ret_slot, g_tc_type_ids[sp.rets_off as i64]);
    }
}

// ---- Statements & Control Flow ---------------------------------------------

recursive fn mc_lower_block(blk_nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let bn = g_ast_nodes[blk_nid as i64];
    let dbase = g_mc_defers.len;
    g_mc_scopes.push(McScope { kind: MC_SC_PLAIN, defer_base: dbase });
    if bn.kind != NK_BLOCK {
        if want_val && !mc_is_void(val_ty) { mc_eval_into(blk_nid, val_ty, val_slot); }
        else { mc_lower_stmt(blk_nid); }
    } else {
        var i: u32 = 0;
        while i < bn.b {
            mc_lower_stmt(g_ast_node_ids[(bn.a + i) as i64]);
            i += 1;
        }
        if bn.c != NO_ID {
            if want_val && !mc_is_void(val_ty) { mc_eval_into(bn.c, val_ty, val_slot); }
            else { mc_lower_stmt(bn.c); }
        }
    }
    mc_emit_defers_down_to(dbase);
    g_mc_defers.pop_n(g_mc_defers.len - dbase);
    g_mc_scopes.pop_n(1);
}

recursive fn mc_lower_early_block(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let end_lbl = mc_new_label();
    let dbase = g_mc_defers.len;
    g_mc_scopes.push(McScope {
        kind:       MC_SC_BLOCK,
        brk_lbl:    end_lbl,
        defer_base: dbase,
        val_slot:   val_slot,
        val_ty:     if want_val { val_ty } else { NO_ID },
    });
    var i: u32 = 0;
    while i < n.b {
        mc_lower_stmt(g_ast_node_ids[(n.a + i) as i64]);
        i += 1;
    }
    if n.c != NO_ID {
        if want_val && !mc_is_void(val_ty) { mc_eval_into(n.c, val_ty, val_slot); }
        else { mc_lower_stmt(n.c); }
    }
    mc_emit_defers_down_to(dbase);
    g_mc_defers.pop_n(g_mc_defers.len - dbase);
    mc_bind_label(end_lbl);
    g_mc_scopes.pop_n(1);
}

recursive fn mc_lower_inline_block(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let end_lbl = mc_new_label();
    let dbase = g_mc_defers.len;
    let ib_fn = if n.b != NO_ID && n.b < g_tc_specs.len { g_tc_specs[n.b as i64].fn_id } else { NO_ID };
    g_mc_scopes.push(McScope {
        kind:       MC_SC_IB,
        brk_lbl:    end_lbl,
        ib_fn:      ib_fn,
        defer_base: dbase,
        val_slot:   val_slot,
        val_ty:     if want_val { val_ty } else { NO_ID },
    });
    mc_lower_block(n.c, want_val, val_ty, val_slot);
    mc_bind_label(end_lbl);
    g_mc_scopes.pop_n(1);
}

recursive fn mc_lower_if(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let flat = (n.flags & NF_FLAG0) != 0;
    let else_lbl = mc_new_label();
    let end_lbl = mc_new_label();
    mc_eval_scalar(n.a, tc_get_node_ty(n.a));
    if flat {
        // guard cond else { diverge }; rest...
        a64_cbnz_lbl(R_X0, end_lbl);
        if n.c != NO_ID { mc_lower_block(n.c, false, NO_ID, 0); }
        mc_bind_label(end_lbl);
        if n.b != NO_ID { mc_lower_block(n.b, want_val, val_ty, val_slot); }
        return;
    }
    a64_cbz_lbl(R_X0, else_lbl);
    mc_lower_block(n.b, want_val, val_ty, val_slot);
    if n.c != NO_ID {
        a64_b_lbl(end_lbl);
        mc_bind_label(else_lbl);
        mc_lower_block(n.c, want_val, val_ty, val_slot);
        mc_bind_label(end_lbl);
    } else {
        mc_bind_label(else_lbl);
    }
}

recursive fn mc_lower_loop_expr(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let top_lbl = mc_new_label();
    let end_lbl = mc_new_label();
    let dbase = g_mc_defers.len;
    g_mc_scopes.push(McScope {
        kind:       MC_SC_LOOP,
        brk_lbl:    end_lbl,
        cnt_lbl:    top_lbl,
        defer_base: dbase,
        val_slot:   val_slot,
        val_ty:     if want_val { val_ty } else { NO_ID },
    });
    mc_bind_label(top_lbl);
    mc_lower_block(n.a, false, NO_ID, 0);
    a64_b_lbl(top_lbl);
    mc_bind_label(end_lbl);
    g_mc_scopes.pop_n(1);
}

recursive fn mc_lower_match(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let st_raw = tc_get_node_ty(n.a);
    let is_ref = st_raw != NO_ID && g_ast_types[st_raw as i64].kind == TY_REF;
    let st = if is_ref { g_ast_types[st_raw as i64].sub } else { st_raw };
    let is_enum = st != NO_ID && g_ast_types[st as i64].kind == TY_ENUM;
    let end_lbl = mc_new_label();

    if !is_enum {
        mc_eval_scalar(n.a, st);
        let scr_slot = mc_alloc_slot(8, 8);
        a64_st_mem(R_X0, R_X29, scr_slot, 8);
        let is_signed = st != NO_ID && g_ast_types[st as i64].kind == TY_INT &&
                        mc_int_signed(g_ast_types[st as i64].storage);
        var ai: u32 = 0;
        while ai < n.c {
            let arm_idx = n.b + ai;
            let arm = g_ast_arms[arm_idx as i64];
            let next_arm = mc_new_label();
            if !arm.is_wildcard {
                let body_lbl = mc_new_label();
                let roff = g_tc_arm_rng_off[arm_idx as i64];
                let rlen = g_tc_arm_rng_len[arm_idx as i64];
                var ri: u32 = 0;
                while ri < rlen {
                    let mr = g_tc_arm_ranges[(roff + ri) as i64];
                    a64_ld_mem(R_X0, R_X29, scr_slot, 8, false);
                    if mr.lo == mr.hi {
                        a64_mov_i64(R_X1, mr.lo);
                        a64_cmp_reg(R_X0, R_X1);
                        a64_bcond_lbl(CC_EQ, body_lbl);
                    } else {
                        let miss_r = mc_new_label();
                        a64_mov_i64(R_X1, mr.lo);
                        a64_cmp_reg(R_X0, R_X1);
                        a64_bcond_lbl(if is_signed { CC_LT } else { CC_LO }, miss_r);
                        a64_mov_i64(R_X1, mr.hi);
                        a64_cmp_reg(R_X0, R_X1);
                        a64_bcond_lbl(if is_signed { CC_LE } else { CC_LS }, body_lbl);
                        mc_bind_label(miss_r);
                    }
                    ri += 1;
                }
                a64_b_lbl(next_arm);
                mc_bind_label(body_lbl);
            }
            mc_lower_block(arm.body, want_val, val_ty, val_slot);
            a64_b_lbl(end_lbl);
            mc_bind_label(next_arm);
            ai += 1;
        }
        mc_bind_label(end_lbl);
        return;
    }

    // Enum match (tag at +0 u32, payload at +8)
    let _ = mc_eval_addr(n.a, true);
    let enum_ptr_slot = mc_alloc_slot(8, 8);
    a64_st_mem(R_X0, R_X29, enum_ptr_slot, 8);
    let tag_slot = mc_alloc_slot(8, 8);
    a64_ld_mem(R_X1, R_X0, 0, 4, false);
    a64_st_mem(R_X1, R_X29, tag_slot, 8);

    var ai: u32 = 0;
    while ai < n.c {
        let arm_idx = n.b + ai;
        let arm = g_ast_arms[arm_idx as i64];
        let next_arm = mc_new_label();
        if !arm.is_wildcard {
            let body_lbl = mc_new_label();
            var j: u32 = 0;
            while j < arm.items_len {
                let pi = g_ast_patitems[(arm.items_off + j) as i64];
                let vi = g_tc_naux[pi.lo as i64] as i64;
                a64_ld_mem(R_X0, R_X29, tag_slot, 8, false);
                a64_mov_i64(R_X1, vi);
                a64_cmp_reg(R_X0, R_X1);
                a64_bcond_lbl(CC_EQ, body_lbl);
                j += 1;
            }
            a64_b_lbl(next_arm);
            mc_bind_label(body_lbl);
        }
        let binder = if arm_idx < g_tc_arm_binder.len { g_tc_arm_binder[arm_idx as i64] } else { NO_ID };
        if binder != NO_ID {
            let bty = g_tc_vars[binder as i64].type_id;
            let bslot = mc_ensure_local_slot(binder);
            a64_ld_mem(R_X1, R_X29, enum_ptr_slot, 8, false);
            a64_add_off(R_X1, R_X1, 8); // payload pointer
            if g_ast_types[bty as i64].kind == TY_REF {
                a64_st_mem(R_X1, R_X29, bslot, 8);
            } else {
                a64_add_off(R_X0, R_X29, bslot);
                mc_emit_memcpy(R_X0, R_X1, mc_type_size(bty));
            }
        }
        mc_lower_block(arm.body, want_val, val_ty, val_slot);
        a64_b_lbl(end_lbl);
        mc_bind_label(next_arm);
        ai += 1;
    }
    mc_bind_label(end_lbl);
}

recursive fn mc_lower_stmt(nid: u32) {
    if g_mc_failed || nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;

    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL { return; }
    if k == NK_DEFER { g_mc_defers.push(n.a); return; }

    if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        // Multi-return binding: let a, b = foo();
        if vd.names_len > 1 && vd.inits_len == 1 {
            let c_nid = g_ast_node_ids[vd.inits_off as i64];
            let voff = g_tc_naux[nid as i64];
            var tot: i64 = 0;
            var i:   u32 = 0;
            while i < vd.names_len {
                let dvid = g_tc_var_ids[(voff + i) as i64];
                let dty = g_tc_vars[dvid as i64].type_id;
                tot = mc_align_up(tot, mc_type_align(dty)) + mc_type_size(dty);
                i += 1;
            }
            let tup_slot = mc_alloc_slot(tot, 8);
            mc_eval_call(c_nid, tup_slot, g_tc_vars[g_tc_var_ids[voff as i64] as i64].type_id);
            var off: i64 = 0;
            i = 0;
            while i < vd.names_len {
                let dvid = g_tc_var_ids[(voff + i) as i64];
                let dty = g_tc_vars[dvid as i64].type_id;
                off = mc_align_up(off, mc_type_align(dty));
                let dslot = mc_ensure_local_slot(dvid);
                let sz = mc_type_size(dty);
                a64_add_off(R_X0, R_X29, dslot);
                a64_add_off(R_X1, R_X29, tup_slot + off);
                mc_emit_memcpy(R_X0, R_X1, sz);
                off += sz;
                i += 1;
            }
            return;
        }
        let dcnt = bce_vardecl_def_count(nid);
        var i: u32 = 0;
        while i < dcnt {
            let dvid = bce_vardecl_def_at(nid, i);
            let dty = g_tc_vars[dvid as i64].type_id;
            let dslot = mc_ensure_local_slot(dvid);
            let init = if i < vd.inits_len { g_ast_node_ids[(vd.inits_off + i) as i64] } else { NO_ID };
            if init != NO_ID {
                mc_eval_into(init, dty, dslot);
            } else {
                a64_add_off(R_X0, R_X29, dslot);
                mc_emit_zero(R_X0, mc_type_size(dty));
            }
            i += 1;
        }
        return;
    }

    if k == NK_ASSIGN {
        let pointee = (g_tc_nflags[nid as i64] & TCNF_ASSIGN_POINTEE) != 0;
        let l_ty = mc_eval_addr(n.a, pointee || n.op != TK_DOTASSIGN);
        let addr_slot = mc_alloc_slot(8, 8);
        a64_st_mem(R_X0, R_X29, addr_slot, 8);
        if n.op == TK_ASSIGN || n.op == TK_DOTASSIGN {
            let sz = mc_type_size(l_ty);
            if mc_is_scalar(l_ty) {
                mc_eval_scalar(n.b, l_ty);
                a64_ld_mem(R_X1, R_X29, addr_slot, 8, false);
                mc_store_scalar_at(R_X0, R_X1, 0, l_ty);
            } else {
                let tmp = mc_alloc_slot(sz, mc_type_align(l_ty));
                mc_eval_into(n.b, l_ty, tmp);
                a64_ld_mem(R_X0, R_X29, addr_slot, 8, false);
                a64_add_off(R_X1, R_X29, tmp);
                mc_emit_memcpy(R_X0, R_X1, sz);
            }
            return;
        }
        // Compound assignment (+=, -=, *=, /=, %=, &=, |=, ^=, <<=, >>=)
        mc_eval_scalar(n.b, if n.op == TK_SHLEQ || n.op == TK_SHREQ { tc_get_node_ty(n.b) } else { l_ty });
        a64_mov(R_X1, R_X0);
        a64_ld_mem(R_X2, R_X29, addr_slot, 8, false);
        mc_load_scalar_at(R_X0, R_X2, 0, l_ty);
        if mc_is_flt(l_ty) {
            let f32m = mc_is_f32(l_ty);
            if f32m { a64_fmov_s_from_w(0, R_X0); a64_fmov_s_from_w(1, R_X1); }
            else { a64_fmov_d_from_x(0, R_X0); a64_fmov_d_from_x(1, R_X1); }
            if n.op == TK_PLUSEQ { if f32m { a64_fadd_s(0, 0, 1); } else { a64_fadd_d(0, 0, 1); } }
            else if n.op == TK_MINUSEQ { if f32m { a64_fsub_s(0, 0, 1); } else { a64_fsub_d(0, 0, 1); } }
            else if n.op == TK_MULEQ { if f32m { a64_fmul_s(0, 0, 1); } else { a64_fmul_d(0, 0, 1); } }
            else if n.op == TK_DIVEQ { if f32m { a64_fdiv_s(0, 0, 1); } else { a64_fdiv_d(0, 0, 1); } }
            if f32m { a64_fmov_w_from_s(R_X0, 0); } else { a64_fmov_x_from_d(R_X0, 0); }
        } else {
            let is_signed = g_ast_types[l_ty as i64].kind == TY_INT && mc_int_signed(g_ast_types[l_ty as i64].storage);
            if n.op == TK_PLUSEQ { a64_add_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_MINUSEQ { a64_sub_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_MULEQ { a64_mul(R_X0, R_X0, R_X1); }
            else if n.op == TK_DIVEQ || n.op == TK_MODEQ {
                if is_signed { a64_sdiv(R_X3, R_X0, R_X1); } else { a64_udiv(R_X3, R_X0, R_X1); }
                if n.op == TK_DIVEQ { a64_mov(R_X0, R_X3); } else { a64_msub(R_X0, R_X3, R_X1, R_X0); }
            } else if n.op == TK_ANDEQ { a64_and_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_OREQ { a64_orr_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_XOREQ { a64_eor_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_SHLEQ { a64_lslv(R_X0, R_X0, R_X1); }
            else if n.op == TK_SHREQ { if is_signed { a64_asrv(R_X0, R_X0, R_X1); } else { a64_lsrv(R_X0, R_X0, R_X1); } }
            mc_narrow_int(R_X0, g_ast_types[l_ty as i64].storage);
        }
        mc_store_scalar_at(R_X0, R_X2, 0, l_ty);
        return;
    }

    if k == NK_INCDEC {
        let l_ty = mc_eval_addr(n.a, true);
        a64_mov(R_X2, R_X0);
        mc_load_scalar_at(R_X0, R_X2, 0, l_ty);
        if n.op == TK_INC { a64_add_imm(R_X0, R_X0, 1, false); }
        else { a64_sub_imm(R_X0, R_X0, 1, false); }
        mc_narrow_int(R_X0, g_ast_types[l_ty as i64].storage);
        mc_store_scalar_at(R_X0, R_X2, 0, l_ty);
        return;
    }

    if k == NK_WHILE {
        let top_lbl = mc_new_label();
        let end_lbl = mc_new_label();
        let dbase = g_mc_defers.len;
        g_mc_scopes.push(McScope { kind: MC_SC_LOOP, brk_lbl: end_lbl, cnt_lbl: top_lbl, defer_base: dbase });
        mc_bind_label(top_lbl);
        mc_eval_scalar(n.a, tc_get_node_ty(n.a));
        a64_cbz_lbl(R_X0, end_lbl);
        mc_lower_block(n.b, false, NO_ID, 0);
        a64_b_lbl(top_lbl);
        mc_bind_label(end_lbl);
        g_mc_scopes.pop_n(1);
        return;
    }

    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let vdef = g_tc_nsym[nid as i64];
        let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        let ik = g_tc_naux[nid as i64] as u8;
        let top_lbl = mc_new_label();
        let step_lbl = mc_new_label();
        let end_lbl = mc_new_label();

        if ik == IK_RANGE || ik == IK_COUNT {
            let is_rng = g_ast_nodes[fd.iter as i64].kind == NK_RANGEEXPR;
            let ct = tc_get_node_ty(fd.iter);
            let is_signed = ct != NO_ID && g_ast_types[ct as i64].kind == TY_INT &&
                            mc_int_signed(g_ast_types[ct as i64].storage);
            let ctr_slot = if vdef != NO_ID { mc_ensure_local_slot(vdef) } else { mc_alloc_slot(8, 8) };
            let end_slot = mc_alloc_slot(8, 8);
            let ix_slot = if idxdef != NO_ID { mc_ensure_local_slot(idxdef) } else { 0 };
            if is_rng {
                mc_eval_scalar(g_ast_nodes[fd.iter as i64].a, ct);
                a64_st_mem(R_X0, R_X29, ctr_slot, 8);
                mc_eval_scalar(g_ast_nodes[fd.iter as i64].b, ct);
                a64_st_mem(R_X0, R_X29, end_slot, 8);
            } else {
                a64_st_mem(R_XZR, R_X29, ctr_slot, 8);
                mc_eval_scalar(fd.iter, ct);
                a64_st_mem(R_X0, R_X29, end_slot, 8);
            }
            if idxdef != NO_ID { a64_st_mem(R_XZR, R_X29, ix_slot, 8); }
            let dbase = g_mc_defers.len;
            g_mc_scopes.push(McScope { kind: MC_SC_LOOP, brk_lbl: end_lbl, cnt_lbl: step_lbl, defer_base: dbase });
            mc_bind_label(top_lbl);
            a64_ld_mem(R_X0, R_X29, ctr_slot, 8, false);
            a64_ld_mem(R_X1, R_X29, end_slot, 8, false);
            a64_cmp_reg(R_X0, R_X1);
            a64_bcond_lbl(if is_signed { CC_GE } else { CC_HS }, end_lbl);
            mc_lower_block(fd.body, false, NO_ID, 0);
            mc_bind_label(step_lbl);
            a64_ld_mem(R_X0, R_X29, ctr_slot, 8, false);
            a64_add_imm(R_X0, R_X0, 1, false);
            a64_st_mem(R_X0, R_X29, ctr_slot, 8);
            if idxdef != NO_ID {
                a64_ld_mem(R_X0, R_X29, ix_slot, 8, true);
                a64_add_imm(R_X0, R_X0, 1, false);
                a64_st_mem(R_X0, R_X29, ix_slot, 8);
            }
            a64_b_lbl(top_lbl);
            mc_bind_label(end_lbl);
            g_mc_scopes.pop_n(1);
            return;
        }

        // Array / Slice iteration
        let base_ty = mc_eval_addr(fd.iter, true);
        let elem_ty = g_ast_types[base_ty as i64].sub;
        let esz = mc_type_size(elem_ty);
        mc_load_view_from_addr(R_X0, base_ty);
        let p_slot = mc_alloc_slot(8, 8);
        let l_slot = mc_alloc_slot(8, 8);
        let i_slot = if idxdef != NO_ID { mc_ensure_local_slot(idxdef) } else { mc_alloc_slot(8, 8) };
        a64_st_mem(R_X0, R_X29, p_slot, 8);
        a64_st_mem(R_X1, R_X29, l_slot, 8);
        a64_st_mem(R_XZR, R_X29, i_slot, 8);
        let v_slot = if vdef != NO_ID { mc_ensure_local_slot(vdef) } else { 0 };
        let v_is_ref = vdef != NO_ID && g_ast_types[g_tc_vars[vdef as i64].type_id as i64].kind == TY_REF;

        let dbase = g_mc_defers.len;
        g_mc_scopes.push(McScope { kind: MC_SC_LOOP, brk_lbl: end_lbl, cnt_lbl: step_lbl, defer_base: dbase });
        mc_bind_label(top_lbl);
        a64_ld_mem(R_X0, R_X29, i_slot, 8, true);
        a64_ld_mem(R_X1, R_X29, l_slot, 8, true);
        a64_cmp_reg(R_X0, R_X1);
        a64_bcond_lbl(CC_GE, end_lbl);
        if vdef != NO_ID {
            a64_mov_i64(R_X2, esz);
            a64_mul(R_X0, R_X0, R_X2);
            a64_ld_mem(R_X1, R_X29, p_slot, 8, false);
            a64_add_reg(R_X1, R_X1, R_X0); // &elems[i]
            if v_is_ref {
                a64_st_mem(R_X1, R_X29, v_slot, 8);
            } else {
                a64_add_off(R_X0, R_X29, v_slot);
                mc_emit_memcpy(R_X0, R_X1, esz);
            }
        }
        mc_lower_block(fd.body, false, NO_ID, 0);
        mc_bind_label(step_lbl);
        a64_ld_mem(R_X0, R_X29, i_slot, 8, true);
        a64_add_imm(R_X0, R_X0, 1, false);
        a64_st_mem(R_X0, R_X29, i_slot, 8);
        a64_b_lbl(top_lbl);
        mc_bind_label(end_lbl);
        g_mc_scopes.pop_n(1);
        return;
    }

    if k == NK_RETURN {
        let target_fn = g_tc_naux[nid as i64];
        var si = g_mc_scopes.len - 1;
        while si >= 0 {
            if g_mc_scopes[si].kind == MC_SC_IB && g_mc_scopes[si].ib_fn == target_fn {
                if n.b > 0 && g_mc_scopes[si].val_ty != NO_ID {
                    mc_eval_into(g_ast_node_ids[n.a as i64], g_mc_scopes[si].val_ty, g_mc_scopes[si].val_slot);
                }
                mc_emit_defers_down_to(g_mc_scopes[si].defer_base);
                a64_b_lbl(g_mc_scopes[si].brk_lbl);
                return;
            }
            si -= 1;
        }
        let sp = g_tc_specs[g_mc_cur_spec as i64];
        let needs_sret = sp.rets_len > 1 || (sp.rets_len == 1 && !mc_is_scalar(g_tc_type_ids[sp.rets_off as i64]));
        if n.b > 0 {
            if needs_sret {
                var off: i64 = 0;
                var ri:  u32 = 0;
                while ri < n.b && ri < sp.rets_len {
                    let rti = g_tc_type_ids[(sp.rets_off + ri) as i64];
                    off = mc_align_up(off, mc_type_align(rti));
                    let sz = mc_type_size(rti);
                    let tmp = mc_alloc_slot(sz, mc_type_align(rti));
                    mc_eval_into(g_ast_node_ids[(n.a + ri) as i64], rti, tmp);
                    a64_ld_mem(R_X0, R_X29, g_mc_cur_ret_slot, 8, false);
                    if off != 0 { a64_add_off(R_X0, R_X0, off); }
                    a64_add_off(R_X1, R_X29, tmp);
                    mc_emit_memcpy(R_X0, R_X1, sz);
                    off += sz;
                    ri += 1;
                }
            } else if sp.rets_len == 1 {
                let r0 = g_tc_type_ids[sp.rets_off as i64];
                mc_eval_scalar(g_ast_node_ids[n.a as i64], r0);
                // Save X0 across defers!
                let ret_save = mc_alloc_slot(8, 8);
                a64_st_mem(R_X0, R_X29, ret_save, 8);
                mc_emit_defers_down_to(0);
                a64_ld_mem(R_X0, R_X29, ret_save, 8, false);
                a64_b_lbl(g_mc_cur_epilogue);
                return;
            }
        }
        mc_emit_defers_down_to(0);
        a64_b_lbl(g_mc_cur_epilogue);
        return;
    }

    if k == NK_BREAK || k == NK_CONTINUE {
        var si = g_mc_scopes.len - 1;
        while si >= 0 {
            if g_mc_scopes[si].kind == MC_SC_LOOP || (k == NK_BREAK && g_mc_scopes[si].kind == MC_SC_BLOCK) {
                if k == NK_BREAK && n.a != NO_ID && g_mc_scopes[si].val_ty != NO_ID {
                    mc_eval_into(n.a, g_mc_scopes[si].val_ty, g_mc_scopes[si].val_slot);
                }
                mc_emit_defers_down_to(g_mc_scopes[si].defer_base);
                a64_b_lbl(if k == NK_BREAK { g_mc_scopes[si].brk_lbl } else { g_mc_scopes[si].cnt_lbl });
                return;
            }
            si -= 1;
        }
        return;
    }

    if k == NK_BLOCK { mc_lower_block(nid, false, NO_ID, 0); return; }
    if k == NK_EARLYBLOCK { mc_lower_early_block(nid, false, NO_ID, 0); return; }
    if k == NK_INLINEBLOCK { mc_lower_inline_block(nid, false, NO_ID, 0); return; }
    if k == NK_IFEXPR { mc_lower_if(nid, false, NO_ID, 0); return; }
    if k == NK_MATCHEXPR { mc_lower_match(nid, false, NO_ID, 0); return; }
    if k == NK_LOOPEXPR { mc_lower_loop_expr(nid, false, NO_ID, 0); return; }
    if k == NK_CALL { mc_eval_call(nid, 0, NO_ID); return; }

    // Expression statement (evaluate for side effects, discard result)
    let et = tc_get_node_ty(nid);
    if !mc_is_void(et) {
        if mc_is_scalar(et) { mc_eval_scalar(nid, et); }
        else {
            let tmp = mc_alloc_slot(mc_type_size(et), mc_type_align(et));
            mc_eval_into(nid, et, tmp);
        }
    }
}

// ---- Function & Program Lowering -------------------------------------------

fn mc_patch_prologue_frame(movz_pc: u32, frame_bytes: i64) {
    let aligned = mc_align_up(frame_bytes, 16) as u32;
    let lo = aligned & 0xFFFF;
    let hi = (aligned >> 16) & 0xFFFF;
    g_mc_code[movz_pc as i64] = 0xD2800000 | (lo << 5) | R_X16;
    g_mc_code[(movz_pc + 1) as i64] = 0xF2A00000 | (hi << 5) | R_X16;
}

fn mc_emit_prologue() -> u32 {
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    let movz_pc = mc_pc();
    a64_movz(R_X16, 0, 0);
    a64_movk(R_X16, 0, 1);
    mc_emit(0xCB3063FF); // SUB sp, sp, x16 (UXTX)
    movz_pc
}

fn mc_emit_epilogue(ep_lbl: u32) {
    mc_bind_label(ep_lbl);
    a64_mov_sp(R_SP, R_X29);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();
}

fn mc_lower_spec(sp_id: u32) {
    let sp = g_tc_specs[sp_id as i64];
    let lbl = g_mc_spec_lbl[sp_id as i64];
    mc_bind_label(lbl);

    g_mc_cur_spec = sp_id;
    g_mc_cur_epilogue = mc_new_label();
    g_mc_frame_bytes = 0;
    g_mc_scopes.clear();
    g_mc_defers.clear();

    let movz_pc = mc_emit_prologue();

    let needs_sret = sp.rets_len > 1 || (sp.rets_len == 1 && !mc_is_scalar(g_tc_type_ids[sp.rets_off as i64]));
    if needs_sret {
        g_mc_cur_ret_slot = mc_alloc_slot(8, 8);
        a64_st_mem(R_X8, R_X29, g_mc_cur_ret_slot, 8);
    }

    var saved_ptrs: i64[8] = [0; 8];
    var pi:         u32    = 0;
    while pi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pty = g_tc_vars[pvid as i64].type_id;
        if mc_is_scalar(pty) {
            let slot = mc_ensure_local_slot(pvid);
            a64_st_mem(pi, R_X29, slot, 8);
        } else {
            let ps = mc_alloc_slot(8, 8);
            saved_ptrs[pi as i64] = ps;
            a64_st_mem(pi, R_X29, ps, 8);
        }
        pi += 1;
    }
    pi = 0;
    while pi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pty = g_tc_vars[pvid as i64].type_id;
        if !mc_is_scalar(pty) {
            let sz = mc_type_size(pty);
            let slot = mc_ensure_local_slot(pvid);
            a64_add_off(R_X0, R_X29, slot);
            a64_ld_mem(R_X1, R_X29, saved_ptrs[pi as i64], 8, false);
            mc_emit_memcpy(R_X0, R_X1, sz);
        }
        pi += 1;
    }

    if sp.body != NO_ID {
        let bn = g_ast_nodes[sp.body as i64];
        if bn.kind == NK_BLOCK {
            var si: u32 = 0;
            while si < bn.b {
                mc_lower_stmt(g_ast_node_ids[(bn.a + si) as i64]);
                si += 1;
            }
            if bn.c != NO_ID {
                if sp.rets_len == 1 && !needs_sret {
                    let r0 = g_tc_type_ids[sp.rets_off as i64];
                    mc_eval_scalar(bn.c, r0);
                    let rs = mc_alloc_slot(8, 8);
                    a64_st_mem(R_X0, R_X29, rs, 8);
                    mc_emit_defers_down_to(0);
                    a64_ld_mem(R_X0, R_X29, rs, 8, false);
                } else if needs_sret && sp.rets_len == 1 {
                    let r0 = g_tc_type_ids[sp.rets_off as i64];
                    let sz = mc_type_size(r0);
                    let tmp = mc_alloc_slot(sz, mc_type_align(r0));
                    mc_eval_into(bn.c, r0, tmp);
                    a64_ld_mem(R_X0, R_X29, g_mc_cur_ret_slot, 8, false);
                    a64_add_off(R_X1, R_X29, tmp);
                    mc_emit_memcpy(R_X0, R_X1, sz);
                    mc_emit_defers_down_to(0);
                } else {
                    mc_lower_stmt(bn.c);
                    mc_emit_defers_down_to(0);
                }
            } else {
                mc_emit_defers_down_to(0);
            }
        } else {
            mc_lower_stmt(sp.body);
            mc_emit_defers_down_to(0);
        }
    }
    mc_emit_epilogue(g_mc_cur_epilogue);
    mc_patch_prologue_frame(movz_pc, g_mc_frame_bytes);
}

// Entry point called by selfhost.k when `--backend=native` is selected.
fn comp_native_arm64_program(ident: const u8[:], bin_out: u8[>..]&, err_out: u8[>..]&) -> bool {
    mc_reset();
    g_mc_failed = false;
    g_mc_err.clear();
    g_mc_var_off.clear();
    g_mc_var_kind.clear();
    g_mc_spec_lbl.clear();
    g_mc_live_specs.clear();
    g_mc_scopes.clear();
    g_mc_defers.clear();
    g_mc_call_args.clear();

    for _ in 0..g_tc_vars.len {
        g_mc_var_off.push(0);
        g_mc_var_kind.push(0);
    }
    for _ in 0..g_tc_specs.len {
        g_mc_spec_lbl.push(NO_ID);
    }

    // Locate main() specialization
    var main_sp = NO_ID;
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let sf = g_ast_fns[fi];
        if sf.ns.len == 0 && ast_span_eq_str(sf.name, "main") && (sf.flags & FNF_NESTED) == 0 {
            if fi < g_tc_fn_specs.len && g_tc_fn_specs[fi] != NO_ID {
                main_sp = g_tc_fn_specs[fi];
                break;
            }
        }
        fi += 1;
    }
    if main_sp == NO_ID {
        mc_fail(-1, 0, "no main() function found");
        err_out.append(g_mc_err[..]);
        return false;
    }

    // Allocate __DATA,__bss storage for all global variables
    for gi in 0..g_tc_glob_vids.len {
        let gvid = g_tc_glob_vids[gi];
        if gvid != NO_ID && gvid < g_tc_vars.len {
            let gty = g_tc_vars[gvid as i64].type_id;
            if !mc_is_void(gty) {
                let sz = mc_type_size(gty);
                let al = mc_type_align(gty);
                g_mc_var_off[gvid as i64] = mc_bss_alloc(sz, al);
                g_mc_var_kind[gvid as i64] = 3;
            }
        }
    }

    // Collect reachable specializations starting from main + global initializers
    mc_emit_runtime_helpers();
    mc_mark_spec_live(main_sp);
    for gi in 0..g_tc_global_vds.len {
        mc_scan_calls_in(g_tc_global_vds[gi]);
    }

    // Emit __k_rt_init_globals
    mc_bind_label(g_mc_rt_init_globals);
    g_mc_cur_spec = NO_ID;
    g_mc_cur_epilogue = mc_new_label();
    g_mc_frame_bytes = 0;
    let init_movz = mc_emit_prologue();
    for gi in 0..g_tc_global_vds.len {
        let g_nid = g_tc_global_vds[gi];
        let vd = g_ast_vardecls[g_ast_nodes[g_nid as i64].b as i64];
        let dcnt = bce_vardecl_def_count(g_nid);
        var i: u32 = 0;
        while i < dcnt {
            let gvid = bce_vardecl_def_at(g_nid, i);
            let gty = g_tc_vars[gvid as i64].type_id;
            let init = if i < vd.inits_len { g_ast_node_ids[(vd.inits_off + i) as i64] } else { NO_ID };
            if init != NO_ID && !mc_is_void(gty) {
                let sz = mc_type_size(gty);
                let tmp = mc_alloc_slot(sz, mc_type_align(gty));
                mc_eval_into(init, gty, tmp);
                a64_adrp_add(R_X0, REL_BSS, g_mc_var_off[gvid as i64]);
                a64_add_off(R_X1, R_X29, tmp);
                mc_emit_memcpy(R_X0, R_X1, sz);
            }
            i += 1;
        }
    }
    mc_emit_epilogue(g_mc_cur_epilogue);
    mc_patch_prologue_frame(init_movz, g_mc_frame_bytes);

    // Emit every live specialization
    for si in 0..g_mc_live_specs.len {
        if g_mc_failed { break; }
        mc_lower_spec(g_mc_live_specs[si]);
    }
    if g_mc_failed {
        err_out.append(g_mc_err[..]);
        return false;
    }

    // Emit process entry point (LC_MAIN)
    g_mc_entry_insn = mc_pc();
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_bl_lbl(g_mc_rt_init_globals);
    a64_bl_lbl(g_mc_spec_lbl[main_sp as i64]);
    let msp = g_tc_specs[main_sp as i64];
    if msp.rets_len == 0 {
        a64_mov_i64(R_X0, 0);
    }
    a64_bl_import(g_mc_imp_exit);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();

    if !mc_emit_macho_arm64(ident, bin_out) {
        mc_fail(-1, 0, "internal: unresolved branch label during Mach-O assembly");
        err_out.append(g_mc_err[..]);
        return false;
    }
    true
}
