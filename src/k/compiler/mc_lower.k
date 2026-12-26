// Pure-K cross-platform native AST-to-machine-code backend.
// Compiles typechecked, optimized, BCE-verified K AST directly into standalone
// executables with ZERO C emission, ZERO clang/gcc/cl/ld/codesign calls:
//   - arm64-apple-darwin       (mc_arm64.k + mc_macho.k)
//   - x86_64-unknown-linux-gnu (mc_x64.k   + mc_elf.k)
//   - x86_64-pc-windows-msvc   (mc_x64.k   + mc_pe.k)

import strutil;
import .token;
import .ast;
import .builtins;
import .program;
import .tc_state;
import .tc_types;
import .bce_domain;
import .bce_terms;
import .bce;
import .mc_arm64;
import .mc_x64;
import .mc_isa;
import .mc_macho;
import .mc_elf;
import .mc_pe;

const MC_SC_PLAIN: u8 = 0;
const MC_SC_FN:    u8 = 1;
const MC_SC_LOOP:  u8 = 2;
const MC_SC_BLOCK: u8 = 3;
const MC_SC_IB:    u8 = 4;

struct McScope {
    kind:       u8   = MC_SC_PLAIN,
    brk_lbl:    u32  = NO_ID,
    cnt_lbl:    u32  = NO_ID,
    ib_fn:      u32  = NO_ID,
    defer_base: i64  = 0,
    val_slot:   i64  = 0,
    val_ty:     u32  = NO_ID,
    is_tail_ib: bool = false,
}

// Public output buffers consumed by cli_main.k when `--backend=native` is active.
var g_mc_bin_out: u8[>..] = [];
var g_mc_err:     u8[>..] = [];
var g_mc_failed:  bool    = false;

// Lowering state (flat global arenas — §7.8 recursion-safe)
var g_mc_var_off:      i64[>..<]     = [];
var g_mc_var_kind:     u8[>..<]      = []; // 0=unset, 1=local_val, 2=local_ptr(param by-addr), 3=global_bss, 4=callee_saved_reg
var g_mc_spec_lbl:     u32[>..<]     = []; // label per SpecId (NO_ID = not live)
var g_mc_live_specs:   u32[>..<]     = [];
var g_mc_scopes:       McScope[>..<] = [];
var g_mc_defers:       u32[>..<]     = [];
var g_mc_defer_is_err: u8[>..<]      = [];
var g_mc_call_args:    u32[>..<]     = [];
var g_mc_arg_slots:    i64[>..<]     = [];
var g_mc_arg_is_addr:  u8[>..<]      = [];
var g_mc_arg_tys:      u32[>..<]     = [];
var g_mc_cur_spec:     u32           = NO_ID;
var g_mc_cur_epilogue: u32           = NO_ID;
var g_mc_cur_tail_lbl: u32           = NO_ID; // post-prologue body label for self-tail-call opt
var g_mc_cur_ret_slot: i64           = 0;  // fp-relative slot saving caller's x8 indirect return pointer
var g_mc_frame_bytes:  i64           = 0;  // positive size of locals+temps below x29 (includes saved callee-saved pairs)
// Per-function register allocation state (callee-saved x19..x28 on ARM64; RBX/R12..R15 on x86_64)
var g_mc_reg_cands:     u32[>..<] = [];
var g_mc_cand_ib_id:    i32[>..<] = [];    // 0=fn-wide, >0=sibling NK_INLINEBLOCK id (disjoint lifetimes!)
var g_mc_var_badreg:    u8[>..<]  = [];    // 1 = address-taken / ineligible for reg alloc
var g_mc_save_pairs:    i64       = 0;     // number of callee-saved pairs (ARM64) or regs (x86_64)
var g_mc_temp_reg_cur:  u32       = 29;    // next free callee-saved temp reg (x19..x28)
var g_mc_temp_reg_lim:  u32       = 29;    // exclusive upper bound of saved callee-saved regs
var g_mc_fn_has_calls:  bool      = false;
var g_mc_need_cs_temps: i64       = 0;     // exact max callee-saved temp depth needed by current fn
var g_mc_scratch_depth: i64       = 0;     // active caller-saved scratch regs [R_X5, R_X3, R_X2]
var g_mc_cur_ib_id:     i32       = 0;
var g_mc_next_ib_id:    i32       = 1;
var g_mc_ib_depth:      i32       = 0;
var g_mc_ib_has_defer:  bool      = false;
var g_mc_bin_depth:     i64       = 0;
var g_mc_in_tail_pos:   bool      = false;

fn mc_scratch_reg(depth: i64) -> u32 {
    if depth == 0 { return R_X5; }
    if depth == 1 { return R_X3; }
    R_X2
}

// Imported OS/C runtime symbol indices
var g_mc_imp_write:        u32 = 0;
var g_mc_imp_exit:         u32 = 0;
var g_mc_imp_malloc:       u32 = 0;
var g_mc_imp_realloc:      u32 = 0;
var g_mc_imp_free:         u32 = 0;
var g_mc_imp_memcpy:       u32 = 0;
var g_mc_imp_memmove:      u32 = 0;
var g_mc_imp_memset:       u32 = 0;
var g_mc_imp_snprintf:     u32 = 0;
var g_mc_imp_getstdhandle: u32 = 0;
var g_mc_imp_writefile:    u32 = 0;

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
var g_mc_rt_str_bytes:    u32 = NO_ID;
var g_mc_rt_str_u64:      u32 = NO_ID;
var g_mc_rt_str_i64:      u32 = NO_ID;
var g_mc_rt_str_bool:     u32 = NO_ID;
var g_mc_rt_str_f64:      u32 = NO_ID;
var g_mc_rt_init_globals: u32 = NO_ID;

// Rodata offsets for runtime strings
var g_mc_ro_nl:       i64 = 0;
var g_mc_ro_true:     i64 = 0;
var g_mc_ro_false:    i64 = 0;
var g_mc_ro_f64_fmt:  i64 = 0;
var g_mc_ro_err_pfx:  i64 = 0;
var g_mc_ro_err_oob:  i64 = 0;
var g_mc_ro_err_div0: i64 = 0;
var g_mc_ro_err_divo: i64 = 0;
var g_mc_ro_err_asrt: i64 = 0;
var g_mc_ro_err_oom:  i64 = 0;

struct McFallbackRec {
    spec_id: u32     = NO_ID,
    fileidx: i32     = -1,
    line:    u32     = 0,
    reason:  AstSpan = AstSpan {},
}

var g_mc_collect_fallbacks: bool                = false;
var g_mc_fallbacks:         McFallbackRec[>..<] = [];

fn mc_fail(fileidx: i32, line: u32, msg: const u8[:]) {
    if g_mc_collect_fallbacks {
        var dup = false;
        var i: i64 = 0;
        while i < g_mc_fallbacks.len {
            let r = g_mc_fallbacks[i];
            if r.spec_id == g_mc_cur_spec && r.fileidx == fileidx && r.line == line &&
               ast_span_eq_str(r.reason, msg) {
                dup = true;
                break;
            }
            i += 1;
        }
        if !dup {
            g_mc_fallbacks.push(McFallbackRec {
                spec_id: g_mc_cur_spec,
                fileidx: fileidx,
                line:    line,
                reason:  ast_text_add(msg),
            });
        }
    }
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
        if tc_type_args_eq(inst.args_off, inst.args_len, t.args_off, t.args_len) { return cur; }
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
        if tc_type_args_eq(inst.args_off, inst.args_len, t.args_off, t.args_len) { return cur; }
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
    if t.kind == TY_INT {
        if t.storage == IS_VARINT {
            mc_fail(-1, 0, "varint storage not yet implemented in native backend");
            return 8;
        }
        return mc_int_bytes(t.storage);
    }
    if t.kind == TY_FLT { return if t.storage == FS_F32 { 4 } else { 8 }; }
    if t.kind == TY_REF {
        if t.storage >= 0 {
            mc_fail(-1, 0, "relative references not yet implemented in native backend");
        }
        return 8;
    }
    if t.kind == TY_SLICE {
        if t.sub != NO_ID && g_ast_types[t.sub as i64].kind == TY_ARRAY && g_ast_types[t.sub as i64].akind == AK_VAR {
            mc_fail(-1, 0, "variable-size element slice not yet implemented in native backend");
        }
        return 16;
    }
    if t.kind == TY_ARRAY {
        if t.sub != NO_ID && g_ast_types[t.sub as i64].kind == TY_ARRAY && g_ast_types[t.sub as i64].akind == AK_VAR {
            mc_fail(-1, 0, "nested variable-size array not yet implemented in native backend");
            return 24;
        }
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
        if st.is_root {
            var rfi: u32 = 0;
            while rfi < st.fields_len {
                let rf = g_ast_fields[(st.fields_off + rfi) as i64];
                if !rf.is_pad {
                    let rft = g_tc_type_ids[(inst.ftypes_off + rfi) as i64];
                    if rft != NO_ID && g_ast_types[rft as i64].kind == TY_ARRAY &&
                       (g_ast_types[rft as i64].akind == AK_GROW || g_ast_types[rft as i64].akind == AK_GROWSHRINK || g_ast_types[rft as i64].akind == AK_VAR) {
                        mc_fail(st.fileidx, st.line, "root struct with dynamic fields not yet implemented in native backend");
                        return 8;
                    }
                }
                rfi += 1;
            }
        }
        var off:    i64 = 0;
        var max_al: i64 = 1;
        var i:      u32 = 0;
        while i < st.fields_len {
            let f = g_ast_fields[(st.fields_off + i) as i64];
            if f.is_pad {
                if f.pad_size > 0 { off += f.pad_size; }
            } else {
                let ft = g_tc_type_ids[(inst.ftypes_off + i) as i64];
                if ft != NO_ID && g_ast_types[ft as i64].kind == TY_ARRAY && g_ast_types[ft as i64].akind == AK_VAR {
                    mc_fail(st.fileidx, st.line, "variable-size struct field not yet implemented in native backend");
                    return 8;
                }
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

fn mc_int_shift_mask_bits(tid: u32) -> u32 {
    if tid == NO_ID || g_ast_types[tid as i64].kind != TY_INT { return 6; }
    let sto = g_ast_types[tid as i64].storage;
    if sto == IS_I8 || sto == IS_U8 { return 3; }
    if sto == IS_I16 || sto == IS_U16 { return 4; }
    if sto == IS_I32 || sto == IS_U32 { return 5; }
    return 6;
}

fn mc_emit_divmod(is_mod: bool, is_signed: bool, rd: u32, ra: u32, rb: u32) {
    mi_divmod(is_mod, is_signed, rd, ra, rb, g_mc_ro_err_div0, g_mc_ro_err_divo, g_mc_rt_abort);
}

fn mc_emit_var_shift(op: u8, is_signed: bool, op_ty: u32, rd: u32, la: u32, rb: u32) {
    mi_var_shift(op, is_signed, mc_int_shift_mask_bits(op_ty), rd, la, rb);
}

fn mc_narrow_int(reg: u32, sto: i8) {
    if sto == IS_I8 { mi_sxtb(reg, reg); }
    else if sto == IS_I16 { mi_sxth(reg, reg); }
    else if sto == IS_I32 { mi_sxtw(reg, reg); }
    else if sto == IS_U8 { mi_uxtb(reg, reg); }
    else if sto == IS_U16 { mi_uxth(reg, reg); }
    else if sto == IS_U32 { mi_uxtw(reg, reg); }
}

fn mc_load_scalar_at(rt: u32, base: u32, off: i64, tid: u32) {
    if tid == NO_ID || tid >= g_ast_types.len {
        mc_fail(-1, 0, "internal: missing scalar type in native load");
        return;
    }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT {
        if t.storage == IS_VARINT {
            mc_fail(-1, 0, "varint load not yet implemented in native backend");
            return;
        }
        mi_ld_mem(rt, base, off, mc_int_bytes(t.storage), mc_int_signed(t.storage));
    } else if t.kind == TY_FLT {
        mi_ld_mem(rt, base, off, if t.storage == FS_F32 { 4 } else { 8 }, false);
    } else if t.kind == TY_BOOL {
        mi_ld_mem(rt, base, off, 1, false);
    } else {
        mi_ld_mem(rt, base, off, 8, false);
    }
}

fn mc_store_scalar_at(rt: u32, base: u32, off: i64, tid: u32) {
    if tid == NO_ID || tid >= g_ast_types.len {
        mc_fail(-1, 0, "internal: missing scalar type in native store");
        return;
    }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_INT {
        if t.storage == IS_VARINT {
            mc_fail(-1, 0, "varint store not yet implemented in native backend");
            return;
        }
        mi_st_mem(rt, base, off, mc_int_bytes(t.storage));
    } else if t.kind == TY_FLT {
        mi_st_mem(rt, base, off, if t.storage == FS_F32 { 4 } else { 8 });
    } else if t.kind == TY_BOOL {
        mi_st_mem(rt, base, off, 1);
    } else {
        mi_st_mem(rt, base, off, 8);
    }
}

// Copy `nbytes` from [src_reg] to [dst_reg]; may clobber V0..V3, R_X9..R_X11.
fn mc_emit_memcpy(dst_reg: u32, src_reg: u32, nbytes: i64) {
    if nbytes <= 0 { return; }
    if nbytes <= 64 {
        if dst_reg == R_X10 && src_reg == R_X9 {
            mi_mov(R_X11, R_X9); mi_mov(R_X9, R_X10); mi_mov(R_X10, R_X11);
        } else if src_reg == R_X9 {
            mi_mov(R_X10, src_reg); if dst_reg != R_X9 { mi_mov(R_X9, dst_reg); }
        } else {
            if dst_reg != R_X9 { mi_mov(R_X9, dst_reg); }
            if src_reg != R_X10 { mi_mov(R_X10, src_reg); }
        }
        var off: i64 = 0;
        while off + 8 <= nbytes {
            mi_ld_mem(R_X11, R_X10, off, 8, false);
            mi_st_mem(R_X11, R_X9, off, 8);
            off += 8;
        }
        while off + 4 <= nbytes {
            mi_ld_mem(R_X11, R_X10, off, 4, false);
            mi_st_mem(R_X11, R_X9, off, 4);
            off += 4;
        }
        while off < nbytes {
            mi_ld_mem(R_X11, R_X10, off, 1, false);
            mi_st_mem(R_X11, R_X9, off, 1);
            off += 1;
        }
        return;
    }
    if dst_reg != R_X0 {
        if src_reg == R_X0 { mi_mov(R_X10, R_X0); mi_mov(R_X0, dst_reg); mi_mov(R_X1, R_X10); }
        else { mi_mov(R_X0, dst_reg); if src_reg != R_X1 { mi_mov(R_X1, src_reg); } }
    } else if src_reg != R_X1 {
        mi_mov(R_X1, src_reg);
    }
    mi_mov_i64(R_X2, nbytes);
    mi_call_c_i3(g_mc_imp_memcpy, 3);
}

// Zero-fill `nbytes` at [dst_reg]; may clobber V0..V2, R_X9.
fn mc_emit_zero(dst_reg: u32, nbytes: i64) {
    if nbytes <= 0 { return; }
    if nbytes <= 64 {
        if dst_reg != R_X9 { mi_mov(R_X9, dst_reg); }
        var off: i64 = 0;
        while off + 8 <= nbytes { mi_st_mem(R_XZR, R_X9, off, 8); off += 8; }
        while off + 4 <= nbytes { mi_st_mem(R_XZR, R_X9, off, 4); off += 4; }
        while off < nbytes { mi_st_mem(R_XZR, R_X9, off, 1); off += 1; }
        return;
    }
    if dst_reg != R_X0 { mi_mov(R_X0, dst_reg); }
    mi_mov_i64(R_X1, 0);
    mi_mov_i64(R_X2, nbytes);
    mi_call_c_i3(g_mc_imp_memset, 3);
}

// ---- Pure-K In-Binary Runtime Helpers (ARM64 + x86_64 Linux/Windows) -------

fn mc_emit_runtime_helpers_x64() {
    if mi_is_win() {
        g_mc_imp_getstdhandle = x64_intern_import("GetStdHandle", X64_DLL_KERNEL32);
        g_mc_imp_writefile = x64_intern_import("WriteFile", X64_DLL_KERNEL32);
        g_mc_imp_exit = x64_intern_import("ExitProcess", X64_DLL_KERNEL32);
        g_mc_imp_malloc = x64_intern_import("malloc", X64_DLL_LIBC);
        g_mc_imp_realloc = x64_intern_import("realloc", X64_DLL_LIBC);
        g_mc_imp_free = x64_intern_import("free", X64_DLL_LIBC);
        g_mc_imp_memcpy = x64_intern_import("memcpy", X64_DLL_LIBC);
        g_mc_imp_memmove = x64_intern_import("memmove", X64_DLL_LIBC);
        g_mc_imp_memset = x64_intern_import("memset", X64_DLL_LIBC);
        g_mc_imp_snprintf = x64_intern_import("_snprintf", X64_DLL_LIBC);
    } else {
        g_mc_imp_write = x64_intern_import("write", X64_DLL_LIBC);
        g_mc_imp_exit = x64_intern_import("exit", X64_DLL_LIBC);
        g_mc_imp_malloc = x64_intern_import("malloc", X64_DLL_LIBC);
        g_mc_imp_realloc = x64_intern_import("realloc", X64_DLL_LIBC);
        g_mc_imp_free = x64_intern_import("free", X64_DLL_LIBC);
        g_mc_imp_memcpy = x64_intern_import("memcpy", X64_DLL_LIBC);
        g_mc_imp_memmove = x64_intern_import("memmove", X64_DLL_LIBC);
        g_mc_imp_memset = x64_intern_import("memset", X64_DLL_LIBC);
        g_mc_imp_snprintf = x64_intern_import("snprintf", X64_DLL_LIBC);
    }

    // 1. __k_rt_write_all(V0=fd[RAX], V1=ptr[RDI], V2=len[RSI])
    x64_bind_label(g_mc_rt_write_all);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 48);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_st_mem(X64_R12, X64_RBP, -16, 8);
    x64_st_mem(X64_R13, X64_RBP, -24, 8);
    x64_mov_rr(X64_RBX, X64_RAX); // fd
    x64_mov_rr(X64_R12, X64_RDI); // ptr
    x64_mov_rr(X64_R13, X64_RSI); // rem
    let wa_loop = x64_new_label();
    let wa_done = x64_new_label();
    if mi_is_win() {
        let got_std = x64_new_label();
        x64_mov_i64(X64_RCX, -11); // STD_OUTPUT_HANDLE
        x64_cmp_imm(X64_RBX, 2);
        x64_jcc_lbl(XCC_NE, got_std);
        x64_mov_i64(X64_RCX, -12); // STD_ERROR_HANDLE
        x64_bind_label(got_std);
        x64_sub_imm(X64_RSP, 32);
        x64_call_import(g_mc_imp_getstdhandle);
        x64_add_imm(X64_RSP, 32);
        x64_mov_rr(X64_RBX, X64_RAX);
        x64_bind_label(wa_loop);
        x64_cmp_imm(X64_R13, 0);
        x64_jcc_lbl(XCC_LE, wa_done);
        x64_sub_imm(X64_RSP, 48); // 32B shadow + 8B 5th arg + 8B align
        x64_mov_rr(X64_RCX, X64_RBX);
        x64_mov_rr(X64_RDX, X64_R12);
        x64_mov_rr(X64_R8, X64_R13);
        x64_lea_disp(X64_R9, X64_RBP, -32);
        x64_st_zero(X64_RSP, 32, 8); // lpOverlapped = NULL
        x64_call_import(g_mc_imp_writefile);
        x64_add_imm(X64_RSP, 48);
        x64_uxtw(X64_RAX, X64_RAX);
        x64_test_rr(X64_RAX, X64_RAX);
        x64_jcc_lbl(XCC_E, wa_done);
        x64_ld_mem(X64_RAX, X64_RBP, -32, 4, false);
        x64_test_rr(X64_RAX, X64_RAX);
        x64_jcc_lbl(XCC_E, wa_done);
        x64_add_rr(X64_R12, X64_RAX);
        x64_sub_rr(X64_R13, X64_RAX);
        x64_jmp_lbl(wa_loop);
    } else {
        x64_bind_label(wa_loop);
        x64_cmp_imm(X64_R13, 0);
        x64_jcc_lbl(XCC_LE, wa_done);
        x64_mov_rr(X64_RDI, X64_RBX);
        x64_mov_rr(X64_RSI, X64_R12);
        x64_mov_rr(X64_RDX, X64_R13);
        x64_call_import(g_mc_imp_write);
        x64_cmp_imm(X64_RAX, 0);
        x64_jcc_lbl(XCC_LE, wa_done);
        x64_add_rr(X64_R12, X64_RAX);
        x64_sub_rr(X64_R13, X64_RAX);
        x64_jmp_lbl(wa_loop);
    }
    x64_bind_label(wa_done);
    x64_ld_mem(X64_R13, X64_RBP, -24, 8, false);
    x64_ld_mem(X64_R12, X64_RBP, -16, 8, false);
    x64_ld_mem(X64_RBX, X64_RBP, -8, 8, false);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_ret();

    // 2. __k_rt_print_str(V0=ptr[RAX], V1=len[RDI])
    x64_bind_label(g_mc_rt_print_str);
    x64_mov_rr(X64_RSI, X64_RDI);
    x64_mov_rr(X64_RDI, X64_RAX);
    x64_mov_i64(X64_RAX, 1);
    x64_jmp_lbl(g_mc_rt_write_all);

    // 3. __k_rt_print_nl()
    x64_bind_label(g_mc_rt_print_nl);
    x64_mov_i64(X64_RAX, 1);
    x64_lea_rel(X64_RDI, REL_RODATA, g_mc_ro_nl);
    x64_mov_i64(X64_RSI, 1);
    x64_jmp_lbl(g_mc_rt_write_all);

    // 4. __k_rt_print_u64(V0=val[RAX])
    x64_bind_label(g_mc_rt_print_u64);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 32);
    x64_mov_rr(X64_RSI, X64_RBP); // end
    x64_mov_rr(X64_RDI, X64_RBP); // cur
    x64_mov_i64(X64_R8, 10);
    let pu_loop = x64_new_label();
    x64_bind_label(pu_loop);
    x64_xor_r32_r32(X64_RDX, X64_RDX);
    x64_div(X64_R8);              // RAX = q, RDX = r
    x64_add_imm(X64_RDX, 48);
    x64_sub_imm(X64_RDI, 1);
    x64_st_mem(X64_RDX, X64_RDI, 0, 1);
    x64_test_rr(X64_RAX, X64_RAX);
    x64_jcc_lbl(XCC_NE, pu_loop);
    x64_sub_rr(X64_RSI, X64_RDI); // len = end - cur
    x64_mov_i64(X64_RAX, 1);      // fd = 1
    x64_call_lbl(g_mc_rt_write_all);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_ret();

    // 5. __k_rt_print_i64(V0=val[RAX])
    x64_bind_label(g_mc_rt_print_i64);
    x64_cmp_imm(X64_RAX, 0);
    x64_jcc_lbl(XCC_GE, g_mc_rt_print_u64);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 32);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_neg(X64_RAX);
    x64_mov_rr(X64_RBX, X64_RAX);
    x64_mov_i64(X64_R9, 45); // '-'
    x64_st_mem(X64_R9, X64_RBP, -16, 1);
    x64_mov_i64(X64_RAX, 1);
    x64_lea_disp(X64_RDI, X64_RBP, -16);
    x64_mov_i64(X64_RSI, 1);
    x64_call_lbl(g_mc_rt_write_all);
    x64_mov_rr(X64_RAX, X64_RBX);
    x64_call_lbl(g_mc_rt_print_u64);
    x64_ld_mem(X64_RBX, X64_RBP, -8, 8, false);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_ret();

    // 6. __k_rt_print_bool(V0=val[RAX])
    x64_bind_label(g_mc_rt_print_bool);
    let pb_false = x64_new_label();
    x64_test_rr(X64_RAX, X64_RAX);
    x64_jcc_lbl(XCC_E, pb_false);
    x64_mov_i64(X64_RAX, 1);
    x64_lea_rel(X64_RDI, REL_RODATA, g_mc_ro_true);
    x64_mov_i64(X64_RSI, 4);
    x64_jmp_lbl(g_mc_rt_write_all);
    x64_bind_label(pb_false);
    x64_mov_i64(X64_RAX, 1);
    x64_lea_rel(X64_RDI, REL_RODATA, g_mc_ro_false);
    x64_mov_i64(X64_RSI, 5);
    x64_jmp_lbl(g_mc_rt_write_all);

    // 7. __k_rt_print_f64(V0=f64_bits[RAX])
    x64_bind_label(g_mc_rt_print_f64);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 80);
    if mi_is_win() {
        x64_movq_xmm_gp(3, X64_RAX);
        x64_mov_rr(X64_R9, X64_RAX);
        x64_lea_disp(X64_RCX, X64_RBP, -64);
        x64_mov_i64(X64_RDX, 64);
        x64_lea_rel(X64_R8, REL_RODATA, g_mc_ro_f64_fmt);
        x64_sub_imm(X64_RSP, 32);
        x64_call_import(g_mc_imp_snprintf);
        x64_add_imm(X64_RSP, 32);
    } else {
        x64_movq_xmm_gp(0, X64_RAX);
        x64_lea_disp(X64_RDI, X64_RBP, -64);
        x64_mov_i64(X64_RSI, 64);
        x64_lea_rel(X64_RDX, REL_RODATA, g_mc_ro_f64_fmt);
        x64_mov_i64(X64_RAX, 1); // AL = 1 XMM vararg
        x64_call_import(g_mc_imp_snprintf);
    }
    x64_sxtw(X64_RAX, X64_RAX);
    let pf_done = x64_new_label();
    x64_cmp_imm(X64_RAX, 0);
    x64_jcc_lbl(XCC_LE, pf_done);
    // Append ".0" if formatted string contains only optional '-' and digits (matches k_fmt_f64!)
    x64_lea_disp(X64_RDI, X64_RBP, -64);
    x64_mov_rr(X64_R9, X64_RDI);
    x64_mov_rr(X64_R10, X64_RAX);
    let pf_scan = x64_new_label();
    let pf_write = x64_new_label();
    x64_bind_label(pf_scan);
    x64_test_rr(X64_R10, X64_R10);
    x64_jcc_lbl(XCC_E, pf_write);
    x64_ld_mem(X64_R11, X64_R9, 0, 1, false);
    x64_cmp_imm(X64_R11, 46); // '.'
    x64_jcc_lbl(XCC_E, pf_write);
    x64_cmp_imm(X64_R11, 101); // 'e'
    x64_jcc_lbl(XCC_E, pf_write);
    x64_cmp_imm(X64_R11, 69); // 'E'
    x64_jcc_lbl(XCC_E, pf_write);
    x64_cmp_imm(X64_R11, 110); // 'n' (nan/inf)
    x64_jcc_lbl(XCC_E, pf_write);
    x64_cmp_imm(X64_R11, 105); // 'i' (inf)
    x64_jcc_lbl(XCC_E, pf_write);
    x64_add_imm(X64_R9, 1);
    x64_sub_imm(X64_R10, 1);
    x64_test_rr(X64_R10, X64_R10);
    x64_jcc_lbl(XCC_NE, pf_scan);
    // All chars were digits/'-' -> append ".0"
    x64_mov_i64(X64_R11, 46); x64_st_mem(X64_R11, X64_R9, 0, 1);
    x64_mov_i64(X64_R11, 48); x64_st_mem(X64_R11, X64_R9, 1, 1);
    x64_add_imm(X64_RAX, 2);
    x64_bind_label(pf_write);
    x64_mov_rr(X64_RSI, X64_RAX);
    x64_mov_i64(X64_RAX, 1);
    x64_lea_disp(X64_RDI, X64_RBP, -64);
    x64_call_lbl(g_mc_rt_write_all);
    x64_bind_label(pf_done);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_ret();

    // 8. __k_rt_abort(V0=msg_ptr[RAX], V1=msg_len[RDI])
    x64_bind_label(g_mc_rt_abort);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 32);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_st_mem(X64_R12, X64_RBP, -16, 8);
    x64_mov_rr(X64_RBX, X64_RAX);
    x64_mov_rr(X64_R12, X64_RDI);
    x64_mov_i64(X64_RAX, 2);
    x64_lea_rel(X64_RDI, REL_RODATA, g_mc_ro_err_pfx);
    x64_mov_i64(X64_RSI, 21);
    x64_call_lbl(g_mc_rt_write_all);
    x64_mov_i64(X64_RAX, 2);
    x64_mov_rr(X64_RDI, X64_RBX);
    x64_mov_rr(X64_RSI, X64_R12);
    x64_call_lbl(g_mc_rt_write_all);
    x64_mov_i64(X64_RAX, 2);
    x64_lea_rel(X64_RDI, REL_RODATA, g_mc_ro_nl);
    x64_mov_i64(X64_RSI, 1);
    x64_call_lbl(g_mc_rt_write_all);
    x64_mov_i64(X64_RAX, 1);
    mi_call_c_i3(g_mc_imp_exit, 1);
    x64_ret();

    // 9. __k_rt_vec_ensure(V0=hdr_ptr[RAX], V1=elem_sz[RDI], V2=need_cap[RSI])
    x64_bind_label(g_mc_rt_vec_ensure);
    x64_ld_mem(X64_R9, X64_RAX, 16, 8, false);
    let ve_ok = x64_new_label();
    x64_cmp_rr(X64_RSI, X64_R9);
    x64_jcc_lbl(XCC_LE, ve_ok);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 32);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_st_mem(X64_R12, X64_RBP, -16, 8);
    x64_st_mem(X64_R13, X64_RBP, -24, 8);
    x64_mov_rr(X64_RBX, X64_RAX); // hdr
    x64_mov_rr(X64_R12, X64_RDI); // elem_sz
    x64_lea_sib(X64_R13, X64_R9, X64_R9, 0); // cap * 2
    let ve_c1 = x64_new_label();
    x64_cmp_imm(X64_R13, 8);
    x64_jcc_lbl(XCC_GE, ve_c1);
    x64_mov_i64(X64_R13, 8);
    x64_bind_label(ve_c1);
    let ve_c2 = x64_new_label();
    x64_cmp_rr(X64_R13, X64_RSI);
    x64_jcc_lbl(XCC_GE, ve_c2);
    x64_mov_rr(X64_R13, X64_RSI);
    x64_bind_label(ve_c2);
    x64_ld_mem(X64_RAX, X64_RBX, 0, 8, false); // old ptr
    x64_mov_rr(X64_RDI, X64_R13);
    x64_imul_rr(X64_RDI, X64_R12);             // total bytes
    mi_call_c_i3(g_mc_imp_realloc, 2);
    let ve_nn = x64_new_label();
    x64_test_rr(X64_RAX, X64_RAX);
    x64_jcc_lbl(XCC_NE, ve_nn);
    x64_lea_rel(X64_RAX, REL_RODATA, g_mc_ro_err_oom);
    x64_mov_i64(X64_RDI, 13);
    x64_call_lbl(g_mc_rt_abort);
    x64_bind_label(ve_nn);
    x64_st_mem(X64_RAX, X64_RBX, 0, 8);
    x64_st_mem(X64_R13, X64_RBX, 16, 8);
    x64_ld_mem(X64_R13, X64_RBP, -24, 8, false);
    x64_ld_mem(X64_R12, X64_RBP, -16, 8, false);
    x64_ld_mem(X64_RBX, X64_RBP, -8, 8, false);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_bind_label(ve_ok);
    x64_ret();

    // 10. __k_rt_slice_eq(V0=p1[RAX], V1=n1[RDI], V2=p2[RSI], V3=n2[RDX], V4=elem_sz[RCX]) -> V0
    x64_bind_label(g_mc_rt_slice_eq);
    let se_no = x64_new_label();
    let se_yes = x64_new_label();
    let se_loop = x64_new_label();
    x64_cmp_rr(X64_RDI, X64_RDX);
    x64_jcc_lbl(XCC_NE, se_no);
    x64_imul_rr(X64_RDI, X64_RCX); // total bytes
    x64_test_rr(X64_RDI, X64_RDI);
    x64_jcc_lbl(XCC_E, se_yes);
    x64_bind_label(se_loop);
    x64_ld_mem(X64_R9, X64_RAX, 0, 1, false);
    x64_ld_mem(X64_R10, X64_RSI, 0, 1, false);
    x64_cmp_rr(X64_R9, X64_R10);
    x64_jcc_lbl(XCC_NE, se_no);
    x64_add_imm(X64_RAX, 1);
    x64_add_imm(X64_RSI, 1);
    x64_sub_imm(X64_RDI, 1);
    x64_jcc_lbl(XCC_NE, se_loop);
    x64_bind_label(se_yes);
    x64_mov_i64(X64_RAX, 1);
    x64_ret();
    x64_bind_label(se_no);
    x64_xor_r32_r32(X64_RAX, X64_RAX);
    x64_ret();

    // 11. __k_rt_str_bytes(V0=hdr_ptr[RAX], V1=src_ptr[RDI], V2=src_len[RSI])
    x64_bind_label(g_mc_rt_str_bytes);
    let sb_done = x64_new_label();
    x64_cmp_imm(X64_RSI, 0);
    x64_jcc_lbl(XCC_LE, sb_done);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 32);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_st_mem(X64_R12, X64_RBP, -16, 8);
    x64_st_mem(X64_R13, X64_RBP, -24, 8);
    x64_mov_rr(X64_RBX, X64_RAX); // hdr
    x64_mov_rr(X64_R12, X64_RDI); // src
    x64_mov_rr(X64_R13, X64_RSI); // len
    x64_ld_mem(X64_R9, X64_RBX, 8, 8, false);
    x64_mov_rr(X64_RSI, X64_R9);
    x64_add_rr(X64_RSI, X64_R13); // need_cap = old_len + src_len
    x64_mov_rr(X64_RAX, X64_RBX);
    x64_mov_i64(X64_RDI, 1);
    x64_call_lbl(g_mc_rt_vec_ensure);
    x64_ld_mem(X64_RAX, X64_RBX, 0, 8, false); // dst_ptr
    x64_ld_mem(X64_R9, X64_RBX, 8, 8, false);  // old_len
    x64_mov_rr(X64_R10, X64_R9);
    x64_add_rr(X64_R10, X64_R13);
    x64_st_mem(X64_R10, X64_RBX, 8, 8);
    x64_add_rr(X64_RAX, X64_R9);               // dst = dst_ptr + old_len
    x64_mov_rr(X64_RDI, X64_R12);              // src
    x64_mov_rr(X64_RSI, X64_R13);              // len
    mi_call_c_i3(g_mc_imp_memcpy, 3);
    x64_ld_mem(X64_R13, X64_RBP, -24, 8, false);
    x64_ld_mem(X64_R12, X64_RBP, -16, 8, false);
    x64_ld_mem(X64_RBX, X64_RBP, -8, 8, false);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_bind_label(sb_done);
    x64_ret();

    // 12. __k_rt_str_u64(V0=hdr_ptr[RAX], V1=val[RDI])
    x64_bind_label(g_mc_rt_str_u64);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 48);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_mov_rr(X64_RBX, X64_RAX);
    x64_mov_rr(X64_RAX, X64_RDI);
    x64_lea_disp(X64_RSI, X64_RBP, -16); // end
    x64_mov_rr(X64_RDI, X64_RSI);        // cur
    x64_mov_i64(X64_R8, 10);
    let su_loop = x64_new_label();
    x64_bind_label(su_loop);
    x64_xor_r32_r32(X64_RDX, X64_RDX);
    x64_div(X64_R8);
    x64_add_imm(X64_RDX, 48);
    x64_sub_imm(X64_RDI, 1);
    x64_st_mem(X64_RDX, X64_RDI, 0, 1);
    x64_test_rr(X64_RAX, X64_RAX);
    x64_jcc_lbl(XCC_NE, su_loop);
    x64_sub_rr(X64_RSI, X64_RDI); // len = end - cur
    x64_mov_rr(X64_RAX, X64_RBX);
    x64_call_lbl(g_mc_rt_str_bytes);
    x64_ld_mem(X64_RBX, X64_RBP, -8, 8, false);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_ret();

    // 13. __k_rt_str_i64(V0=hdr_ptr[RAX], V1=val[RDI])
    x64_bind_label(g_mc_rt_str_i64);
    x64_cmp_imm(X64_RDI, 0);
    x64_jcc_lbl(XCC_GE, g_mc_rt_str_u64);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 32);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_st_mem(X64_R12, X64_RBP, -16, 8);
    x64_mov_rr(X64_RBX, X64_RAX);
    x64_neg(X64_RDI);
    x64_mov_rr(X64_R12, X64_RDI);
    x64_mov_i64(X64_R9, 45);
    x64_st_mem(X64_R9, X64_RBP, -24, 1);
    x64_mov_rr(X64_RAX, X64_RBX);
    x64_lea_disp(X64_RDI, X64_RBP, -24);
    x64_mov_i64(X64_RSI, 1);
    x64_call_lbl(g_mc_rt_str_bytes);
    x64_mov_rr(X64_RAX, X64_RBX);
    x64_mov_rr(X64_RDI, X64_R12);
    x64_call_lbl(g_mc_rt_str_u64);
    x64_ld_mem(X64_R12, X64_RBP, -16, 8, false);
    x64_ld_mem(X64_RBX, X64_RBP, -8, 8, false);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_ret();

    // 14. __k_rt_str_bool(V0=hdr_ptr[RAX], V1=val[RDI])
    x64_bind_label(g_mc_rt_str_bool);
    let sbool_f = x64_new_label();
    x64_test_rr(X64_RDI, X64_RDI);
    x64_jcc_lbl(XCC_E, sbool_f);
    x64_lea_rel(X64_RDI, REL_RODATA, g_mc_ro_true);
    x64_mov_i64(X64_RSI, 4);
    x64_jmp_lbl(g_mc_rt_str_bytes);
    x64_bind_label(sbool_f);
    x64_lea_rel(X64_RDI, REL_RODATA, g_mc_ro_false);
    x64_mov_i64(X64_RSI, 5);
    x64_jmp_lbl(g_mc_rt_str_bytes);

    // 15. __k_rt_str_f64(V0=hdr_ptr[RAX], V1=f64_bits[RDI])
    x64_bind_label(g_mc_rt_str_f64);
    x64_push(X64_RBP);
    x64_mov_rr(X64_RBP, X64_RSP);
    x64_sub_imm(X64_RSP, 80);
    x64_st_mem(X64_RBX, X64_RBP, -8, 8);
    x64_mov_rr(X64_RBX, X64_RAX);
    if mi_is_win() {
        x64_movq_xmm_gp(3, X64_RDI);
        x64_mov_rr(X64_R9, X64_RDI);
        x64_lea_disp(X64_RCX, X64_RBP, -80);
        x64_mov_i64(X64_RDX, 64);
        x64_lea_rel(X64_R8, REL_RODATA, g_mc_ro_f64_fmt);
        x64_sub_imm(X64_RSP, 32);
        x64_call_import(g_mc_imp_snprintf);
        x64_add_imm(X64_RSP, 32);
    } else {
        x64_movq_xmm_gp(0, X64_RDI);
        x64_lea_disp(X64_RDI, X64_RBP, -80);
        x64_mov_i64(X64_RSI, 64);
        x64_lea_rel(X64_RDX, REL_RODATA, g_mc_ro_f64_fmt);
        x64_mov_i64(X64_RAX, 1);
        x64_call_import(g_mc_imp_snprintf);
    }
    x64_sxtw(X64_RAX, X64_RAX);
    let sf_done = x64_new_label();
    x64_cmp_imm(X64_RAX, 0);
    x64_jcc_lbl(XCC_LE, sf_done);
    x64_lea_disp(X64_RDI, X64_RBP, -80);
    x64_mov_rr(X64_R9, X64_RDI);
    x64_mov_rr(X64_R10, X64_RAX);
    let sf_scan = x64_new_label();
    let sf_write = x64_new_label();
    x64_bind_label(sf_scan);
    x64_test_rr(X64_R10, X64_R10);
    x64_jcc_lbl(XCC_E, sf_write);
    x64_ld_mem(X64_R11, X64_R9, 0, 1, false);
    x64_cmp_imm(X64_R11, 46); x64_jcc_lbl(XCC_E, sf_write);
    x64_cmp_imm(X64_R11, 101); x64_jcc_lbl(XCC_E, sf_write);
    x64_cmp_imm(X64_R11, 69); x64_jcc_lbl(XCC_E, sf_write);
    x64_cmp_imm(X64_R11, 110); x64_jcc_lbl(XCC_E, sf_write);
    x64_cmp_imm(X64_R11, 105); x64_jcc_lbl(XCC_E, sf_write);
    x64_add_imm(X64_R9, 1);
    x64_sub_imm(X64_R10, 1);
    x64_test_rr(X64_R10, X64_R10);
    x64_jcc_lbl(XCC_NE, sf_scan);
    x64_mov_i64(X64_R11, 46); x64_st_mem(X64_R11, X64_R9, 0, 1);
    x64_mov_i64(X64_R11, 48); x64_st_mem(X64_R11, X64_R9, 1, 1);
    x64_add_imm(X64_RAX, 2);
    x64_bind_label(sf_write);
    x64_mov_rr(X64_RSI, X64_RAX);
    x64_mov_rr(X64_RAX, X64_RBX);
    x64_lea_disp(X64_RDI, X64_RBP, -80);
    x64_call_lbl(g_mc_rt_str_bytes);
    x64_bind_label(sf_done);
    x64_ld_mem(X64_RBX, X64_RBP, -8, 8, false);
    x64_mov_rr(X64_RSP, X64_RBP);
    x64_pop(X64_RBP);
    x64_ret();
}

fn mc_emit_runtime_helpers() {
    g_mc_ro_nl = mc_rodata_add("\n");
    g_mc_ro_true = mc_rodata_add("true");
    g_mc_ro_false = mc_rodata_add("false");
    g_mc_ro_f64_fmt = mc_rodata_add("%.15g");
    g_mc_ro_err_pfx = mc_rodata_add("klang runtime error: ");
    g_mc_ro_err_oob = mc_rodata_add("index out of bounds");
    g_mc_ro_err_div0 = mc_rodata_add("division by zero");
    g_mc_ro_err_divo = mc_rodata_add("division overflow");
    g_mc_ro_err_asrt = mc_rodata_add("assertion failed");
    g_mc_ro_err_oom = mc_rodata_add("out of memory");

    g_mc_rt_write_all = mi_new_label();
    g_mc_rt_print_str = mi_new_label();
    g_mc_rt_print_nl = mi_new_label();
    g_mc_rt_print_u64 = mi_new_label();
    g_mc_rt_print_i64 = mi_new_label();
    g_mc_rt_print_bool = mi_new_label();
    g_mc_rt_print_f64 = mi_new_label();
    g_mc_rt_abort = mi_new_label();
    g_mc_rt_vec_ensure = mi_new_label();
    g_mc_rt_slice_eq = mi_new_label();
    g_mc_rt_str_bytes = mi_new_label();
    g_mc_rt_str_u64 = mi_new_label();
    g_mc_rt_str_i64 = mi_new_label();
    g_mc_rt_str_bool = mi_new_label();
    g_mc_rt_str_f64 = mi_new_label();
    g_mc_rt_init_globals = mi_new_label();

    if mi_is_x64() {
        mc_emit_runtime_helpers_x64();
        return;
    }

    if mi_is_linux() {
        g_mc_imp_write = mc_intern_import("write");
        g_mc_imp_exit = mc_intern_import("exit");
        g_mc_imp_malloc = mc_intern_import("malloc");
        g_mc_imp_realloc = mc_intern_import("realloc");
        g_mc_imp_free = mc_intern_import("free");
        g_mc_imp_memcpy = mc_intern_import("memcpy");
        g_mc_imp_memmove = mc_intern_import("memmove");
        g_mc_imp_memset = mc_intern_import("memset");
        g_mc_imp_snprintf = mc_intern_import("snprintf");
    } else {
        g_mc_imp_write = mc_intern_import("_write");
        g_mc_imp_exit = mc_intern_import("_exit");
        g_mc_imp_malloc = mc_intern_import("_malloc");
        g_mc_imp_realloc = mc_intern_import("_realloc");
        g_mc_imp_free = mc_intern_import("_free");
        g_mc_imp_memcpy = mc_intern_import("_memcpy");
        g_mc_imp_memmove = mc_intern_import("_memmove");
        g_mc_imp_memset = mc_intern_import("_memset");
        g_mc_imp_snprintf = mc_intern_import("_snprintf");
    }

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
    if mi_is_linux() { a64_fmov_d_from_x(0, R_X0); }
    else { a64_str64_uoff(R_X0, R_SP, 0); } // vararg 0: double bits on stack (Apple ARM64) or d0 (AAPCS64)
    a64_add_imm(R_X0, R_SP, 16, false);     // buf[64]
    a64_mov_i64(R_X1, 64);
    a64_adrp_add(R_X2, REL_RODATA, g_mc_ro_f64_fmt);
    a64_bl_import(g_mc_imp_snprintf);
    let pf_done = mc_new_label();
    a64_cmp_imm(R_X0, 0);
    a64_bcond_lbl(CC_LE, pf_done);
    // Append ".0" if formatted string contains only digits/'-' (matches k_fmt_f64!)
    a64_add_imm(R_X9, R_SP, 16, false);
    a64_mov(R_X10, R_X0);
    let pf_scan = mc_new_label();
    let pf_write = mc_new_label();
    mc_bind_label(pf_scan);
    a64_cbz_lbl(R_X10, pf_write);
    a64_ld_mem(R_X11, R_X9, 0, 1, false);
    a64_cmp_imm(R_X11, 46); a64_bcond_lbl(CC_EQ, pf_write);
    a64_cmp_imm(R_X11, 101); a64_bcond_lbl(CC_EQ, pf_write);
    a64_cmp_imm(R_X11, 69); a64_bcond_lbl(CC_EQ, pf_write);
    a64_cmp_imm(R_X11, 110); a64_bcond_lbl(CC_EQ, pf_write);
    a64_cmp_imm(R_X11, 105); a64_bcond_lbl(CC_EQ, pf_write);
    a64_add_imm(R_X9, R_X9, 1, false);
    a64_sub_imm(R_X10, R_X10, 1, false);
    a64_cbnz_lbl(R_X10, pf_scan);
    a64_mov_i64(R_X11, 46); a64_st_mem(R_X11, R_X9, 0, 1);
    a64_mov_i64(R_X11, 48); a64_st_mem(R_X11, R_X9, 1, 1);
    a64_add_imm(R_X0, R_X0, 2, false);
    mc_bind_label(pf_write);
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
    let ve_nn = mc_new_label();
    a64_cbnz_lbl(R_X0, ve_nn);
    a64_adrp_add(R_X0, REL_RODATA, g_mc_ro_err_oom);
    a64_mov_i64(R_X1, 13);
    a64_bl_lbl(g_mc_rt_abort);
    mc_bind_label(ve_nn);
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

    // 11. __k_rt_str_bytes(x0=hdr_ptr, x1=src_ptr, x2=src_len)
    mc_bind_label(g_mc_rt_str_bytes);
    let sb_done = mc_new_label();
    a64_cmp_imm(R_X2, 0);
    a64_bcond_lbl(CC_LE, sb_done);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_stp_pre(R_X21, R_X22, R_SP, -16);
    a64_mov(R_X19, R_X0); // hdr
    a64_mov(R_X20, R_X1); // src
    a64_mov(R_X21, R_X2); // len
    a64_ld_mem(R_X9, R_X19, 8, 8, false);
    a64_add_reg(R_X2, R_X9, R_X21);
    a64_mov_i64(R_X1, 1);
    a64_mov(R_X0, R_X19);
    a64_bl_lbl(g_mc_rt_vec_ensure);
    a64_ld_mem(R_X0, R_X19, 0, 8, false);
    a64_ld_mem(R_X9, R_X19, 8, 8, false);
    a64_add_reg(R_X10, R_X9, R_X21);
    a64_st_mem(R_X10, R_X19, 8, 8);
    a64_add_reg(R_X0, R_X0, R_X9);
    a64_mov(R_X1, R_X20);
    a64_mov(R_X2, R_X21);
    a64_bl_import(g_mc_imp_memcpy);
    a64_ldp_post(R_X21, R_X22, R_SP, 16);
    a64_ldp_post(R_X19, R_X20, R_SP, 16);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    mc_bind_label(sb_done);
    a64_ret();

    // 12. __k_rt_str_u64(x0=hdr_ptr, x1=val)
    mc_bind_label(g_mc_rt_str_u64);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_sub_imm(R_SP, R_SP, 32, false);
    a64_mov(R_X19, R_X0); // hdr
    a64_mov(R_X0, R_X1);  // val
    a64_add_imm(R_X1, R_SP, 32, false);
    a64_mov(R_X2, R_X1);
    a64_mov_i64(R_X3, 10);
    let su_loop = mc_new_label();
    mc_bind_label(su_loop);
    a64_udiv(R_X4, R_X0, R_X3);
    a64_msub(R_X5, R_X4, R_X3, R_X0);
    a64_add_imm(R_X5, R_X5, 48, false);
    a64_sub_imm(R_X2, R_X2, 1, false);
    a64_st_mem(R_X5, R_X2, 0, 1);
    a64_mov(R_X0, R_X4);
    a64_cbnz_lbl(R_X0, su_loop);
    a64_sub_reg(R_X2, R_X1, R_X2);
    a64_sub_reg(R_X1, R_X1, R_X2);
    a64_mov(R_X0, R_X19);
    a64_bl_lbl(g_mc_rt_str_bytes);
    a64_add_imm(R_SP, R_SP, 32, false);
    a64_ldp_post(R_X19, R_X20, R_SP, 16);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();

    // 13. __k_rt_str_i64(x0=hdr_ptr, x1=val)
    mc_bind_label(g_mc_rt_str_i64);
    a64_cmp_imm(R_X1, 0);
    a64_bcond_lbl(CC_GE, g_mc_rt_str_u64);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_sub_imm(R_SP, R_SP, 16, false);
    a64_mov(R_X19, R_X0);
    a64_neg(R_X20, R_X1);
    a64_mov_i64(R_X9, 45);
    a64_st_mem(R_X9, R_SP, 0, 1);
    a64_mov(R_X0, R_X19);
    a64_mov_sp(R_X1, R_SP);
    a64_mov_i64(R_X2, 1);
    a64_bl_lbl(g_mc_rt_str_bytes);
    a64_mov(R_X0, R_X19);
    a64_mov(R_X1, R_X20);
    a64_bl_lbl(g_mc_rt_str_u64);
    a64_add_imm(R_SP, R_SP, 16, false);
    a64_ldp_post(R_X19, R_X20, R_SP, 16);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();

    // 14. __k_rt_str_bool(x0=hdr_ptr, x1=val)
    mc_bind_label(g_mc_rt_str_bool);
    let sbool_f = mc_new_label();
    a64_cbz_lbl(R_X1, sbool_f);
    a64_adrp_add(R_X1, REL_RODATA, g_mc_ro_true);
    a64_mov_i64(R_X2, 4);
    a64_b_lbl(g_mc_rt_str_bytes);
    mc_bind_label(sbool_f);
    a64_adrp_add(R_X1, REL_RODATA, g_mc_ro_false);
    a64_mov_i64(R_X2, 5);
    a64_b_lbl(g_mc_rt_str_bytes);

    // 15. __k_rt_str_f64(x0=hdr_ptr, x1=f64_bits)
    mc_bind_label(g_mc_rt_str_f64);
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    a64_stp_pre(R_X19, R_X20, R_SP, -16);
    a64_sub_imm(R_SP, R_SP, 80, false);
    a64_mov(R_X19, R_X0);
    if mi_is_linux() { a64_fmov_d_from_x(0, R_X1); }
    else { a64_str64_uoff(R_X1, R_SP, 0); }
    a64_add_imm(R_X0, R_SP, 16, false);
    a64_mov_i64(R_X1, 64);
    a64_adrp_add(R_X2, REL_RODATA, g_mc_ro_f64_fmt);
    a64_bl_import(g_mc_imp_snprintf);
    let sf_done = mc_new_label();
    a64_cmp_imm(R_X0, 0);
    a64_bcond_lbl(CC_LE, sf_done);
    a64_add_imm(R_X9, R_SP, 16, false);
    a64_mov(R_X10, R_X0);
    let sf_scan = mc_new_label();
    let sf_write = mc_new_label();
    mc_bind_label(sf_scan);
    a64_cbz_lbl(R_X10, sf_write);
    a64_ld_mem(R_X11, R_X9, 0, 1, false);
    a64_cmp_imm(R_X11, 46); a64_bcond_lbl(CC_EQ, sf_write);
    a64_cmp_imm(R_X11, 101); a64_bcond_lbl(CC_EQ, sf_write);
    a64_cmp_imm(R_X11, 69); a64_bcond_lbl(CC_EQ, sf_write);
    a64_cmp_imm(R_X11, 110); a64_bcond_lbl(CC_EQ, sf_write);
    a64_cmp_imm(R_X11, 105); a64_bcond_lbl(CC_EQ, sf_write);
    a64_add_imm(R_X9, R_X9, 1, false);
    a64_sub_imm(R_X10, R_X10, 1, false);
    a64_cbnz_lbl(R_X10, sf_scan);
    a64_mov_i64(R_X11, 46); a64_st_mem(R_X11, R_X9, 0, 1);
    a64_mov_i64(R_X11, 48); a64_st_mem(R_X11, R_X9, 1, 1);
    a64_add_imm(R_X0, R_X0, 2, false);
    mc_bind_label(sf_write);
    a64_mov(R_X2, R_X0);
    a64_add_imm(R_X1, R_SP, 16, false);
    a64_mov(R_X0, R_X19);
    a64_bl_lbl(g_mc_rt_str_bytes);
    mc_bind_label(sf_done);
    a64_add_imm(R_SP, R_SP, 80, false);
    a64_ldp_post(R_X19, R_X20, R_SP, 16);
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();
}

// ---- Spec Reachability Collection ------------------------------------------

recursive fn mc_mark_spec_live(sp_id: u32) {
    if sp_id == NO_ID || sp_id >= g_tc_specs.len { return; }
    if g_mc_spec_lbl[sp_id as i64] != NO_ID { return; }
    let sp = g_tc_specs[sp_id as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if (sf.flags & (FNF_EXTERN | FNF_SPEC)) != 0 { return; }
    g_mc_spec_lbl[sp_id as i64] = mi_new_label();
    g_mc_live_specs.push(sp_id);
    if sp.body != NO_ID { mc_scan_calls_in(sp.body); }
}

recursive fn mc_scan_calls_in(nid: u32) {
    if nid == NO_ID || nid >= g_ast_nodes.len { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_BLOCK {
        if (n.flags & NF_FLAG6) != 0 { return; }
        var i: u32 = 0;
        while i < n.b { mc_scan_calls_in(g_ast_node_ids[(n.a + i) as i64]); i += 1; }
        mc_scan_calls_in(n.c);
        return;
    }
    if k == NK_EARLYBLOCK {
        mc_scan_calls_in(n.a);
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
        if (n.flags & NF_FLAG6) != 0 { return; }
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
        if (n.flags & NF_FLAG1) != 0 { mc_scan_calls_in(n.c); }
        else if (n.flags & NF_FLAG0) != 0 { mc_scan_calls_in(n.a); }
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
            else if g_tc_nsym[nid as i64] != NO_ID && g_tc_nbi[nid as i64] == B_NONE {
                mc_mark_spec_live(g_tc_nsym[nid as i64]);
            }
            var di: u32 = 0;
            while di < ci.dispatch_len {
                mc_mark_spec_live(g_tc_spec_ids[(ci.dispatch_off + di) as i64]);
                di += 1;
            }
            var fi_c: u32 = 0;
            while fi_c < ci.fmtspecs_len {
                mc_mark_spec_live(g_tc_spec_ids[(ci.fmtspecs_off + fi_c) as i64]);
                fi_c += 1;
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
    if kind == 4 {
        mc_fail(-1, 0, "internal: attempted to take address of register-allocated variable");
        return;
    }
    if kind == 3 {
        mi_lea_rel(rd, REL_BSS, g_mc_var_off[idx]);
        return;
    }
    let off = mc_ensure_local_slot(vid);
    if g_mc_var_kind[idx] == 2 {
        mi_ld_mem(rd, R_X29, off, 8, false);
    } else {
        mi_add_off(rd, R_X29, off);
    }
}

// ---- Per-Function Scalar Register Allocation & Pure-Expr Helpers -----------

fn mc_is_reg_scalar(tid: u32) -> bool {
    if tid == NO_ID { return false; }
    let k = g_ast_types[tid as i64].kind;
    k == TY_INT || k == TY_BOOL || k == TY_FLT
}

fn mc_mark_badreg(vid: u32) {
    if vid != NO_ID && vid < g_mc_var_badreg.len {
        g_mc_var_badreg[vid as i64] = 1;
    }
}

fn mc_add_reg_cand(vid: u32) {
    if vid == NO_ID || vid >= g_tc_vars.len { return; }
    let vd = g_tc_vars[vid as i64];
    if (vd.flags & (VF_ISGLOBAL | VF_CAPTURED | VF_ISTEMP)) != 0 { return; }
    if !mc_is_reg_scalar(vd.type_id) { return; }
    if g_mc_var_badreg[vid as i64] != 0 { return; }
    var i: i64 = 0;
    while i < g_mc_reg_cands.len {
        if g_mc_reg_cands[i] == vid { return; }
        i += 1;
    }
    g_mc_reg_cands.push(vid);
    g_mc_cand_ib_id.push(g_mc_cur_ib_id);
}

fn mc_note_cs_temp(need: i64) {
    if need > g_mc_need_cs_temps { g_mc_need_cs_temps = need; }
}

// Conservative AST scan collecting register candidates and marking any address-taken
// or ref-bound variable ineligible. Returns true if subtree contains any function call.
recursive fn mc_scan_reg_safety(nid: u32, in_addr: bool) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        if in_addr || (nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & TCNF_AUTOREF) != 0) {
            mc_mark_badreg(vid);
        }
        return false;
    }
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_STRLIT ||
       k == NK_NULLLIT || k == NK_CONTINUE || k == NK_FNDECL || k == NK_STRUCTDECL ||
       k == NK_ENUMDECL || k == NK_ALIASDECL {
        return false;
    }
    if k == NK_UNARY {
        return mc_scan_reg_safety(n.a, in_addr || n.op == TK_BITAND);
    }
    if k == NK_ASCAST {
        return mc_scan_reg_safety(n.a, false);
    }
    if k == NK_DOT {
        return mc_scan_reg_safety(n.a, true);
    }
    if k == NK_INDEX {
        let c1 = mc_scan_reg_safety(n.a, true);
        let c2 = mc_scan_reg_safety(n.b, false);
        return c1 || c2;
    }
    if k == NK_SLICEEXPR {
        let c1 = mc_scan_reg_safety(n.a, true);
        let c2 = mc_scan_reg_safety(n.b, false);
        let c3 = mc_scan_reg_safety(n.c, false);
        return c1 || c2 || c3;
    }
    if k == NK_BINARY {
        let lt_raw = tc_get_node_ty(n.a);
        let lt_eff = if lt_raw != NO_ID && g_ast_types[lt_raw as i64].kind == TY_REF {
            g_ast_types[lt_raw as i64].sub
        } else { lt_raw };
        let is_agg_eq = ((n.op == TK_EQ || n.op == TK_NEQ) && lt_eff != NO_ID &&
                         (g_ast_types[lt_eff as i64].kind == TY_SLICE || g_ast_types[lt_eff as i64].kind == TY_ARRAY ||
                          g_ast_types[lt_eff as i64].kind == TY_STRUCT)) ||
                        n.op == TK_DOTEQ || n.op == TK_DOTNEQ;
        let need_t = !is_agg_eq && !mc_expr_is_pure_nocall(n.b);
        if need_t {
            g_mc_bin_depth += 1;
            mc_note_cs_temp(g_mc_bin_depth);
        }
        let c1 = mc_scan_reg_safety(n.a, is_agg_eq);
        let c2 = mc_scan_reg_safety(n.b, is_agg_eq);
        if need_t { g_mc_bin_depth -= 1; }
        return c1 || c2 || is_agg_eq;
    }
    if k == NK_ASSIGN {
        let pointee = (g_tc_nflags[nid as i64] & TCNF_ASSIGN_POINTEE) != 0;
        let direct_id = !pointee && n.op != TK_DOTASSIGN && n.a != NO_ID &&
                        g_ast_nodes[n.a as i64].kind == NK_IDENT;
        let c1 = mc_scan_reg_safety(n.a, !direct_id);
        let c2 = mc_scan_reg_safety(n.b, false);
        return c1 || c2;
    }
    if k == NK_INCDEC {
        let direct_id = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT;
        return mc_scan_reg_safety(n.a, !direct_id);
    }
    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return false; }
        let vd = g_ast_vardecls[n.b as i64];
        if vd.destruct_len > 0 {
            let voff = g_tc_naux[nid as i64];
            var i: u32 = 0;
            while i < vd.destruct_len {
                mc_mark_badreg(g_tc_var_ids[(voff + i) as i64]);
                i += 1;
            }
            return mc_scan_reg_safety(g_ast_node_ids[vd.inits_off as i64], true);
        }
        if vd.names_len > 1 && vd.inits_len == 1 {
            let voff = g_tc_naux[nid as i64];
            var i: u32 = 0;
            while i < vd.names_len {
                mc_mark_badreg(g_tc_var_ids[(voff + i) as i64]);
                i += 1;
            }
            return mc_scan_reg_safety(g_ast_node_ids[vd.inits_off as i64], false);
        }
        let dcnt = bce_vardecl_def_count(nid);
        var hc = false;
        var i: u32 = 0;
        while i < dcnt {
            mc_add_reg_cand(bce_vardecl_def_at(nid, i));
            i += 1;
        }
        i = 0;
        while i < vd.inits_len {
            if mc_scan_reg_safety(g_ast_node_ids[(vd.inits_off + i) as i64], false) { hc = true; }
            i += 1;
        }
        return hc;
    }
    if k == NK_BLOCK {
        if (n.flags & NF_FLAG6) != 0 { return false; }
        var hc = false;
        var i: u32 = 0;
        while i < n.b {
            if mc_scan_reg_safety(g_ast_node_ids[(n.a + i) as i64], false) { hc = true; }
            i += 1;
        }
        if mc_scan_reg_safety(n.c, false) { hc = true; }
        return hc;
    }
    if k == NK_EARLYBLOCK {
        return mc_scan_reg_safety(n.a, false);
    }
    if k == NK_IFEXPR {
        let c1 = mc_scan_reg_safety(n.a, false);
        let c2 = mc_scan_reg_safety(n.b, false);
        let c3 = mc_scan_reg_safety(n.c, false);
        return c1 || c2 || c3;
    }
    if k == NK_WHILE {
        if !mi_is_x64() && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_BINARY {
            let cn = g_ast_nodes[n.a as i64];
            if cn.op == TK_LT || cn.op == TK_LTEQ || cn.op == TK_GT || cn.op == TK_GTEQ || cn.op == TK_EQ || cn.op == TK_NEQ {
                let cok, cval = mc_try_const_i64(cn.b, tc_get_node_ty(cn.a));
                if cok && (cval < 0 || cval > 4095) { mc_note_cs_temp(1); }
            }
        }
        let c1 = mc_scan_reg_safety(n.a, false);
        let c2 = mc_scan_reg_safety(n.b, false);
        return c1 || c2;
    }
    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let vdef = g_tc_nsym[nid as i64];
        let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        let ik = g_tc_naux[nid as i64] as u8;
        if ik == IK_RANGE || ik == IK_COUNT {
            mc_add_reg_cand(vdef);
            mc_add_reg_cand(idxdef);
            mc_note_cs_temp(1);
            let is_rng = g_ast_nodes[fd.iter as i64].kind == NK_RANGEEXPR;
            var hc = false;
            if is_rng {
                if mc_scan_reg_safety(g_ast_nodes[fd.iter as i64].a, false) { hc = true; }
                if mc_scan_reg_safety(g_ast_nodes[fd.iter as i64].b, false) { hc = true; }
            } else {
                if mc_scan_reg_safety(fd.iter, false) { hc = true; }
            }
            if mc_scan_reg_safety(fd.body, false) { hc = true; }
            return hc;
        }
        mc_mark_badreg(vdef);
        mc_add_reg_cand(idxdef);
        let c1 = mc_scan_reg_safety(fd.iter, true);
        let c2 = mc_scan_reg_safety(fd.body, false);
        return c1 || c2;
    }
    if k == NK_INLINEBLOCK {
        let prev_ib = g_mc_cur_ib_id;
        let prev_def = g_mc_ib_has_defer;
        let cstart = g_mc_reg_cands.len;
        var assigned_ib: i32 = 0;
        if g_mc_ib_depth == 0 {
            assigned_ib = g_mc_next_ib_id;
            g_mc_next_ib_id += 1;
            g_mc_cur_ib_id = assigned_ib;
            g_mc_ib_has_defer = false;
        } else {
            g_mc_cur_ib_id = 0;
        }
        g_mc_ib_depth += 1;
        let hc = mc_scan_reg_safety(n.c, false);
        g_mc_ib_depth -= 1;
        if assigned_ib != 0 && g_mc_ib_has_defer {
            var ci = cstart;
            while ci < g_mc_cand_ib_id.len {
                if g_mc_cand_ib_id[ci] == assigned_ib { g_mc_cand_ib_id[ci] = 0; }
                ci += 1;
            }
        }
        g_mc_cur_ib_id = prev_ib;
        g_mc_ib_has_defer = prev_def || g_mc_ib_has_defer;
        return hc;
    }
    if k == NK_DEFER {
        g_mc_ib_has_defer = true;
        return mc_scan_reg_safety(n.a, false);
    }
    if k == NK_LOOPEXPR || k == NK_BREAK {
        return mc_scan_reg_safety(n.a, false);
    }
    if k == NK_RETURN {
        var hc = false;
        if n.a != NO_ID {
            var i: u32 = 0;
            while i < n.b {
                if mc_scan_reg_safety(g_ast_node_ids[(n.a + i) as i64], false) { hc = true; }
                i += 1;
            }
        }
        return hc;
    }
    if k == NK_MATCHEXPR {
        let st_raw = tc_get_node_ty(n.a);
        let st = if st_raw != NO_ID && g_ast_types[st_raw as i64].kind == TY_REF {
            g_ast_types[st_raw as i64].sub
        } else { st_raw };
        let is_enum = st != NO_ID && g_ast_types[st as i64].kind == TY_ENUM;
        var hc = mc_scan_reg_safety(n.a, is_enum);
        var ai: u32 = 0;
        while ai < n.c {
            let arm_idx = n.b + ai;
            let binder = if arm_idx < g_tc_arm_binder.len { g_tc_arm_binder[arm_idx as i64] } else { NO_ID };
            mc_mark_badreg(binder);
            if mc_scan_reg_safety(g_ast_arms[arm_idx as i64].body, false) { hc = true; }
            ai += 1;
        }
        return hc;
    }
    if k == NK_ARRAYLIT {
        var hc = false;
        if (n.flags & NF_FLAG1) != 0 {
            if mc_scan_reg_safety(n.c, false) { hc = true; }
        } else if (n.flags & NF_FLAG0) != 0 {
            if mc_scan_reg_safety(n.a, false) { hc = true; }
            if mc_scan_reg_safety(n.b, false) { hc = true; }
        } else {
            var i: u32 = 0;
            while i < n.b {
                if mc_scan_reg_safety(g_ast_node_ids[(n.a + i) as i64], false) { hc = true; }
                i += 1;
            }
        }
        return hc;
    }
    if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        var hc = mc_scan_reg_safety(sd.spread, true);
        var i: u32 = 0;
        while i < sd.inits_len {
            if mc_scan_reg_safety(g_ast_inits[(sd.inits_off + i) as i64].val, false) { hc = true; }
            i += 1;
        }
        return hc;
    }
    if k == NK_CALL {
        let bi = g_tc_nbi[nid as i64];
        let abase = g_mc_call_args.len;
        bce_call_push_argnodes(nid, g_mc_call_args);
        let acnt = g_mc_call_args.len - abase;
        if bi != B_NONE {
            var ai: i64 = 0;
            while ai < acnt {
                let an = g_mc_call_args[abase + ai];
                let aty = tc_get_node_ty(an);
                let need_addr = if bi == B_PRINT || bi == B_STR || bi == B_COPY { !mc_is_scalar(aty) }
                                else if bi == B_FORMAT { ai == 0 || !mc_is_scalar(aty) }
                                else if bi == B_INDEX_OF { ai == 0 || ai == 1 }
                                else if bi == B_ASSERT || bi == B_PROVE || bi == B_REQUIRE || bi == B_ENSURE || bi == B_EXIT { false }
                                else { ai == 0 };
                let _ = mc_scan_reg_safety(an, need_addr);
                ai += 1;
            }
            g_mc_call_args.pop_n(acnt);
            return true;
        }
        let has_ci = bce_has_cinfo(nid);
        if has_ci {
            let ci = g_tc_calls[g_tc_naux[nid as i64] as i64];
            if ci.fv_body != NO_ID {
                var fi_p: u32 = 0;
                while fi_p < ci.fv_params_len {
                    mc_mark_badreg(g_tc_var_ids[(ci.fv_params_off + fi_p) as i64]);
                    fi_p += 1;
                }
                let cd_fv = g_ast_calls[n.b as i64];
                var ai_fv: u32 = 0;
                while ai_fv < cd_fv.args_len {
                    let _ = mc_scan_reg_safety(g_ast_node_ids[(cd_fv.args_off + ai_fv) as i64], true);
                    ai_fv += 1;
                }
                let _ = mc_scan_reg_safety(ci.fv_body, false);
                g_mc_call_args.pop_n(acnt);
                return true;
            }
        }
        let sp_id = if has_ci && g_tc_calls[g_tc_naux[nid as i64] as i64].spec_id != NO_ID {
            g_tc_calls[g_tc_naux[nid as i64] as i64].spec_id
        } else { g_tc_nsym[nid as i64] };
        var ai: i64 = 0;
        while ai < acnt {
            let an = g_mc_call_args[abase + ai];
            var need_addr = true;
            if sp_id != NO_ID && sp_id < g_tc_specs.len {
                let csp = g_tc_specs[sp_id as i64];
                let csf = g_ast_fns[csp.fn_id as i64];
                if (ai as u32) < csp.argtypes_len {
                    need_addr = !mc_is_reg_scalar(g_tc_type_ids[(csp.argtypes_off + (ai as u32)) as i64]);
                } else if (ai as u32) < csf.params_len {
                    need_addr = !mc_is_reg_scalar(g_ast_params[(csf.params_off + (ai as u32)) as i64].type_id);
                }
            }
            let _ = mc_scan_reg_safety(an, need_addr);
            ai += 1;
        }
        g_mc_call_args.pop_n(acnt);
        return true;
    }
    return false;
}

// Fast check: does `nid` evaluate purely without any function calls or side effects?
recursive fn mc_expr_is_pure_nocall(nid: u32) -> bool {
    if nid == NO_ID || nid >= g_ast_nodes.len { return true; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    if k == NK_INTLIT || k == NK_FLTLIT || k == NK_BOOLLIT || k == NK_NULLLIT || k == NK_IDENT { return true; }
    if k == NK_UNARY || k == NK_ASCAST { return mc_expr_is_pure_nocall(n.a); }
    if k == NK_BINARY {
        if n.op == TK_DIV || n.op == TK_MOD { return false; }
        return mc_expr_is_pure_nocall(n.a) && mc_expr_is_pure_nocall(n.b);
    }
    return false;
}

fn mc_try_const_i64(nid: u32, want_ty: u32) -> bool, i64 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return false, 0; }
    if want_ty != NO_ID && mc_is_flt(want_ty) { return false, 0; }
    let nt = tc_get_node_ty(nid);
    if nt != NO_ID && mc_is_flt(nt) { return false, 0; }
    let n = g_ast_nodes[nid as i64];
    if n.kind == NK_INTLIT {
        return true, g_ast_i64s[n.a as i64];
    }
    if n.kind == NK_BOOLLIT {
        return true, if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 };
    }
    if n.kind == NK_UNARY && n.op == TK_MINUS && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_INTLIT {
        return true, -g_ast_i64s[g_ast_nodes[n.a as i64].a as i64];
    }
    return false, 0;
}

fn mc_try_reg_var(nid: u32, want_ty: u32) -> i32 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    let n = g_ast_nodes[nid as i64];
    if n.kind != NK_IDENT { return -1; }
    if nid < g_tc_nflags.len && (g_tc_nflags[nid as i64] & (TCNF_AUTOREF | TCNF_TOFLOAT)) != 0 { return -1; }
    let vid = g_tc_nsym[nid as i64];
    if vid == NO_ID || vid >= g_mc_var_kind.len || g_mc_var_kind[vid as i64] != 4 { return -1; }
    let vty = g_tc_vars[vid as i64].type_id;
    if want_ty != NO_ID && mc_is_flt(want_ty) != mc_is_flt(vty) { return -1; }
    return g_mc_var_off[vid as i64] as i32;
}

fn mc_pow2_shift(v: i64) -> i32 {
    if v == 1 { return 0; }
    if v == 2 { return 1; }
    if v == 4 { return 2; }
    if v == 8 { return 3; }
    if v == 16 { return 4; }
    if v == 32 { return 5; }
    if v == 64 { return 6; }
    return -1;
}

// Given base pointer in `base_reg` to an array/slice of type `ty`, load (elem_ptr -> x0, len -> x1).
fn mc_load_view_from_addr(base_reg: u32, ty: u32) {
    if g_mc_failed || ty == NO_ID { return; }
    let t = g_ast_types[ty as i64];
    if base_reg != R_X9 { mi_mov(R_X9, base_reg); }
    if t.kind == TY_SLICE {
        mi_ld_mem(R_X0, R_X9, 0, 8, false);
        mi_ld_mem(R_X1, R_X9, 8, 8, true);
        return;
    }
    if t.kind == TY_ARRAY {
        if t.akind == AK_FIXED {
            mi_mov(R_X0, R_X9);
            mi_mov_i64(R_X1, mc_arr_count(ty));
            return;
        }
        if t.akind == AK_LIMITED {
            let len_off = mc_align_up(mc_arr_count(ty) * mc_type_size(t.sub), 8);
            mi_mov(R_X0, R_X9);
            mi_ld_mem(R_X1, R_X9, len_off, 8, true);
            return;
        }
        // AK_GROW / AK_GROWSHRINK / AK_VAR: { ptr, len, cap }
        mi_ld_mem(R_X0, R_X9, 0, 8, false);
        mi_ld_mem(R_X1, R_X9, 8, 8, true);
        return;
    }
}

// Emit defers from top of g_mc_defers down to `target_base` (LIFO).
recursive fn mc_emit_defers_down_to(target_base: i64, is_err_exit: bool = false) {
    var i = g_mc_defers.len - 1;
    while i >= target_base {
        let is_err = i < g_mc_defer_is_err.len && g_mc_defer_is_err[i] != 0;
        if !is_err || is_err_exit {
            mc_lower_stmt(g_mc_defers[i]);
        }
        i -= 1;
    }
}

// ---- Core Recursive Lowering: Address, Scalar, Aggregate, Statement --------

// Compute address of lvalue `nid` into X0. Returns the pointee TypeId (dereferencing TY_REF if `auto_deref`).
recursive fn mc_eval_addr(nid: u32, auto_deref: bool) -> u32 {
    if g_mc_failed { return NO_ID; }
    if nid == NO_ID || nid >= g_ast_nodes.len {
        mc_fail(-1, 0, "internal: missing AST node in native address evaluation");
        return NO_ID;
    }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    var ty = tc_get_node_ty(nid);

    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        let vty = g_tc_vars[vid as i64].type_id;
        mc_emit_var_addr(R_X0, vid);
        if auto_deref && vty != NO_ID && g_ast_types[vty as i64].kind == TY_REF {
            mi_ld_mem(R_X0, R_X0, 0, 8, false);
            return g_ast_types[vty as i64].sub;
        }
        return vty;
    }
    if k == NK_DOT {
        let base_ty = mc_eval_addr(n.a, true);
        if g_mc_failed { return NO_ID; }
        let fi = g_tc_naux[nid as i64] as i32;
        let foff, fty = mc_field_offset(base_ty, fi);
        if foff != 0 { mi_add_off(R_X0, R_X0, foff); }
        if auto_deref && fty != NO_ID && g_ast_types[fty as i64].kind == TY_REF {
            mi_ld_mem(R_X0, R_X0, 0, 8, false);
            return g_ast_types[fty as i64].sub;
        }
        return fty;
    }
    if k == NK_INDEX {
        // Evaluate container address, extract (ptr, len), evaluate index, bounds-check (if not BCE-elided), compute ptr + idx * elem_sz
        let base_ty = mc_eval_addr(n.a, true);
        if g_mc_failed { return NO_ID; }
        let elem_ty = g_ast_types[base_ty as i64].sub;
        let esz = mc_type_size(elem_ty);
        let nobc = nid < g_bce_nobc.len && g_bce_nobc[nid as i64] != 0;
        let idx_ty = tc_get_node_ty(n.b);
        let ireg = mc_try_reg_var(n.b, idx_ty);
        let ic_ok, ic_val = mc_try_const_i64(n.b, idx_ty);
        mc_load_view_from_addr(R_X0, base_ty);
        // Fast register-resident index path: keep ptr in X9, len in X10 with ZERO stack spills!
        if ireg >= 0 || ic_ok {
            mi_mov(R_X9, R_X0);
            if !nobc { mi_mov(R_X10, R_X1); }
            var idx_r: u32 = R_X0;
            if ireg >= 0 {
                idx_r = ireg as u32;
            } else {
                mi_mov_i64(R_X0, ic_val);
            }
            if !nobc {
                let ok_lbl = mi_new_label();
                mi_cmp_reg(idx_r, R_X10);
                mi_bcond_lbl(CC_LO, ok_lbl);
                mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                mi_mov_i64(R_X1, 19);
                mi_bl_lbl(g_mc_rt_abort);
                mi_bind_label(ok_lbl);
            }
            let sh = mc_pow2_shift(esz);
            if ic_ok && ic_val >= 0 {
                mi_add_off(R_X0, R_X9, ic_val * esz);
            } else if sh >= 0 {
                mi_add_reg_lsl(R_X0, R_X9, idx_r, sh as u32);
            } else {
                mi_mov_i64(R_X2, esz);
                mi_madd(R_X0, idx_r, R_X2, R_X9);
            }
            if auto_deref && elem_ty != NO_ID && g_ast_types[elem_ty as i64].kind == TY_REF {
                mi_ld_mem(R_X0, R_X0, 0, 8, false);
                return g_ast_types[elem_ty as i64].sub;
            }
            return elem_ty;
        }
        let p_slot = mc_alloc_slot(8, 8);
        let l_slot = if !nobc { mc_alloc_slot(8, 8) } else { 0 };
        mi_st_mem(R_X0, R_X29, p_slot, 8);
        if !nobc { mi_st_mem(R_X1, R_X29, l_slot, 8); }

        mc_eval_scalar(n.b, idx_ty);
        if !nobc {
            // Bounds check: (u64)idx >= (u64)len -> abort
            mi_ld_mem(R_X1, R_X29, l_slot, 8, true);
            let ok_lbl = mi_new_label();
            mi_cmp_reg(R_X0, R_X1);
            mi_bcond_lbl(CC_LO, ok_lbl);
            mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
            mi_mov_i64(R_X1, 19);
            mi_bl_lbl(g_mc_rt_abort);
            mi_bind_label(ok_lbl);
        }

        mi_ld_mem(R_X1, R_X29, p_slot, 8, false);
        let sh = mc_pow2_shift(esz);
        if sh >= 0 {
            mi_add_reg_lsl(R_X0, R_X1, R_X0, sh as u32);
        } else {
            mi_mov_i64(R_X2, esz);
            mi_madd(R_X0, R_X0, R_X2, R_X1);
        }
        if auto_deref && elem_ty != NO_ID && g_ast_types[elem_ty as i64].kind == TY_REF {
            mi_ld_mem(R_X0, R_X0, 0, 8, false);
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
    mc_eval_into(nid, ty, slot);
    mi_add_off(R_X0, R_X29, slot);
    if auto_deref && ty != NO_ID && g_ast_types[ty as i64].kind == TY_REF {
        mi_ld_mem(R_X0, R_X0, 0, 8, false);
        return g_ast_types[ty as i64].sub;
    }
    ty
}

// Helper: evaluate scalar expression `nid` directly into register `dst_reg` (R_X0..R_X28).
recursive fn mc_eval_scalar_to(nid: u32, want_ty: u32, dst_reg: u32) {
    if g_mc_failed { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let nt = tc_get_node_ty(nid);
    let et = if want_ty != NO_ID && !mc_is_void(want_ty) { want_ty } else { nt };

    // Fast path for direct register-allocated local/param
    let rvar = mc_try_reg_var(nid, et);
    if rvar >= 0 {
        if (rvar as u32) != dst_reg { mi_mov(dst_reg, rvar as u32); }
        return;
    }
    // Fast path for integer/bool literal
    if k == NK_INTLIT && !(et != NO_ID && g_ast_types[et as i64].kind == TY_FLT) {
        mi_mov_i64(dst_reg, g_ast_i64s[n.a as i64]);
        return;
    }
    if k == NK_BOOLLIT {
        mi_mov_i64(dst_reg, if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 });
        return;
    }
    if k == NK_NULLLIT {
        mi_mov_zero(dst_reg);
        return;
    }
    // Direct-destination fast path for pure integer unary/binary ops (eliminates redundant MOV dst, R_X0!)
    if k == NK_UNARY && !mc_is_flt(et) && (n.op == TK_MINUS || n.op == TK_BITNOT) {
        let ar = mc_try_reg_var(n.a, et);
        if ar >= 0 {
            if n.op == TK_MINUS { mi_neg(dst_reg, ar as u32); }
            else { mi_mvn(dst_reg, ar as u32); }
            if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                mc_narrow_int(dst_reg, g_ast_types[et as i64].storage);
            }
            return;
        }
    }
    if k == NK_BINARY && !mc_is_flt(et) &&
       (n.op == TK_PLUS || n.op == TK_MINUS || n.op == TK_MUL || n.op == TK_BITAND ||
        n.op == TK_BITOR || n.op == TK_XOR || n.op == TK_SHL || n.op == TK_SHR) {
           let op = n.op;
           let is_signed = et != NO_ID && g_ast_types[et as i64].kind == TY_INT &&
                           mc_int_signed(g_ast_types[et as i64].storage);
           let lreg = mc_try_reg_var(n.a, et);
           let rhs_want = if op == TK_SHL || op == TK_SHR { tc_get_node_ty(n.b) } else { et };
           let rreg = mc_try_reg_var(n.b, rhs_want);
           let rc_ok, rc_val = mc_try_const_i64(n.b, rhs_want);
           if lreg >= 0 && rc_ok {
               let la = lreg as u32;
               let imm_lim: i64 = if mi_is_x64() { 2147483647 } else { 4095 };
               var ok_d = false;
               if op == TK_PLUS && rc_val >= -imm_lim && rc_val <= imm_lim {
                   if rc_val >= 0 { mi_add_imm(dst_reg, la, rc_val); } else { mi_sub_imm(dst_reg, la, -rc_val); }
                   ok_d = true;
               } else if op == TK_MINUS && rc_val >= -imm_lim && rc_val <= imm_lim {
                   if rc_val >= 0 { mi_sub_imm(dst_reg, la, rc_val); } else { mi_add_imm(dst_reg, la, -rc_val); }
                   ok_d = true;
               } else if mi_is_x64() && op == TK_BITAND && rc_val >= -2147483648 && rc_val <= 2147483647 {
                   mi_and_imm(dst_reg, la, rc_val); ok_d = true;
               } else if mi_is_x64() && op == TK_BITOR && rc_val >= -2147483648 && rc_val <= 2147483647 {
                   mi_or_imm(dst_reg, la, rc_val); ok_d = true;
               } else if mi_is_x64() && op == TK_XOR && rc_val >= -2147483648 && rc_val <= 2147483647 {
                   mi_xor_imm(dst_reg, la, rc_val); ok_d = true;
               } else if op == TK_MUL {
                   let psh = mc_pow2_shift(rc_val);
                   if psh >= 0 { mi_lsl_imm(dst_reg, la, psh as u32); ok_d = true; }
                   else if rc_val == 3 { mi_add_reg_lsl(dst_reg, la, la, 1); ok_d = true; }
                   else if rc_val == 5 { mi_add_reg_lsl(dst_reg, la, la, 2); ok_d = true; }
                   else if rc_val == 9 { mi_add_reg_lsl(dst_reg, la, la, 3); ok_d = true; }
               } else if op == TK_SHL {
                   let sh = ((rc_val as u64) & ((1 << mc_int_shift_mask_bits(et)) - 1)) as u32;
                   mi_lsl_imm(dst_reg, la, sh); ok_d = true;
               } else if op == TK_SHR {
                   let sh = ((rc_val as u64) & ((1 << mc_int_shift_mask_bits(et)) - 1)) as u32;
                   if is_signed { mi_asr_imm(dst_reg, la, sh); } else { mi_lsr_imm(dst_reg, la, sh); }
                   ok_d = true;
               }
               if ok_d {
                   if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                       mc_narrow_int(dst_reg, g_ast_types[et as i64].storage);
                   }
                   return;
               }
           } else if lreg >= 0 && rreg >= 0 && op != TK_SHL && op != TK_SHR {
               let la = lreg as u32;
               let rb = rreg as u32;
               if op == TK_PLUS { mi_add_reg(dst_reg, la, rb); }
               else if op == TK_MINUS { mi_sub_reg(dst_reg, la, rb); }
               else if op == TK_MUL { mi_mul(dst_reg, la, rb); }
               else if op == TK_BITAND { mi_and_reg(dst_reg, la, rb); }
               else if op == TK_BITOR { mi_orr_reg(dst_reg, la, rb); }
               else if op == TK_XOR { mi_eor_reg(dst_reg, la, rb); }
               if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                   mc_narrow_int(dst_reg, g_ast_types[et as i64].storage);
               }
               return;
           }
       }
    mc_eval_scalar(nid, want_ty);
    if dst_reg != R_X0 { mi_mov(dst_reg, R_X0); }
}

// Helper: evaluate scalar expression `nid` into X0 (raw 64-bit value or IEEE-754 float bits).
fn mc_is_fieldless_enum(tid: u32) -> bool {
    if tid == NO_ID || tid >= g_ast_types.len || g_ast_types[tid as i64].kind != TY_ENUM { return false; }
    let ei = mc_find_einst(tid);
    if ei == NO_ID { return false; }
    let ein = g_tc_einsts[ei as i64];
    var vi: u32 = 0;
    while vi < ein.vft_len {
        if g_tc_vruns[(ein.vft_off + vi) as i64].fields_len > 0 { return false; }
        vi += 1;
    }
    return true;
}

recursive fn mc_emit_val_eq_at(sa: i64, sb: i64, base_off: i64, tid: u32,
                               ne_lbl: u32, fileidx: i32, line: u32) {
    if tid == NO_ID || tid >= g_ast_types.len {
        mc_fail(fileidx, line, "unresolved type in equality");
        return;
    }
    let k = g_ast_types[tid as i64].kind;
    if k == TY_INT || k == TY_BOOL || k == TY_REF {
        mi_ld_mem(R_X9, R_X29, sa, 8, false);
        mc_load_scalar_at(R_X0, R_X9, base_off, tid);
        mi_ld_mem(R_X9, R_X29, sb, 8, false);
        mc_load_scalar_at(R_X1, R_X9, base_off, tid);
        mi_cmp_reg(R_X0, R_X1);
        mi_bcond_lbl(CC_NE, ne_lbl);
        return;
    }
    if k == TY_FLT {
        mi_ld_mem(R_X9, R_X29, sa, 8, false);
        mc_load_scalar_at(R_X0, R_X9, base_off, tid);
        mi_ld_mem(R_X9, R_X29, sb, 8, false);
        mc_load_scalar_at(R_X1, R_X9, base_off, tid);
        mi_flt_cmp_set(TK_EQ, mc_is_f32(tid), R_X0, R_X0, R_X1);
        mi_cbz_lbl(R_X0, ne_lbl);
        return;
    }
    if k == TY_ENUM {
        mi_ld_mem(R_X9, R_X29, sa, 8, false);
        mi_ld_mem(R_X0, R_X9, base_off, 4, false);
        mi_ld_mem(R_X9, R_X29, sb, 8, false);
        mi_ld_mem(R_X1, R_X9, base_off, 4, false);
        mi_cmp_reg(R_X0, R_X1);
        mi_bcond_lbl(CC_NE, ne_lbl);
        if mc_is_fieldless_enum(tid) { return; }
        let ei = mc_find_einst(tid);
        if ei == NO_ID {
            mc_fail(fileidx, line, "unresolved enum type in equality");
            return;
        }
        let ein = g_tc_einsts[ei as i64];
        let s_tag = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, s_tag, 8);
        let eq_done = mi_new_label();
        var vi: u32 = 0;
        while vi < ein.vft_len {
            let run = g_tc_vruns[(ein.vft_off + vi) as i64];
            if run.fields_len > 0 {
                let next_v = mi_new_label();
                mi_ld_mem(R_X0, R_X29, s_tag, 8, false);
                mi_mov_i64(R_X1, vi);
                mi_cmp_reg(R_X0, R_X1);
                mi_bcond_lbl(CC_NE, next_v);
                var foff: i64 = 8;
                var fi:   u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID {
                        let fa = mc_type_align(ft);
                        foff = mc_align_up(foff, fa);
                        mc_emit_val_eq_at(sa, sb, base_off + foff, ft, ne_lbl, fileidx, line);
                        if g_mc_failed { return; }
                        foff += mc_type_size(ft);
                    }
                    fi += 1;
                }
                mi_b_lbl(eq_done);
                mi_bind_label(next_v);
            }
            vi += 1;
        }
        mi_bind_label(eq_done);
        return;
    }
    if k == TY_STRUCT {
        let si = mc_find_sinst(tid);
        if si == NO_ID {
            mc_fail(fileidx, line, "unresolved struct type in equality");
            return;
        }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var fi: u32 = 0;
        while fi < st.fields_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                let foff_rel, ft = mc_field_offset(tid, fi as i32);
                mc_emit_val_eq_at(sa, sb, base_off + foff_rel, ft, ne_lbl, fileidx, line);
                if g_mc_failed { return; }
            }
            fi += 1;
        }
        return;
    }
    if k == TY_SLICE || k == TY_ARRAY {
        let esub = g_ast_types[tid as i64].sub;
        let esubk = if esub != NO_ID { g_ast_types[esub as i64].kind } else { 0 };
        let byte_ok = esub != NO_ID && (esubk == TY_INT || esubk == TY_BOOL || esubk == TY_REF ||
                                        (esubk == TY_ENUM && mc_is_fieldless_enum(esub)));
        mi_ld_mem(R_X9, R_X29, sa, 8, false);
        if base_off != 0 { mi_add_off(R_X9, R_X9, base_off); }
        mc_load_view_from_addr(R_X9, tid);
        let p1 = mc_alloc_slot(8, 8);
        let n1 = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, p1, 8);
        mi_st_mem(R_X1, R_X29, n1, 8);
        mi_ld_mem(R_X9, R_X29, sb, 8, false);
        if base_off != 0 { mi_add_off(R_X9, R_X9, base_off); }
        mc_load_view_from_addr(R_X9, tid);
        if byte_ok {
            mi_mov(R_X2, R_X0);
            mi_mov(R_X3, R_X1);
            mi_ld_mem(R_X0, R_X29, p1, 8, false);
            mi_ld_mem(R_X1, R_X29, n1, 8, true);
            mi_mov_i64(R_X4, mc_type_size(esub));
            mi_bl_lbl(g_mc_rt_slice_eq);
            mi_cbz_lbl(R_X0, ne_lbl);
            return;
        }
        let p2 = mc_alloc_slot(8, 8);
        let idx_s = mc_alloc_slot(8, 8);
        let ea_s = mc_alloc_slot(8, 8);
        let eb_s = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, p2, 8);
        mi_ld_mem(R_X0, R_X29, n1, 8, true);
        mi_cmp_reg(R_X0, R_X1);
        mi_bcond_lbl(CC_NE, ne_lbl);
        mi_st_mem(R_XZR, R_X29, idx_s, 8);
        let esz = mc_type_size(esub);
        let lp_lbl = mi_new_label();
        let dn_lbl = mi_new_label();
        mi_bind_label(lp_lbl);
        mi_ld_mem(R_X2, R_X29, idx_s, 8, true);
        mi_ld_mem(R_X3, R_X29, n1, 8, true);
        mi_cmp_reg(R_X2, R_X3);
        mi_bcond_lbl(CC_GE, dn_lbl);
        mi_mov_i64(R_X4, esz);
        mi_mul(R_X4, R_X2, R_X4);
        mi_ld_mem(R_X9, R_X29, p1, 8, false);
        mi_add_reg(R_X9, R_X9, R_X4);
        mi_st_mem(R_X9, R_X29, ea_s, 8);
        mi_ld_mem(R_X9, R_X29, p2, 8, false);
        mi_add_reg(R_X9, R_X9, R_X4);
        mi_st_mem(R_X9, R_X29, eb_s, 8);
        mc_emit_val_eq_at(ea_s, eb_s, 0, esub, ne_lbl, fileidx, line);
        if g_mc_failed { return; }
        mi_ld_mem(R_X2, R_X29, idx_s, 8, true);
        mi_add_imm(R_X2, R_X2, 1);
        mi_st_mem(R_X2, R_X29, idx_s, 8);
        mi_b_lbl(lp_lbl);
        mi_bind_label(dn_lbl);
        return;
    }
    mc_fail(fileidx, line, "composite value equality not yet implemented in native backend");
}

recursive fn mc_eval_scalar(nid: u32, want_ty: u32) {
    if g_mc_failed { return; }
    // Never leak tail-call position into compound sub-expressions (e.g. `fib(n-1) + fib(n-2)`).
    let saved_tail = g_mc_in_tail_pos;
    g_mc_in_tail_pos = false;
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
        mi_mov_i64(R_X0, g_ast_i64s[n.a as i64]);
        if et != NO_ID && g_ast_types[et as i64].kind == TY_FLT {
            mi_int_to_flt(R_X0, true, mc_is_f32(et));
        }
        return;
    }
    if k == NK_FLTLIT {
        let v = g_ast_f64s[n.a as i64];
        if mc_is_f32(et) {
            mi_mov_u64(R_X0, mc_f32_bits(v as f32));
        } else {
            mi_mov_u64(R_X0, mc_f64_bits(v));
        }
        return;
    }
    if k == NK_BOOLLIT {
        mi_mov_i64(R_X0, if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 });
        return;
    }
    if k == NK_NULLLIT {
        mi_mov_i64(R_X0, 0);
        return;
    }
    if k == NK_IDENT {
        let vid = g_tc_nsym[nid as i64];
        let vty = g_tc_vars[vid as i64].type_id;
        if vid < g_mc_var_kind.len && g_mc_var_kind[vid as i64] == 4 {
            mi_mov(R_X0, g_mc_var_off[vid as i64] as u32);
        } else {
            mc_emit_var_addr(R_X0, vid);
            let want_ref = et != NO_ID && g_ast_types[et as i64].kind == TY_REF;
            if vty != NO_ID && g_ast_types[vty as i64].kind == TY_REF {
                mi_ld_mem(R_X0, R_X0, 0, 8, false);
                if !want_ref {
                    mc_load_scalar_at(R_X0, R_X0, 0, g_ast_types[vty as i64].sub);
                }
            } else {
                mc_load_scalar_at(R_X0, R_X0, 0, vty);
            }
        }
        if (g_tc_nflags[nid as i64] & TCNF_TOFLOAT) != 0 && mc_is_flt(et) {
            let signed = vty != NO_ID && g_ast_types[vty as i64].kind == TY_INT && mc_int_signed(g_ast_types[vty as i64].storage);
            mi_int_to_flt(R_X0, signed, mc_is_f32(et));
        }
        return;
    }
    if k == NK_DOT {
        // Optional-chaining member access: `opt?.field` / `opt?.len` / `opt?.cap` -> T&? (0 if null)
        if (n.flags & NF_FLAG0) != 0 {
            let opt_ty = tc_get_node_ty(n.a);
            mc_eval_scalar(n.a, opt_ty);
            let done_l = mi_new_label();
            mi_cbz_lbl(R_X0, done_l);
            let base_ty = if opt_ty != NO_ID && g_ast_types[opt_ty as i64].kind == TY_REF {
                g_ast_types[opt_ty as i64].sub
            } else { opt_ty };
            let mem = g_tc_nbi[nid as i64];
            if mem == B_LEN || mem == B_CAP {
                if mem == B_CAP && base_ty != NO_ID && g_ast_types[base_ty as i64].kind == TY_ARRAY {
                    if mc_is_growable(base_ty) { mi_ld_mem(R_X0, R_X0, 16, 8, true); }
                    else { mi_mov_i64(R_X0, mc_arr_count(base_ty)); }
                } else {
                    mc_load_view_from_addr(R_X0, base_ty);
                    mi_mov(R_X0, R_X1);
                }
                let tslot = mc_alloc_slot(8, 8);
                mi_st_mem(R_X0, R_X29, tslot, 8);
                mi_add_off(R_X0, R_X29, tslot);
            } else {
                let fi = g_tc_naux[nid as i64] as i32;
                let foff, fty = mc_field_offset(base_ty, fi);
                if foff != 0 { mi_add_off(R_X0, R_X0, foff); }
                if fty != NO_ID && g_ast_types[fty as i64].kind == TY_REF {
                    mi_ld_mem(R_X0, R_X0, 0, 8, false);
                } else if (g_tc_nflags[nid as i64] & TCNF_OPTCHAIN_TEMP) != 0 && fty != NO_ID {
                    let tslot = mc_alloc_slot(mc_type_size(fty), mc_type_align(fty));
                    if mc_is_scalar(fty) {
                        mc_load_scalar_at(R_X1, R_X0, 0, fty);
                        mc_store_scalar_at(R_X1, R_X29, tslot, fty);
                    } else {
                        mi_mov(R_X1, R_X0);
                        mi_add_off(R_X0, R_X29, tslot);
                        mc_emit_memcpy(R_X0, R_X1, mc_type_size(fty));
                    }
                    mi_add_off(R_X0, R_X29, tslot);
                }
            }
            mi_bind_label(done_l);
            return;
        }
        let mem = g_tc_nbi[nid as i64];
        if mem == B_LEN || mem == B_CAP {
            let base_ty = mc_eval_addr(n.a, true);
            if mem == B_CAP && g_ast_types[base_ty as i64].kind == TY_ARRAY {
                if mc_is_growable(base_ty) {
                    mi_ld_mem(R_X0, R_X0, 16, 8, true);
                } else {
                    mi_mov_i64(R_X0, mc_arr_count(base_ty));
                }
                return;
            }
            mc_load_view_from_addr(R_X0, base_ty);
            mi_mov(R_X0, R_X1);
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
                mi_flt_neg(R_X0, mc_is_f32(et));
            } else {
                mi_neg(R_X0, R_X0);
                if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                    mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
                }
            }
        } else if n.op == TK_NOT {
            mi_cmp_imm(R_X0, 0);
            mi_cset(R_X0, CC_EQ);
        } else if n.op == TK_BITNOT {
            mi_mvn(R_X0, R_X0);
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
            let done_lbl = mi_new_label();
            mc_eval_scalar(n.a, g_tc_prim_bool);
            mi_cmp_imm(R_X0, 0);
            mi_cset(R_X0, CC_NE);
            if op == TK_ANDAND { mi_cbz_lbl(R_X0, done_lbl); }
            else { mi_cbnz_lbl(R_X0, done_lbl); }
            mc_eval_scalar(n.b, g_tc_prim_bool);
            mi_cmp_imm(R_X0, 0);
            mi_cset(R_X0, CC_NE);
            mi_bind_label(done_lbl);
            return;
        }
        // Reference identity comparison (.== / .!=)
        if op == TK_DOTEQ || op == TK_DOTNEQ {
            if g_ast_nodes[n.a as i64].kind == NK_NULLLIT { mi_mov_zero(R_X0); }
            else { let _ = mc_eval_addr(n.a, true); }
            let sa = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, sa, 8);
            if g_ast_nodes[n.b as i64].kind == NK_NULLLIT { mi_mov_zero(R_X0); }
            else { let _ = mc_eval_addr(n.b, true); }
            mi_ld_mem(R_X1, R_X29, sa, 8, false);
            mi_cmp_reg(R_X1, R_X0);
            mi_cset(R_X0, if op == TK_DOTEQ { CC_EQ } else { CC_NE });
            return;
        }

        // Optional coalesce ??
        if op == TK_QQUESTION {
            let done_lbl = mi_new_label();
            let lt = tc_get_node_ty(n.a);
            mc_eval_scalar(n.a, lt);
            let coal_deref = (g_tc_nflags[nid as i64] & TCNF_COALESCE_DEREF) != 0;
            let null_lbl = mi_new_label();
            mi_cbz_lbl(R_X0, null_lbl);
            if coal_deref && lt != NO_ID && g_ast_types[lt as i64].kind == TY_REF {
                mc_load_scalar_at(R_X0, R_X0, 0, g_ast_types[lt as i64].sub);
            }
            mi_b_lbl(done_lbl);
            mi_bind_label(null_lbl);
            mc_eval_scalar(n.b, et);
            mi_bind_label(done_lbl);
            return;
        }

        let lt_raw = tc_get_node_ty(n.a);
        let rt_raw = tc_get_node_ty(n.b);
        let lt = if lt_raw != NO_ID && g_ast_types[lt_raw as i64].kind == TY_REF &&
                    (g_ast_nodes[n.b as i64].kind != NK_NULLLIT && g_ast_nodes[n.a as i64].kind != NK_NULLLIT) {
            g_ast_types[lt_raw as i64].sub
        } else { lt_raw };

        // Struct & enum (both fieldless and payload) structural equality (== / !=)
        if (op == TK_EQ || op == TK_NEQ) && lt != NO_ID &&
           (g_ast_types[lt as i64].kind == TY_STRUCT || g_ast_types[lt as i64].kind == TY_ENUM) {
            let _ = mc_eval_addr(n.a, true);
            let sa = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, sa, 8);
            let _ = mc_eval_addr(n.b, true);
            let sb = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, sb, 8);
            let ne_lbl = mi_new_label();
            let done_lbl = mi_new_label();
            mc_emit_val_eq_at(sa, sb, 0, lt, ne_lbl, n.fileidx, n.line);
            if g_mc_failed { return; }
            mi_mov_i64(R_X0, if op == TK_EQ { 1 } else { 0 });
            mi_b_lbl(done_lbl);
            mi_bind_label(ne_lbl);
            mi_mov_i64(R_X0, if op == TK_EQ { 0 } else { 1 });
            mi_bind_label(done_lbl);
            return;
        }

        // Slice / array equality (primitives, floats, structs, payload enums, and nested slices)
        if (op == TK_EQ || op == TK_NEQ) && lt != NO_ID &&
           (g_ast_types[lt as i64].kind == TY_SLICE || g_ast_types[lt as i64].kind == TY_ARRAY) {
            let sub_ty = g_ast_types[lt as i64].sub;
            let sub_k = if sub_ty != NO_ID { g_ast_types[sub_ty as i64].kind } else { 0 };
            let is_byte_ok = sub_ty != NO_ID && (sub_k == TY_INT || sub_k == TY_BOOL || sub_k == TY_REF ||
                                                 (sub_k == TY_ENUM && mc_is_fieldless_enum(sub_ty)));
            let lty = mc_eval_addr(n.a, true);
            mc_load_view_from_addr(R_X0, lty);
            let s_p1 = mc_alloc_slot(8, 8);
            let s_n1 = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, s_p1, 8);
            mi_st_mem(R_X1, R_X29, s_n1, 8);
            let rty = mc_eval_addr(n.b, true);
            mc_load_view_from_addr(R_X0, rty);
            if !is_byte_ok {
                let s_p2 = mc_alloc_slot(8, 8);
                let s_idx = mc_alloc_slot(8, 8);
                let s_ea = mc_alloc_slot(8, 8);
                let s_eb = mc_alloc_slot(8, 8);
                mi_st_mem(R_X0, R_X29, s_p2, 8);
                let f_no = mi_new_label();
                let f_yes = mi_new_label();
                let f_loop = mi_new_label();
                let f_done = mi_new_label();
                mi_ld_mem(R_X0, R_X29, s_n1, 8, true);
                mi_cmp_reg(R_X0, R_X1);
                mi_bcond_lbl(CC_NE, f_no);
                mi_st_mem(R_XZR, R_X29, s_idx, 8);
                let esz = mc_type_size(sub_ty);
                mi_bind_label(f_loop);
                mi_ld_mem(R_X2, R_X29, s_idx, 8, true);
                mi_ld_mem(R_X3, R_X29, s_n1, 8, true);
                mi_cmp_reg(R_X2, R_X3);
                mi_bcond_lbl(CC_GE, f_yes);
                mi_mov_i64(R_X4, esz);
                mi_mul(R_X4, R_X2, R_X4);
                mi_ld_mem(R_X9, R_X29, s_p1, 8, false);
                mi_add_reg(R_X9, R_X9, R_X4);
                mi_st_mem(R_X9, R_X29, s_ea, 8);
                mi_ld_mem(R_X9, R_X29, s_p2, 8, false);
                mi_add_reg(R_X9, R_X9, R_X4);
                mi_st_mem(R_X9, R_X29, s_eb, 8);
                mc_emit_val_eq_at(s_ea, s_eb, 0, sub_ty, f_no, n.fileidx, n.line);
                if g_mc_failed { return; }
                mi_ld_mem(R_X2, R_X29, s_idx, 8, true);
                mi_add_imm(R_X2, R_X2, 1);
                mi_st_mem(R_X2, R_X29, s_idx, 8);
                mi_b_lbl(f_loop);
                mi_bind_label(f_yes);
                mi_mov_i64(R_X0, 1);
                mi_b_lbl(f_done);
                mi_bind_label(f_no);
                mi_mov_zero(R_X0);
                mi_bind_label(f_done);
            } else {
                mi_mov(R_X2, R_X0);
                mi_mov(R_X3, R_X1);
                mi_ld_mem(R_X0, R_X29, s_p1, 8, false);
                mi_ld_mem(R_X1, R_X29, s_n1, 8, true);
                mi_mov_i64(R_X4, mc_type_size(g_ast_types[lty as i64].sub));
                mi_bl_lbl(g_mc_rt_slice_eq);
            }
            if op == TK_NEQ {
                mi_cmp_imm(R_X0, 0);
                mi_cset(R_X0, CC_EQ);
            }
            return;
        }

        // Standard scalar binary op: zero-spill immediate / register / callee-saved temp paths!
        let op_ty = if op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ {
            if lt != NO_ID && !mc_is_void(lt) { lt } else { rt_raw }
        } else { et };
        let is_flt = mc_is_flt(op_ty);
        let is_signed = !is_flt && op_ty != NO_ID && g_ast_types[op_ty as i64].kind == TY_INT &&
                        mc_int_signed(g_ast_types[op_ty as i64].storage);
        let lreg = mc_try_reg_var(n.a, op_ty);
        let rhs_want = if op == TK_SHL || op == TK_SHR { rt_raw } else { op_ty };
        let rreg = mc_try_reg_var(n.b, rhs_want);
        let rc_ok, rc_val = mc_try_const_i64(n.b, rhs_want);

        // Fast path 1: integer immediate RHS (no spill, no rhs load!)
        if !is_flt && rc_ok {
            var la: u32 = R_X0;
            if lreg >= 0 {
                la = lreg as u32;
            } else {
                mc_eval_scalar(n.a, op_ty);
            }
            var handled = false;
            let imm_lim: i64 = if mi_is_x64() { 2147483647 } else { 4095 };
            if op == TK_PLUS && rc_val >= -imm_lim && rc_val <= imm_lim {
                if rc_val >= 0 { mi_add_imm(R_X0, la, rc_val); }
                else { mi_sub_imm(R_X0, la, -rc_val); }
                handled = true;
            } else if op == TK_MINUS && rc_val >= -imm_lim && rc_val <= imm_lim {
                if rc_val >= 0 { mi_sub_imm(R_X0, la, rc_val); }
                else { mi_add_imm(R_X0, la, -rc_val); }
                handled = true;
            } else if mi_is_x64() && op == TK_BITAND && rc_val >= -2147483648 && rc_val <= 2147483647 {
                mi_and_imm(R_X0, la, rc_val);
                handled = true;
            } else if mi_is_x64() && op == TK_BITOR && rc_val >= -2147483648 && rc_val <= 2147483647 {
                mi_or_imm(R_X0, la, rc_val);
                handled = true;
            } else if mi_is_x64() && op == TK_XOR && rc_val >= -2147483648 && rc_val <= 2147483647 {
                mi_xor_imm(R_X0, la, rc_val);
                handled = true;
            } else if op == TK_MUL {
                let psh = mc_pow2_shift(rc_val);
                if psh >= 0 {
                    mi_lsl_imm(R_X0, la, psh as u32);
                    handled = true;
                } else if rc_val == 3 {
                    mi_add_reg_lsl(R_X0, la, la, 1);
                    handled = true;
                } else if rc_val == 5 {
                    mi_add_reg_lsl(R_X0, la, la, 2);
                    handled = true;
                } else if rc_val == 9 {
                    mi_add_reg_lsl(R_X0, la, la, 3);
                    handled = true;
                }
            } else if op == TK_SHL {
                let sh = ((rc_val as u64) & ((1 << mc_int_shift_mask_bits(op_ty)) - 1)) as u32;
                mi_lsl_imm(R_X0, la, sh);
                handled = true;
            } else if op == TK_SHR {
                let sh = ((rc_val as u64) & ((1 << mc_int_shift_mask_bits(op_ty)) - 1)) as u32;
                if is_signed { mi_asr_imm(R_X0, la, sh); }
                else { mi_lsr_imm(R_X0, la, sh); }
                handled = true;
            } else if op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ {
                mi_cmp_imm(la, rc_val);
                if op == TK_EQ { mi_cset(R_X0, CC_EQ); }
                else if op == TK_NEQ { mi_cset(R_X0, CC_NE); }
                else if op == TK_LT { mi_cset(R_X0, if is_signed { CC_LT } else { CC_LO }); }
                else if op == TK_LTEQ { mi_cset(R_X0, if is_signed { CC_LE } else { CC_LS }); }
                else if op == TK_GT { mi_cset(R_X0, if is_signed { CC_GT } else { CC_HI }); }
                else if op == TK_GTEQ { mi_cset(R_X0, if is_signed { CC_GE } else { CC_HS }); }
                return;
            }
            if handled {
                if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                    mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
                }
                return;
            }
            if la != R_X0 { mi_mov(R_X0, la); }
            mi_mov_i64(R_X1, rc_val);
        } else if rreg >= 0 {
            // Fast path 2: register-resident RHS (zero spill!)
            var la: u32 = R_X0;
            if lreg >= 0 { la = lreg as u32; } else { mc_eval_scalar(n.a, op_ty); }
            let rb = rreg as u32;
            if !is_flt && op != TK_DIV && op != TK_MOD {
                if op == TK_PLUS { mi_add_reg(R_X0, la, rb); }
                else if op == TK_MINUS { mi_sub_reg(R_X0, la, rb); }
                else if op == TK_MUL { mi_mul(R_X0, la, rb); }
                else if op == TK_BITAND { mi_and_reg(R_X0, la, rb); }
                else if op == TK_BITOR { mi_orr_reg(R_X0, la, rb); }
                else if op == TK_XOR { mi_eor_reg(R_X0, la, rb); }
                else if op == TK_SHL || op == TK_SHR { mc_emit_var_shift(op, is_signed, op_ty, R_X0, la, rb); }
                else {
                    mi_cmp_reg(la, rb);
                    if op == TK_EQ { mi_cset(R_X0, CC_EQ); }
                    else if op == TK_NEQ { mi_cset(R_X0, CC_NE); }
                    else if op == TK_LT { mi_cset(R_X0, if is_signed { CC_LT } else { CC_LO }); }
                    else if op == TK_LTEQ { mi_cset(R_X0, if is_signed { CC_LE } else { CC_LS }); }
                    else if op == TK_GT { mi_cset(R_X0, if is_signed { CC_GT } else { CC_HI }); }
                    else if op == TK_GTEQ { mi_cset(R_X0, if is_signed { CC_GE } else { CC_HS }); }
                    return;
                }
                if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                    mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
                }
                return;
            }
            if la != R_X0 { mi_mov(R_X0, la); }
            mi_mov(R_X1, rb);
        } else if lreg >= 0 && mc_expr_is_pure_nocall(n.b) {
            // Fast path 3: register-resident LHS + pure RHS (zero spill!)
            mc_eval_scalar(n.b, rhs_want);
            mi_mov(R_X1, R_X0);
            mi_mov(R_X0, lreg as u32);
        } else if !is_flt && op != TK_DIV && op != TK_MOD &&
                  mc_expr_is_pure_nocall(n.b) && g_mc_scratch_depth < 3 {
            // Fast path 3b: hold LHS in a caller-saved scratch reg [R_X5, R_X3, R_X2] across pure nocall RHS!
            let sreg = mc_scratch_reg(g_mc_scratch_depth);
            g_mc_scratch_depth += 1;
            mc_eval_scalar_to(n.a, op_ty, sreg);
            mc_eval_scalar(n.b, rhs_want);
            g_mc_scratch_depth -= 1;
            if op == TK_PLUS { mi_add_reg(R_X0, sreg, R_X0); }
            else if op == TK_MINUS { mi_sub_reg(R_X0, sreg, R_X0); }
            else if op == TK_MUL { mi_mul(R_X0, sreg, R_X0); }
            else if op == TK_BITAND { mi_and_reg(R_X0, sreg, R_X0); }
            else if op == TK_BITOR { mi_orr_reg(R_X0, sreg, R_X0); }
            else if op == TK_XOR { mi_eor_reg(R_X0, sreg, R_X0); }
            else if op == TK_SHL || op == TK_SHR { mc_emit_var_shift(op, is_signed, op_ty, R_X0, sreg, R_X0); }
            else {
                mi_cmp_reg(sreg, R_X0);
                if op == TK_EQ { mi_cset(R_X0, CC_EQ); }
                else if op == TK_NEQ { mi_cset(R_X0, CC_NE); }
                else if op == TK_LT { mi_cset(R_X0, if is_signed { CC_LT } else { CC_LO }); }
                else if op == TK_LTEQ { mi_cset(R_X0, if is_signed { CC_LE } else { CC_LS }); }
                else if op == TK_GT { mi_cset(R_X0, if is_signed { CC_GT } else { CC_HI }); }
                else if op == TK_GTEQ { mi_cset(R_X0, if is_signed { CC_GE } else { CC_HS }); }
                return;
            }
            if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
            }
            return;
        } else if g_mc_temp_reg_cur < g_mc_temp_reg_lim {
            // Fast path 4: hold LHS in a callee-saved temp reg across arbitrary RHS / recursive calls!
            let treg = g_mc_temp_reg_cur;
            g_mc_temp_reg_cur += 1;
            mc_eval_scalar_to(n.a, op_ty, treg);
            mc_eval_scalar(n.b, rhs_want);
            g_mc_temp_reg_cur -= 1;
            if !is_flt && op != TK_DIV && op != TK_MOD {
                if op == TK_PLUS { mi_add_reg(R_X0, treg, R_X0); }
                else if op == TK_MINUS { mi_sub_reg(R_X0, treg, R_X0); }
                else if op == TK_MUL { mi_mul(R_X0, treg, R_X0); }
                else if op == TK_BITAND { mi_and_reg(R_X0, treg, R_X0); }
                else if op == TK_BITOR { mi_orr_reg(R_X0, treg, R_X0); }
                else if op == TK_XOR { mi_eor_reg(R_X0, treg, R_X0); }
                else if op == TK_SHL || op == TK_SHR { mc_emit_var_shift(op, is_signed, op_ty, R_X0, treg, R_X0); }
                else {
                    mi_cmp_reg(treg, R_X0);
                    if op == TK_EQ { mi_cset(R_X0, CC_EQ); }
                    else if op == TK_NEQ { mi_cset(R_X0, CC_NE); }
                    else if op == TK_LT { mi_cset(R_X0, if is_signed { CC_LT } else { CC_LO }); }
                    else if op == TK_LTEQ { mi_cset(R_X0, if is_signed { CC_LE } else { CC_LS }); }
                    else if op == TK_GT { mi_cset(R_X0, if is_signed { CC_GT } else { CC_HI }); }
                    else if op == TK_GTEQ { mi_cset(R_X0, if is_signed { CC_GE } else { CC_HS }); }
                    return;
                }
                if et != NO_ID && g_ast_types[et as i64].kind == TY_INT {
                    mc_narrow_int(R_X0, g_ast_types[et as i64].storage);
                }
                return;
            }
            mi_mov(R_X1, R_X0);
            mi_mov(R_X0, treg);
        } else {
            mc_eval_scalar(n.a, op_ty);
            let lhs_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, lhs_slot, 8);
            mc_eval_scalar(n.b, rhs_want);
            mi_mov(R_X1, R_X0);
            mi_ld_mem(R_X0, R_X29, lhs_slot, 8, false);
        }

        if is_flt {
            let f32m = mc_is_f32(op_ty);
            if op == TK_PLUS || op == TK_MINUS || op == TK_MUL || op == TK_DIV {
                mi_flt_arith(op, f32m, R_X0, R_X0, R_X1);
            } else {
                mi_flt_cmp_set(op, f32m, R_X0, R_X0, R_X1);
            }
            return;
        }

        if op == TK_PLUS { mi_add_reg(R_X0, R_X0, R_X1); }
        else if op == TK_MINUS { mi_sub_reg(R_X0, R_X0, R_X1); }
        else if op == TK_MUL { mi_mul(R_X0, R_X0, R_X1); }
        else if op == TK_DIV || op == TK_MOD {
            mc_emit_divmod(op == TK_MOD, is_signed, R_X0, R_X0, R_X1);
        } else if op == TK_BITAND { mi_and_reg(R_X0, R_X0, R_X1); }
        else if op == TK_BITOR { mi_orr_reg(R_X0, R_X0, R_X1); }
        else if op == TK_XOR { mi_eor_reg(R_X0, R_X0, R_X1); }
        else if op == TK_SHL || op == TK_SHR { mc_emit_var_shift(op, is_signed, op_ty, R_X0, R_X0, R_X1); }
        else {
            mi_cmp_reg(R_X0, R_X1);
            if op == TK_EQ { mi_cset(R_X0, CC_EQ); }
            else if op == TK_NEQ { mi_cset(R_X0, CC_NE); }
            else if op == TK_LT { mi_cset(R_X0, if is_signed { CC_LT } else { CC_LO }); }
            else if op == TK_LTEQ { mi_cset(R_X0, if is_signed { CC_LE } else { CC_LS }); }
            else if op == TK_GT { mi_cset(R_X0, if is_signed { CC_GT } else { CC_HI }); }
            else if op == TK_GTEQ { mi_cset(R_X0, if is_signed { CC_GE } else { CC_HS }); }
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
                mi_flt_to_int(R_X0, stt.storage == FS_F32, mc_int_signed(ttt.storage));
            }
            mc_narrow_int(R_X0, ttt.storage);
        } else if ttt.kind == TY_FLT {
            let d_f32 = ttt.storage == FS_F32;
            if stt.kind == TY_INT {
                mi_int_to_flt(R_X0, mc_int_signed(stt.storage), d_f32);
            } else if stt.kind == TY_FLT && stt.storage != ttt.storage {
                mi_flt_cvt(R_X0, d_f32);
            }
        } else if ttt.kind == TY_BOOL {
            mi_cmp_imm(R_X0, 0);
            mi_cset(R_X0, CC_NE);
        }
        return;
    }
    if k == NK_CALL {
        mc_eval_call(nid, 0, NO_ID);
        return;
    }
    if k == NK_BLOCK || k == NK_IFEXPR || k == NK_EARLYBLOCK || k == NK_INLINEBLOCK {
        if !mc_is_void(et) && mc_is_scalar(et) {
            // val_slot == 0 keeps scalar results directly in X0 with zero stack spill
            g_mc_in_tail_pos = saved_tail;
            mc_eval_into(nid, et, 0);
            g_mc_in_tail_pos = false;
            return;
        }
        let slot = mc_alloc_slot(8, 8);
        mc_eval_into(nid, et, slot);
        if !mc_is_void(et) { mc_load_scalar_at(R_X0, R_X29, slot, et); }
        return;
    }
    if k == NK_MATCHEXPR || k == NK_LOOPEXPR {
        let slot = mc_alloc_slot(8, 8);
        mc_eval_into(nid, et, slot);
        if !mc_is_void(et) { mc_load_scalar_at(R_X0, R_X29, slot, et); }
        return;
    }
    mc_fail(n.fileidx, n.line, "unsupported scalar expression in native backend");
}

// Lower ANY expression `nid` directly into frame slot `dst_slot` (negative fp_off from x29).
// Elementwise unary operation on a struct value (recursing into nested structs).
recursive fn mc_emit_struct_unop_at(dst_slot: i64, sa: i64, off: i64, ty: u32, op: u8, fileidx: i32, line: u32) {
    if g_mc_failed || ty == NO_ID { return; }
    let t = g_ast_types[ty as i64];
    if t.kind == TY_STRUCT {
        let si = mc_find_sinst(ty);
        if si == NO_ID { mc_fail(fileidx, line, "unresolved struct in elementwise unary op"); return; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var fi: u32 = 0;
        while fi < st.fields_len && fi < inst.ftypes_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                let foff, ft = mc_field_offset(ty, fi as i32);
                mc_emit_struct_unop_at(dst_slot, sa, off + foff, ft, op, fileidx, line);
                if g_mc_failed { return; }
            }
            fi += 1;
        }
        return;
    }
    if t.kind == TY_INT || t.kind == TY_FLT || t.kind == TY_BOOL {
        mc_load_scalar_at(R_X0, R_X29, sa + off, ty);
        if op == TK_MINUS {
            if t.kind == TY_FLT { mi_flt_neg(R_X0, mc_is_f32(ty)); }
            else { mi_neg(R_X0, R_X0); if t.kind == TY_INT { mc_narrow_int(R_X0, t.storage); } }
        } else if op == TK_BITNOT {
            mi_mvn(R_X0, R_X0);
            if t.kind == TY_INT { mc_narrow_int(R_X0, t.storage); }
        } else if op == TK_NOT {
            mi_cmp_imm(R_X0, 0);
            mi_cset(R_X0, CC_EQ);
        }
        mc_store_scalar_at(R_X0, R_X29, dst_slot + off, ty);
        return;
    }
    mc_fail(fileidx, line, "unsupported field type in elementwise struct unary op");
}

// Elementwise binary operation on a struct value (supports struct-struct and struct-scalar broadcast).
recursive fn mc_emit_struct_binop_at(dst_slot: i64, sa: i64, sb: i64, off: i64, ty: u32, op: u8,
                                     a_scalar: bool, b_scalar: bool, fileidx: i32, line: u32) {
    if g_mc_failed || ty == NO_ID { return; }
    let t = g_ast_types[ty as i64];
    if t.kind == TY_STRUCT {
        let si = mc_find_sinst(ty);
        if si == NO_ID { mc_fail(fileidx, line, "unresolved struct in elementwise binary op"); return; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var fi: u32 = 0;
        while fi < st.fields_len && fi < inst.ftypes_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                let foff, ft = mc_field_offset(ty, fi as i32);
                mc_emit_struct_binop_at(dst_slot, sa, sb, off + foff, ft, op, a_scalar, b_scalar, fileidx, line);
                if g_mc_failed { return; }
            }
            fi += 1;
        }
        return;
    }
    if t.kind == TY_INT || t.kind == TY_FLT {
        mc_load_scalar_at(R_X0, R_X29, if a_scalar { sa } else { sa + off }, ty);
        mc_load_scalar_at(R_X1, R_X29, if b_scalar { sb } else { sb + off }, ty);
        if t.kind == TY_FLT {
            mi_flt_arith(op, mc_is_f32(ty), R_X0, R_X0, R_X1);
        } else {
            let is_signed = mc_int_signed(t.storage);
            if op == TK_PLUS || op == TK_PLUSEQ { mi_add_reg(R_X0, R_X0, R_X1); }
            else if op == TK_MINUS || op == TK_MINUSEQ { mi_sub_reg(R_X0, R_X0, R_X1); }
            else if op == TK_MUL || op == TK_MULEQ { mi_mul(R_X0, R_X0, R_X1); }
            else if op == TK_DIV || op == TK_DIVEQ || op == TK_MOD || op == TK_MODEQ {
                mc_emit_divmod(op == TK_MOD || op == TK_MODEQ, is_signed, R_X0, R_X0, R_X1);
            } else if op == TK_BITAND || op == TK_ANDEQ { mi_and_reg(R_X0, R_X0, R_X1); }
            else if op == TK_BITOR || op == TK_OREQ { mi_orr_reg(R_X0, R_X0, R_X1); }
            else if op == TK_XOR || op == TK_XOREQ { mi_eor_reg(R_X0, R_X0, R_X1); }
            else if op == TK_SHL || op == TK_SHLEQ { mc_emit_var_shift(TK_SHL, is_signed, ty, R_X0, R_X0, R_X1); }
            else if op == TK_SHR || op == TK_SHREQ { mc_emit_var_shift(TK_SHR, is_signed, ty, R_X0, R_X0, R_X1); }
            mc_narrow_int(R_X0, t.storage);
        }
        mc_store_scalar_at(R_X0, R_X29, dst_slot + off, ty);
        return;
    }
    mc_fail(fileidx, line, "unsupported field type in elementwise struct binary op");
}

// Helper: find first leaf scalar type of a struct (used for scalar-broadcast coercion in elementwise ops).
recursive fn mc_struct_leaf_scalar_ty(ty: u32) -> u32 {
    if ty == NO_ID { return NO_ID; }
    let t = g_ast_types[ty as i64];
    if t.kind == TY_INT || t.kind == TY_FLT { return ty; }
    if t.kind == TY_STRUCT {
        let si = mc_find_sinst(ty);
        if si == NO_ID { return NO_ID; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        var fi: u32 = 0;
        while fi < st.fields_len && fi < inst.ftypes_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                let leaf = mc_struct_leaf_scalar_ty(ft);
                if leaf != NO_ID { return leaf; }
            }
            fi += 1;
        }
    }
    return NO_ID;
}

recursive fn mc_eval_into(nid: u32, dst_ty: u32, dst_slot: i64) {
    if g_mc_failed { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;
    let nt = tc_get_node_ty(nid);
    let ty = if dst_ty != NO_ID && !mc_is_void(dst_ty) { dst_ty } else { nt };

    if mc_is_void(ty) {
        if k == NK_CALL { mc_eval_call(nid, 0, NO_ID); return; }
        if k == NK_BLOCK {
            if (n.flags & NF_FLAG6) != 0 { return; }
            mc_lower_block(nid, false, NO_ID, 0);
            return;
        }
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
    if k == NK_MATCHEXPR {
        if dst_slot == 0 {
            let tmp = mc_alloc_slot(8, 8);
            mc_lower_match(nid, true, ty, tmp);
            mc_load_scalar_at(R_X0, R_X29, tmp, ty);
            return;
        }
        mc_lower_match(nid, true, ty, dst_slot);
        return;
    }
    if k == NK_LOOPEXPR {
        if dst_slot == 0 {
            let tmp = mc_alloc_slot(8, 8);
            mc_lower_loop_expr(nid, true, ty, tmp);
            mc_load_scalar_at(R_X0, R_X29, tmp, ty);
            return;
        }
        mc_lower_loop_expr(nid, true, ty, dst_slot);
        return;
    }

    if mc_is_scalar(ty) {
        mc_eval_scalar(nid, ty);
        if dst_slot != 0 { mc_store_scalar_at(R_X0, R_X29, dst_slot, ty); }
        return;
    }

    // String literal -> slice {ptr, len} or growable u8[>..]
    if k == NK_STRLIT {
        let s = ast_str(n.text);
        let ro = mc_rodata_add(s);
        let tt = g_ast_types[ty as i64];
        if tt.kind == TY_SLICE {
            mi_lea_rel(R_X0, REL_RODATA, ro);
            mi_mov_i64(R_X1, s.len);
            mi_st_mem(R_X0, R_X29, dst_slot, 8);
            mi_st_mem(R_X1, R_X29, dst_slot + 8, 8);
            return;
        }
        if mc_is_growable(ty) {
            mi_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, 24);
            if s.len > 0 {
                mi_add_off(R_X0, R_X29, dst_slot);
                mi_mov_i64(R_X1, 1);
                mi_mov_i64(R_X2, s.len);
                mi_bl_lbl(g_mc_rt_vec_ensure);
                mi_ld_mem(R_X0, R_X29, dst_slot, 8, false);
                mi_lea_rel(R_X1, REL_RODATA, ro);
                mi_mov_i64(R_X2, s.len);
                mi_call_c_i3(g_mc_imp_memcpy, 3);
                mi_mov_i64(R_X9, s.len);
                mi_st_mem(R_X9, R_X29, dst_slot + 8, 8);
            }
            return;
        }
        if tt.kind == TY_ARRAY {
            let sz = mc_type_size(ty);
            mi_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, sz);
            if s.len > 0 {
                mi_add_off(R_X0, R_X29, dst_slot);
                mi_lea_rel(R_X1, REL_RODATA, ro);
                mi_mov_i64(R_X2, s.len);
                mi_call_c_i3(g_mc_imp_memcpy, 3);
            }
            if tt.akind == AK_LIMITED {
                let lo = mc_align_up(mc_arr_count(ty), 8);
                mi_mov_i64(R_X9, s.len);
                mi_st_mem(R_X9, R_X29, dst_slot + lo, 8);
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
        mi_st_mem(R_X0, R_X29, p_slot, 8);
        mi_st_mem(R_X1, R_X29, l_slot, 8);

        let lo_slot = mc_alloc_slot(8, 8);
        if n.b != NO_ID {
            mc_eval_scalar(n.b, tc_get_node_ty(n.b));
            if (n.flags & NF_FLAG0) != 0 {
                mi_ld_mem(R_X1, R_X29, l_slot, 8, true);
                mi_sub_reg(R_X0, R_X1, R_X0);
            }
        } else {
            mi_mov_i64(R_X0, 0);
        }
        mi_st_mem(R_X0, R_X29, lo_slot, 8);

        if n.c != NO_ID {
            mc_eval_scalar(n.c, tc_get_node_ty(n.c));
            if (n.flags & NF_FLAG1) != 0 {
                mi_ld_mem(R_X1, R_X29, l_slot, 8, true);
                mi_sub_reg(R_X0, R_X1, R_X0);
            }
        } else {
            mi_ld_mem(R_X0, R_X29, l_slot, 8, true);
        }
        // X0 = hi, X1 = lo, X2 = len; check 0 <= lo <= hi <= len
        mi_ld_mem(R_X1, R_X29, lo_slot, 8, true);
        mi_ld_mem(R_X2, R_X29, l_slot, 8, true);
        let bad_sl = mi_new_label();
        let ok_sl = mi_new_label();
        mi_cmp_imm(R_X1, 0); mi_bcond_lbl(CC_LT, bad_sl);
        mi_cmp_reg(R_X0, R_X1); mi_bcond_lbl(CC_LT, bad_sl);
        mi_cmp_reg(R_X0, R_X2); mi_bcond_lbl(CC_GT, bad_sl);
        mi_b_lbl(ok_sl);
        mi_bind_label(bad_sl);
        mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
        mi_mov_i64(R_X1, 19);
        mi_bl_lbl(g_mc_rt_abort);
        mi_bind_label(ok_sl);

        mi_sub_reg(R_X3, R_X0, R_X1); // new_len = hi - lo
        mi_mov_i64(R_X4, esz);
        mi_mul(R_X4, R_X1, R_X4);
        mi_ld_mem(R_X5, R_X29, p_slot, 8, false);
        mi_add_reg(R_X5, R_X5, R_X4);
        if g_ast_types[ty as i64].kind == TY_ARRAY && g_ast_types[ty as i64].akind == AK_LIMITED {
            let cap = mc_arr_count(ty);
            let len_off = mc_align_up(cap * esz, 8);
            let sp_s = mc_alloc_slot(8, 8);
            let sn_s = mc_alloc_slot(8, 8);
            mi_st_mem(R_X5, R_X29, sp_s, 8);
            mi_st_mem(R_X3, R_X29, sn_s, 8);
            let ok_lim = mi_new_label();
            mi_cmp_imm(R_X3, cap);
            mi_bcond_lbl(CC_LE, ok_lim);
            mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
            mi_mov_i64(R_X1, 19);
            mi_bl_lbl(g_mc_rt_abort);
            mi_bind_label(ok_lim);
            mi_ld_mem(R_X2, R_X29, sn_s, 8, true);
            mi_st_mem(R_X2, R_X29, dst_slot + len_off, 8);
            let skip_lim = mi_new_label();
            mi_cbz_lbl(R_X2, skip_lim);
            mi_mov_i64(R_X3, esz);
            mi_mul(R_X2, R_X2, R_X3);
            mi_add_off(R_X0, R_X29, dst_slot);
            mi_ld_mem(R_X1, R_X29, sp_s, 8, false);
            mi_call_c_i3(g_mc_imp_memmove, 3);
            mi_bind_label(skip_lim);
            return;
        }
        mi_st_mem(R_X5, R_X29, dst_slot, 8);
        mi_st_mem(R_X3, R_X29, dst_slot + 8, 8);
        return;
    }

    // Struct literal (including enum variant construction)
    if k == NK_STRUCTLIT {
        let sl = g_ast_slits[n.b as i64];
        let sz = mc_type_size(ty);
        mi_add_off(R_X0, R_X29, dst_slot);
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
                mi_mov_i64(R_X9, vi);
                mi_st_mem(R_X9, R_X29, dst_slot, 4);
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
                        if (fin.name.len == 0 && ii == fi) || (fin.name.len > 0 && ast_span_eq(fin.name, f.name)) {
                            val_nid = fin.val;
                            break;
                        }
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
        var non_pad_i: u32 = 0;
        var fi:        u32 = 0;
        while fi < st.fields_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                let foff, ft = mc_field_offset(ty, fi as i32);
                var val_nid = if sl.spread == NO_ID { f.default_val } else { NO_ID };
                var ii: u32 = 0;
                while ii < sl.inits_len {
                    let fin = g_ast_inits[(sl.inits_off + ii) as i64];
                    if (fin.name.len == 0 && ii == non_pad_i) || (fin.name.len > 0 && ast_span_eq(fin.name, f.name)) {
                        val_nid = fin.val;
                        break;
                    }
                    ii += 1;
                }
                if val_nid != NO_ID {
                    mc_eval_into(val_nid, ft, dst_slot + foff);
                }
                non_pad_i += 1;
            }
            fi += 1;
        }
        return;
    }

    // Enum unit variant constant (e.g. Color::Red)
    if k == NK_DOT && (g_tc_nflags[nid as i64] & TCNF_VARIANT_CONST) != 0 {
        let sz = mc_type_size(ty);
        mi_add_off(R_X0, R_X29, dst_slot);
        mc_emit_zero(R_X0, sz);
        let vi = g_tc_naux[nid as i64];
        mi_mov_i64(R_X9, vi);
        mi_st_mem(R_X9, R_X29, dst_slot, 4);
        return;
    }

    // Array literal [a, b, c] or [v; N] or []
    if k == NK_ARRAYLIT {
        let tt = g_ast_types[ty as i64];
        let elem_ty = tt.sub;
        let esz = mc_type_size(elem_ty);
        if mc_is_growable(ty) {
            mi_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, 24);
            if (n.flags & NF_FLAG1) != 0 {
                // Runtime-capacity growable array literal `[; cap_expr]` -> reserve cap, len=0
                mc_eval_scalar(n.c, tc_get_node_ty(n.c));
                let cap_ok = mi_new_label();
                let cap_done = mi_new_label();
                mi_cmp_imm(R_X0, 0);
                mi_bcond_lbl(CC_GE, cap_ok);
                mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                mi_mov_i64(R_X1, 19);
                mi_bl_lbl(g_mc_rt_abort);
                mi_bind_label(cap_ok);
                mi_cbz_lbl(R_X0, cap_done);
                mi_mov(R_X2, R_X0);
                mi_add_off(R_X0, R_X29, dst_slot);
                mi_mov_i64(R_X1, esz);
                mi_bl_lbl(g_mc_rt_vec_ensure);
                mi_bind_label(cap_done);
                return;
            }
            let cnt = if (n.flags & NF_FLAG0) != 0 {
                let ok_c, cv = tc_const_int(n.b);
                if ok_c { cv } else { 0 }
            } else { n.b as i64 };
            if (n.flags & NF_FLAG0) != 0 {
                // Repeat literal `[val; N]` — always evaluate `val` once (even if N == 0!)
                let tmp = mc_alloc_slot(esz, mc_type_align(elem_ty));
                mc_eval_into(n.a, elem_ty, tmp);
                if cnt > 0 {
                    mi_add_off(R_X0, R_X29, dst_slot);
                    mi_mov_i64(R_X1, esz);
                    mi_mov_i64(R_X2, cnt);
                    mi_bl_lbl(g_mc_rt_vec_ensure);
                    mi_mov_i64(R_X9, cnt);
                    mi_st_mem(R_X9, R_X29, dst_slot + 8, 8);
                    if cnt <= 8 {
                        var ci: i64 = 0;
                        while ci < cnt {
                            mi_ld_mem(R_X0, R_X29, dst_slot, 8, false);
                            if ci * esz != 0 { mi_add_off(R_X0, R_X0, ci * esz); }
                            mi_add_off(R_X1, R_X29, tmp);
                            mc_emit_memcpy(R_X0, R_X1, esz);
                            ci += 1;
                        }
                    } else {
                        let fi_slot = mc_alloc_slot(8, 8);
                        mi_st_mem(R_XZR, R_X29, fi_slot, 8);
                        let fl_top = mi_new_label();
                        let fl_end = mi_new_label();
                        mi_bind_label(fl_top);
                        mi_ld_mem(R_X9, R_X29, fi_slot, 8, true);
                        mi_cmp_imm(R_X9, cnt);
                        mi_bcond_lbl(CC_GE, fl_end);
                        mi_mov_i64(R_X10, esz);
                        mi_mul(R_X10, R_X9, R_X10);
                        mi_ld_mem(R_X0, R_X29, dst_slot, 8, false);
                        mi_add_reg(R_X0, R_X0, R_X10);
                        mi_add_off(R_X1, R_X29, tmp);
                        mc_emit_memcpy(R_X0, R_X1, esz);
                        mi_ld_mem(R_X9, R_X29, fi_slot, 8, true);
                        mi_add_imm(R_X9, R_X9, 1);
                        mi_st_mem(R_X9, R_X29, fi_slot, 8);
                        mi_b_lbl(fl_top);
                        mi_bind_label(fl_end);
                    }
                }
            } else if cnt > 0 && n.a != NO_ID {
                mi_add_off(R_X0, R_X29, dst_slot);
                mi_mov_i64(R_X1, esz);
                mi_mov_i64(R_X2, cnt);
                mi_bl_lbl(g_mc_rt_vec_ensure);
                mi_mov_i64(R_X9, cnt);
                mi_st_mem(R_X9, R_X29, dst_slot + 8, 8);
                let tmp = mc_alloc_slot(esz, mc_type_align(elem_ty));
                var ci: u32 = 0;
                while ci < n.b {
                    mc_eval_into(g_ast_node_ids[(n.a + ci) as i64], elem_ty, tmp);
                    mi_ld_mem(R_X0, R_X29, dst_slot, 8, false);
                    if ci * esz != 0 { mi_add_off(R_X0, R_X0, ci * esz); }
                    mi_add_off(R_X1, R_X29, tmp);
                    mc_emit_memcpy(R_X0, R_X1, esz);
                    ci += 1;
                }
            }
            return;
        }
        // Fixed or limited array (or slice literal backed by temp array)
        if (n.flags & NF_FLAG1) != 0 {
            mc_fail(n.fileidx, n.line, "runtime-sized non-growable array literal not yet implemented in native backend");
            return;
        }
        let cnt = if (n.flags & NF_FLAG0) != 0 {
            let ok_c, cv = tc_const_int(n.b);
            if ok_c { cv } else { mc_arr_count(ty) }
        } else { n.b as i64 };
        var target_slot = dst_slot;
        if tt.kind == TY_SLICE {
            target_slot = mc_alloc_slot(cnt * esz, mc_type_align(elem_ty));
        } else {
            mi_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, mc_type_size(ty));
        }
        if (n.flags & NF_FLAG0) != 0 {
            if cnt == 0 {
                // Still evaluate fill expression once for side effects (fixed_array_bulk_fill.k)
                let tmp0 = mc_alloc_slot(esz, mc_type_align(elem_ty));
                mc_eval_into(n.a, elem_ty, tmp0);
            } else if cnt <= 8 {
                mc_eval_into(n.a, elem_ty, target_slot);
                var ci: i64 = 1;
                while ci < cnt {
                    mi_add_off(R_X0, R_X29, target_slot + ci * esz);
                    mi_add_off(R_X1, R_X29, target_slot);
                    mc_emit_memcpy(R_X0, R_X1, esz);
                    ci += 1;
                }
            } else {
                mc_eval_into(n.a, elem_ty, target_slot);
                let fi_slot = mc_alloc_slot(8, 8);
                mi_mov_i64(R_X9, 1);
                mi_st_mem(R_X9, R_X29, fi_slot, 8);
                let fl_top = mi_new_label();
                let fl_end = mi_new_label();
                mi_bind_label(fl_top);
                mi_ld_mem(R_X9, R_X29, fi_slot, 8, true);
                mi_cmp_imm(R_X9, cnt);
                mi_bcond_lbl(CC_GE, fl_end);
                mi_mov_i64(R_X10, esz);
                mi_mul(R_X10, R_X9, R_X10);
                mi_add_off(R_X0, R_X29, target_slot);
                mi_add_reg(R_X0, R_X0, R_X10);
                mi_add_off(R_X1, R_X29, target_slot);
                mc_emit_memcpy(R_X0, R_X1, esz);
                mi_ld_mem(R_X9, R_X29, fi_slot, 8, true);
                mi_add_imm(R_X9, R_X9, 1);
                mi_st_mem(R_X9, R_X29, fi_slot, 8);
                mi_b_lbl(fl_top);
                mi_bind_label(fl_end);
            }
        } else if n.a != NO_ID {
            var ci: u32 = 0;
            while ci < n.b {
                mc_eval_into(g_ast_node_ids[(n.a + ci) as i64], elem_ty, target_slot + ci * esz);
                ci += 1;
            }
        }
        if tt.kind == TY_SLICE {
            mi_add_off(R_X0, R_X29, target_slot);
            mi_mov_i64(R_X1, cnt);
            mi_st_mem(R_X0, R_X29, dst_slot, 8);
            mi_st_mem(R_X1, R_X29, dst_slot + 8, 8);
        } else if tt.akind == AK_LIMITED {
            let lo = mc_align_up(mc_arr_count(ty) * esz, 8);
            mi_mov_i64(R_X9, cnt);
            mi_st_mem(R_X9, R_X29, dst_slot + lo, 8);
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
            mi_add_off(R_X0, R_X29, dst_slot);
            mc_emit_zero(R_X0, mc_type_size(ty));
            mi_mov_i64(R_X9, vi);
            mi_st_mem(R_X9, R_X29, dst_slot, 4);
            mc_eval_into(n.a, st, dst_slot + 8);
            return;
        }
        if g_ast_types[ty as i64].kind == TY_SLICE && st != NO_ID && g_ast_types[st as i64].kind == TY_ARRAY {
            let src_ty = mc_eval_addr(n.a, true);
            mc_load_view_from_addr(R_X0, src_ty);
            mi_st_mem(R_X0, R_X29, dst_slot, 8);
            mi_st_mem(R_X1, R_X29, dst_slot + 8, 8);
            return;
        }
        mc_eval_into(n.a, ty, dst_slot);
        return;
    }
    if k == NK_UNARY && g_ast_types[ty as i64].kind == TY_STRUCT {
        let sz = mc_type_size(ty);
        let sa = mc_alloc_slot(sz, mc_type_align(ty));
        mc_eval_into(n.a, ty, sa);
        if g_mc_failed { return; }
        mi_add_off(R_X0, R_X29, dst_slot);
        mc_emit_zero(R_X0, sz);
        mc_emit_struct_unop_at(dst_slot, sa, 0, ty, n.op, n.fileidx, n.line);
        return;
    }
    if k == NK_BINARY && g_ast_types[ty as i64].kind == TY_STRUCT {
        let sz = mc_type_size(ty);
        let al = mc_type_align(ty);
        let ta_raw = tc_get_node_ty(n.a);
        let tb_raw = tc_get_node_ty(n.b);
        let ta = if ta_raw != NO_ID && g_ast_types[ta_raw as i64].kind == TY_REF { g_ast_types[ta_raw as i64].sub } else { ta_raw };
        let tb = if tb_raw != NO_ID && g_ast_types[tb_raw as i64].kind == TY_REF { g_ast_types[tb_raw as i64].sub } else { tb_raw };
        let a_sc = ta != NO_ID && mc_is_scalar(ta);
        let b_sc = tb != NO_ID && mc_is_scalar(tb);
        let leaf_ty = if a_sc || b_sc { mc_struct_leaf_scalar_ty(ty) } else { NO_ID };
        let sa = if a_sc { mc_alloc_slot(8, 8) } else { mc_alloc_slot(sz, al) };
        if a_sc {
            let want_a = if leaf_ty != NO_ID { leaf_ty } else { ta };
            mc_eval_scalar(n.a, want_a);
            mc_store_scalar_at(R_X0, R_X29, sa, want_a);
        } else {
            mc_eval_into(n.a, ty, sa);
        }
        if g_mc_failed { return; }
        let sb = if b_sc { mc_alloc_slot(8, 8) } else { mc_alloc_slot(sz, al) };
        if b_sc {
            let want_b = if leaf_ty != NO_ID { leaf_ty } else { tb };
            mc_eval_scalar(n.b, want_b);
            mc_store_scalar_at(R_X0, R_X29, sb, want_b);
        } else {
            mc_eval_into(n.b, ty, sb);
        }
        if g_mc_failed { return; }
        mi_add_off(R_X0, R_X29, dst_slot);
        mc_emit_zero(R_X0, sz);
        mc_emit_struct_binop_at(dst_slot, sa, sb, 0, ty, n.op, a_sc, b_sc, n.fileidx, n.line);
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
        mi_st_mem(R_X0, R_X29, dst_slot, 8);
        mi_st_mem(R_X1, R_X29, dst_slot + 8, 8);
        return;
    }
    // Slice or different array assigned into a limited array `T[..N]`
    if g_ast_types[ty as i64].kind == TY_ARRAY && g_ast_types[ty as i64].akind == AK_LIMITED &&
       (g_ast_types[src_ty as i64].kind == TY_SLICE ||
        (g_ast_types[src_ty as i64].kind == TY_ARRAY && src_ty != ty)) {
           let cap = mc_arr_count(ty);
           let esz = mc_type_size(g_ast_types[ty as i64].sub);
           let len_off = mc_align_up(cap * esz, 8);
           mc_load_view_from_addr(R_X0, src_ty);
           let sp_s = mc_alloc_slot(8, 8);
           let sn_s = mc_alloc_slot(8, 8);
           mi_st_mem(R_X0, R_X29, sp_s, 8);
           mi_st_mem(R_X1, R_X29, sn_s, 8);
           let ok_l = mi_new_label();
           mi_cmp_imm(R_X1, cap);
           mi_bcond_lbl(CC_LE, ok_l);
           mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
           mi_mov_i64(R_X1, 19);
           mi_bl_lbl(g_mc_rt_abort);
           mi_bind_label(ok_l);
           mi_ld_mem(R_X2, R_X29, sn_s, 8, true);
           mi_st_mem(R_X2, R_X29, dst_slot + len_off, 8);
           let skip_l = mi_new_label();
           mi_cbz_lbl(R_X2, skip_l);
           mi_mov_i64(R_X3, esz);
           mi_mul(R_X2, R_X2, R_X3);
           mi_add_off(R_X0, R_X29, dst_slot);
           mi_ld_mem(R_X1, R_X29, sp_s, 8, false);
           mi_call_c_i3(g_mc_imp_memmove, 3);
           mi_bind_label(skip_l);
           return;
       }
    let sz = mc_type_size(ty);
    mi_mov(R_X1, R_X0);
    mi_add_off(R_X0, R_X29, dst_slot);
    mc_emit_memcpy(R_X0, R_X1, sz);
}

// ---- Builtin & Function Calls ----------------------------------------------

fn mc_emit_print_lit(s: const u8[:]) {
    if s.len == 0 { return; }
    let ro = mc_rodata_add(s);
    mi_lea_rel(R_X0, REL_RODATA, ro);
    mi_mov_i64(R_X1, s.len);
    mi_bl_lbl(g_mc_rt_print_str);
}

recursive fn mc_can_print_ty(ty: u32, nested: bool, depth: i64) -> bool {
    if ty == NO_ID || depth > 8 { return false; }
    let t = g_ast_types[ty as i64];
    if t.kind == TY_INT { return t.storage != IS_VARINT; }
    if t.kind == TY_BOOL || t.kind == TY_FLT { return true; }
    if t.kind == TY_ARRAY || t.kind == TY_SLICE {
        let elem = t.sub;
        if elem == NO_ID { return false; }
        let et = g_ast_types[elem as i64];
        if et.kind == TY_INT && et.storage == IS_U8 { return true; }
        if et.kind == TY_ARRAY && et.akind == AK_VAR { return false; }
        return mc_can_print_ty(elem, true, depth + 1);
    }
    if t.kind == TY_STRUCT {
        let si = mc_find_sinst(ty);
        if si == NO_ID { return false; }
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        if st.generics_len > 0 || st.callable_arity >= 0 || st.task_erased { return false; }
        var fi: u32 = 0;
        while fi < st.fields_len && fi < inst.ftypes_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                let ft = g_tc_type_ids[(inst.ftypes_off + fi) as i64];
                if !mc_can_print_ty(ft, true, depth + 1) { return false; }
            }
            fi += 1;
        }
        return true;
    }
    if t.kind == TY_ENUM {
        let ei = mc_find_einst(ty);
        if ei == NO_ID { return false; }
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        if en.generics_len > 0 { return false; }
        var vi: u32 = 0;
        while vi < ein.vft_len {
            let run = g_tc_vruns[(ein.vft_off + vi) as i64];
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID && !mc_can_print_ty(ft, true, depth + 1) { return false; }
                fi += 1;
            }
            vi += 1;
        }
        return true;
    }
    if t.kind == TY_VARIANT {
        let ei = mc_find_einst(ty);
        if ei == NO_ID { return false; }
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        if en.generics_len > 0 { return false; }
        let run = g_tc_vruns[(ein.vft_off + t.variant_idx) as i64];
        var fi: u32 = 0;
        while fi < run.fields_len {
            let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
            if ft != NO_ID && !mc_can_print_ty(ft, true, depth + 1) { return false; }
            fi += 1;
        }
        return true;
    }
    return false;
}

// Prints a value of type `ty` whose address is stored in stack slot `ptr_slot`.
recursive fn mc_emit_print_from_ptr(ptr_slot: i64, ty: u32, nested: bool) {
    if g_mc_failed || ty == NO_ID { return; }
    let t = g_ast_types[ty as i64];
    if t.kind == TY_INT {
        mi_ld_mem(R_X9, R_X29, ptr_slot, 8, false);
        mc_load_scalar_at(R_X0, R_X9, 0, ty);
        if mc_int_signed(t.storage) { mi_bl_lbl(g_mc_rt_print_i64); }
        else { mi_bl_lbl(g_mc_rt_print_u64); }
        return;
    }
    if t.kind == TY_BOOL {
        mi_ld_mem(R_X9, R_X29, ptr_slot, 8, false);
        mc_load_scalar_at(R_X0, R_X9, 0, ty);
        mi_bl_lbl(g_mc_rt_print_bool);
        return;
    }
    if t.kind == TY_FLT {
        mi_ld_mem(R_X9, R_X29, ptr_slot, 8, false);
        mc_load_scalar_at(R_X0, R_X9, 0, ty);
        if t.storage == FS_F32 { mi_flt_cvt(R_X0, false); }
        mi_bl_lbl(g_mc_rt_print_f64);
        return;
    }
    if t.kind == TY_ARRAY || t.kind == TY_SLICE {
        let elem = t.sub;
        let et = g_ast_types[elem as i64];
        mi_ld_mem(R_X0, R_X29, ptr_slot, 8, false);
        mc_load_view_from_addr(R_X0, ty);
        if et.kind == TY_INT && et.storage == IS_U8 {
            if !nested {
                mi_bl_lbl(g_mc_rt_print_str);
                return;
            }
            // Nested string inside array/struct/enum: print quoted with C escapes matching k_fmt_quoted().
            let qp_slot = mc_alloc_slot(8, 8);
            let qn_slot = mc_alloc_slot(8, 8);
            let qi_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, qp_slot, 8);
            mi_st_mem(R_X1, R_X29, qn_slot, 8);
            mi_mov_zero(R_X9);
            mi_st_mem(R_X9, R_X29, qi_slot, 8);
            mc_emit_print_lit("\"");
            let q_loop = mi_new_label();
            let q_done = mi_new_label();
            let q_next = mi_new_label();
            let q_c1 = mi_new_label();
            let q_c2 = mi_new_label();
            let q_c3 = mi_new_label();
            let q_c4 = mi_new_label();
            let q_raw = mi_new_label();
            mi_bind_label(q_loop);
            mi_ld_mem(R_X9, R_X29, qi_slot, 8, true);
            mi_ld_mem(R_X10, R_X29, qn_slot, 8, true);
            mi_cmp_reg(R_X9, R_X10);
            mi_bcond_lbl(CC_GE, q_done);
            mi_ld_mem(R_X10, R_X29, qp_slot, 8, false);
            mi_add_reg(R_X10, R_X10, R_X9);
            mi_ld_mem(R_X11, R_X10, 0, 1, false);
            mi_cmp_imm(R_X11, 34); mi_bcond_lbl(CC_NE, q_c1);
            mc_emit_print_lit("\\\""); mi_b_lbl(q_next);
            mi_bind_label(q_c1);
            mi_cmp_imm(R_X11, 92); mi_bcond_lbl(CC_NE, q_c2);
            mc_emit_print_lit("\\\\"); mi_b_lbl(q_next);
            mi_bind_label(q_c2);
            mi_cmp_imm(R_X11, 10); mi_bcond_lbl(CC_NE, q_c3);
            mc_emit_print_lit("\\n"); mi_b_lbl(q_next);
            mi_bind_label(q_c3);
            mi_cmp_imm(R_X11, 13); mi_bcond_lbl(CC_NE, q_c4);
            mc_emit_print_lit("\\r"); mi_b_lbl(q_next);
            mi_bind_label(q_c4);
            mi_cmp_imm(R_X11, 9); mi_bcond_lbl(CC_NE, q_raw);
            mc_emit_print_lit("\\t"); mi_b_lbl(q_next);
            mi_bind_label(q_raw);
            mi_ld_mem(R_X9, R_X29, qi_slot, 8, true);
            mi_ld_mem(R_X0, R_X29, qp_slot, 8, false);
            mi_add_reg(R_X0, R_X0, R_X9);
            mi_mov_i64(R_X1, 1);
            mi_bl_lbl(g_mc_rt_print_str);
            mi_bind_label(q_next);
            mi_ld_mem(R_X9, R_X29, qi_slot, 8, true);
            mi_add_imm(R_X9, R_X9, 1);
            mi_st_mem(R_X9, R_X29, qi_slot, 8);
            mi_b_lbl(q_loop);
            mi_bind_label(q_done);
            mc_emit_print_lit("\"");
            return;
        }
        let vp_slot = mc_alloc_slot(8, 8);
        let vn_slot = mc_alloc_slot(8, 8);
        let vi_slot = mc_alloc_slot(8, 8);
        let ep_slot = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, vp_slot, 8);
        mi_st_mem(R_X1, R_X29, vn_slot, 8);
        mi_mov_zero(R_X9);
        mi_st_mem(R_X9, R_X29, vi_slot, 8);
        mc_emit_print_lit("[");
        let loop_l = mi_new_label();
        let done_l = mi_new_label();
        let nosep_l = mi_new_label();
        let esz = mc_type_size(elem);
        mi_bind_label(loop_l);
        mi_ld_mem(R_X9, R_X29, vi_slot, 8, true);
        mi_ld_mem(R_X10, R_X29, vn_slot, 8, true);
        mi_cmp_reg(R_X9, R_X10);
        mi_bcond_lbl(CC_GE, done_l);
        mi_cbz_lbl(R_X9, nosep_l);
        mc_emit_print_lit(", ");
        mi_bind_label(nosep_l);
        mi_ld_mem(R_X9, R_X29, vi_slot, 8, true);
        mi_mov_i64(R_X10, esz);
        mi_mul(R_X9, R_X9, R_X10);
        mi_ld_mem(R_X10, R_X29, vp_slot, 8, false);
        mi_add_reg(R_X10, R_X10, R_X9);
        mi_st_mem(R_X10, R_X29, ep_slot, 8);
        mc_emit_print_from_ptr(ep_slot, elem, true);
        mi_ld_mem(R_X9, R_X29, vi_slot, 8, true);
        mi_add_imm(R_X9, R_X9, 1);
        mi_st_mem(R_X9, R_X29, vi_slot, 8);
        mi_b_lbl(loop_l);
        mi_bind_label(done_l);
        mc_emit_print_lit("]");
        return;
    }
    if t.kind == TY_STRUCT {
        let si = mc_find_sinst(ty);
        let inst = g_tc_sinsts[si as i64];
        let st = g_ast_structs[inst.st_id as i64];
        {
            var hdr: u8[>..] = [];
            hdr.append(ast_str(st.name));
            hdr.append(" { ");
            mc_emit_print_lit(hdr[..]);
        }
        let fp_slot = mc_alloc_slot(8, 8);
        var first = true;
        var fi: u32 = 0;
        while fi < st.fields_len && fi < inst.ftypes_len {
            let f = g_ast_fields[(st.fields_off + fi) as i64];
            if !f.is_pad {
                if !first { mc_emit_print_lit(", "); }
                first = false;
                let foff, ft = mc_field_offset(ty, fi as i32);
                mi_ld_mem(R_X9, R_X29, ptr_slot, 8, false);
                if foff > 0 { mi_add_off(R_X9, R_X9, foff); }
                mi_st_mem(R_X9, R_X29, fp_slot, 8);
                mc_emit_print_from_ptr(fp_slot, ft, true);
            }
            fi += 1;
        }
        mc_emit_print_lit(" }");
        return;
    }
    if t.kind == TY_ENUM {
        let ei = mc_find_einst(ty);
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        let end_l = mi_new_label();
        let fp_slot = mc_alloc_slot(8, 8);
        var vi: u32 = 0;
        while vi < ein.vft_len {
            let next_l = mi_new_label();
            mi_ld_mem(R_X9, R_X29, ptr_slot, 8, false);
            mi_ld_mem(R_X10, R_X9, 0, 8, true);
            mi_cmp_imm(R_X10, vi);
            mi_bcond_lbl(CC_NE, next_l);
            let vd = g_ast_variants[(en.vars_off + vi) as i64];
            let run = g_tc_vruns[(ein.vft_off + vi) as i64];
            if vd.fields_len == 0 {
                var lbl: u8[>..] = [];
                lbl.append(ast_str(en.name));
                lbl.push('.');
                lbl.append(ast_str(vd.name));
                mc_emit_print_lit(lbl[..]);
            } else {
                {
                    var lbl: u8[>..] = [];
                    lbl.append(ast_str(vd.name));
                    lbl.append(" { ");
                    mc_emit_print_lit(lbl[..]);
                }
                var pay_off: i64 = 0;
                var first = true;
                var fi: u32 = 0;
                while fi < run.fields_len {
                    let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                    if ft != NO_ID {
                        let fa = mc_type_align(ft);
                        pay_off = mc_align_up(pay_off, fa);
                        if !first { mc_emit_print_lit(", "); }
                        first = false;
                        mi_ld_mem(R_X9, R_X29, ptr_slot, 8, false);
                        mi_add_off(R_X9, R_X9, 8 + pay_off);
                        mi_st_mem(R_X9, R_X29, fp_slot, 8);
                        mc_emit_print_from_ptr(fp_slot, ft, true);
                        pay_off += mc_type_size(ft);
                    }
                    fi += 1;
                }
                mc_emit_print_lit(" }");
            }
            mi_b_lbl(end_l);
            mi_bind_label(next_l);
            vi += 1;
        }
        mi_bind_label(end_l);
        return;
    }
    if t.kind == TY_VARIANT {
        let ei = mc_find_einst(ty);
        let ein = g_tc_einsts[ei as i64];
        let en = g_ast_enums[ein.en_id as i64];
        let vi = t.variant_idx;
        let vd = g_ast_variants[(en.vars_off + vi) as i64];
        let run = g_tc_vruns[(ein.vft_off + vi) as i64];
        if vd.fields_len == 0 {
            var lbl: u8[>..] = [];
            lbl.append(ast_str(en.name));
            lbl.push('.');
            lbl.append(ast_str(vd.name));
            mc_emit_print_lit(lbl[..]);
        } else {
            {
                var lbl: u8[>..] = [];
                lbl.append(ast_str(vd.name));
                lbl.append(" { ");
                mc_emit_print_lit(lbl[..]);
            }
            let fp_slot = mc_alloc_slot(8, 8);
            var pay_off: i64 = 0;
            var first = true;
            var fi: u32 = 0;
            while fi < run.fields_len {
                let ft = g_tc_type_ids[(run.ftypes_off + fi) as i64];
                if ft != NO_ID {
                    let fa = mc_type_align(ft);
                    pay_off = mc_align_up(pay_off, fa);
                    if !first { mc_emit_print_lit(", "); }
                    first = false;
                    mi_ld_mem(R_X9, R_X29, ptr_slot, 8, false);
                    if pay_off > 0 { mi_add_off(R_X9, R_X9, pay_off); }
                    mi_st_mem(R_X9, R_X29, fp_slot, 8);
                    mc_emit_print_from_ptr(fp_slot, ft, true);
                    pay_off += mc_type_size(ft);
                }
                fi += 1;
            }
            mc_emit_print_lit(" }");
        }
        return;
    }
}

recursive fn mc_emit_print_arg(arg_nid: u32, has_custom_fmt: bool) {
    let ty = tc_get_node_ty(arg_nid);
    if ty == NO_ID { return; }
    let t0 = g_ast_types[ty as i64];
    let eff_ty = if t0.kind == TY_REF { t0.sub } else { ty };
    let t = g_ast_types[eff_ty as i64];
    if t.kind == TY_INT {
        mc_eval_scalar(arg_nid, eff_ty);
        if mc_int_signed(t.storage) { mi_bl_lbl(g_mc_rt_print_i64); }
        else { mi_bl_lbl(g_mc_rt_print_u64); }
        return;
    }
    if t.kind == TY_BOOL {
        mc_eval_scalar(arg_nid, eff_ty);
        mi_bl_lbl(g_mc_rt_print_bool);
        return;
    }
    if t.kind == TY_FLT {
        mc_eval_scalar(arg_nid, eff_ty);
        if t.storage == FS_F32 {
            mi_flt_cvt(R_X0, false);
        }
        mi_bl_lbl(g_mc_rt_print_f64);
        return;
    }
    if (t.kind == TY_SLICE || t.kind == TY_ARRAY) &&
       g_ast_types[t.sub as i64].kind == TY_INT && g_ast_types[t.sub as i64].storage == IS_U8 {
        let base_ty = mc_eval_addr(arg_nid, true);
        mc_load_view_from_addr(R_X0, base_ty);
        mi_bl_lbl(g_mc_rt_print_str);
        return;
    }
    if !has_custom_fmt && mc_can_print_ty(eff_ty, false, 0) {
        let base_ty = mc_eval_addr(arg_nid, true);
        let pslot = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, pslot, 8);
        mc_emit_print_from_ptr(pslot, base_ty, false);
        return;
    }
    let an = g_ast_nodes[arg_nid as i64];
    mc_fail(an.fileidx, an.line, "unsupported argument type for print() in native backend");
}

// Resolve a user-defined `format(out, val)` specialization attached to a `print`/`format`/`str` call.
fn mc_find_fmtspec(call_nid: u32, fmt_idx: i64, eff_ty: u32) -> u32 {
    if call_nid == NO_ID || !bce_has_cinfo(call_nid) || eff_ty == NO_ID { return NO_ID; }
    let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
    if ci.fmtspecs_len == 0 { return NO_ID; }
    var rel_off: u32 = 0;
    var rel_len: u32 = ci.fmtspecs_len;
    if ci.fmt_arg_len > 0 && fmt_idx >= 0 && (fmt_idx as u32) < ci.fmt_arg_len {
        let fa = g_tc_fmt_args[(ci.fmt_arg_off + (fmt_idx as u32)) as i64];
        rel_off = fa.off;
        rel_len = fa.len;
    }
    var i: u32 = 0;
    while i < rel_len {
        let ft = g_tc_fmt_tys[(ci.fmttys_off + rel_off + i) as i64];
        let ft_eff = if ft != NO_ID && g_ast_types[ft as i64].kind == TY_REF { g_ast_types[ft as i64].sub } else { ft };
        if tc_type_eq(ft, eff_ty) || tc_type_eq(ft_eff, eff_ty) {
            return g_tc_spec_ids[(ci.fmtspecs_off + rel_off + i) as i64];
        }
        i += 1;
    }
    return NO_ID;
}

// Evaluate one argument bound to custom `format(out, val)` `fsp` into a stack slot.
// Returns (ok, slot, tag): tag 7 = pass &slot as R_X1, tag 8 = load ptr from slot, tag 9 = load scalar from slot.
fn mc_eval_custom_fmt_arg(anid: u32, eff_ty: u32, fsp: u32) -> bool, i64, u8 {
    if fsp == NO_ID || fsp >= g_tc_specs.len { return false, 0, 0; }
    let sp = g_tc_specs[fsp as i64];
    let sf = g_ast_fns[sp.fn_id as i64];
    if sp.params_len != 2 || g_mc_spec_lbl[fsp as i64] == NO_ID { return false, 0, 0; }
    let pty1 = if sp.argtypes_len >= 2 { g_tc_type_ids[(sp.argtypes_off + 1) as i64] }
               else { g_ast_params[(sf.params_off + 1) as i64].type_id };
    if pty1 != NO_ID && g_ast_types[pty1 as i64].kind == TY_REF {
        if mc_is_scalar(eff_ty) {
            let sl = mc_alloc_slot(8, 8);
            mc_eval_scalar(anid, eff_ty);
            mc_store_scalar_at(R_X0, R_X29, sl, eff_ty);
            return true, sl, 7;
        }
        let psl = mc_alloc_slot(8, 8);
        let _ = mc_eval_addr(anid, true);
        mi_st_mem(R_X0, R_X29, psl, 8);
        return true, psl, 8;
    }
    if mc_is_scalar(pty1) {
        let sl = mc_alloc_slot(8, 8);
        mc_eval_scalar(anid, pty1);
        mi_st_mem(R_X0, R_X29, sl, 8);
        return true, sl, 9;
    }
    let sz = mc_type_size(pty1);
    let sl = mc_alloc_slot(sz, mc_type_align(pty1));
    mc_eval_into(anid, pty1, sl);
    return true, sl, 7;
}

// Invoke `fsp(out_hdr_ptr, arg)` with `out_hdr_ptr` already in R_X0 (internal K ABI: V0=out&, V1=val/ptr).
fn mc_call_custom_fmt(fsp: u32, tag: u8, sl: i64) {
    if tag == 7 {
        mi_add_off(R_X1, R_X29, sl);
    } else {
        mi_ld_mem(R_X1, R_X29, sl, 8, false);
    }
    mi_bl_lbl(g_mc_spec_lbl[fsp as i64]);
}

// Emit print of a custom-formatted argument using a temporary stack-allocated `u8[>..]` buffer.
fn mc_emit_print_custom_fmt(fsp: u32, tag: u8, sl: i64) {
    let bsl = mc_alloc_slot(24, 8);
    mi_mov_zero(R_X9);
    mi_st_mem(R_X9, R_X29, bsl, 8);
    mi_st_mem(R_X9, R_X29, bsl + 8, 8);
    mi_st_mem(R_X9, R_X29, bsl + 16, 8);
    mi_add_off(R_X0, R_X29, bsl);
    mc_call_custom_fmt(fsp, tag, sl);
    mi_ld_mem(R_X0, R_X29, bsl, 8, false);
    mi_ld_mem(R_X1, R_X29, bsl + 8, 8, true);
    mi_bl_lbl(g_mc_rt_print_str);
    let skip_free = mi_new_label();
    mi_ld_mem(R_X0, R_X29, bsl, 8, false);
    mi_cbz_lbl(R_X0, skip_free);
    mi_call_c_i3(g_mc_imp_free, 1);
    mi_bind_label(skip_free);
}

// Map stdlib/math.k `k_*` C-wrapper names to standard C99 libm symbols for standalone native linking.
fn mc_canonical_extern_name(nm: const u8[:]) -> const u8[:] {
    if nm == "k_mul_add" { return "fma"; }
    if nm == "k_mul_addf" { return "fmaf"; }
    if nm.len >= 3 && nm[0] == 'k' && nm[1] == '_' {
        let tail = nm[2..];
        if tail == "sqrt" || tail == "sqrtf" || tail == "sin" || tail == "sinf" ||
           tail == "cos" || tail == "cosf" || tail == "tan" || tail == "tanf" ||
           tail == "asin" || tail == "asinf" || tail == "acos" || tail == "acosf" ||
           tail == "atan" || tail == "atanf" || tail == "atan2" || tail == "atan2f" ||
           tail == "exp" || tail == "expf" || tail == "log" || tail == "logf" ||
           tail == "log2" || tail == "log2f" || tail == "log10" || tail == "log10f" ||
           tail == "pow" || tail == "powf" || tail == "hypot" || tail == "hypotf" ||
           tail == "cbrt" || tail == "cbrtf" || tail == "exp2" || tail == "exp2f" ||
           tail == "expm1" || tail == "expm1f" || tail == "log1p" || tail == "log1pf" ||
           tail == "sinh" || tail == "sinhf" || tail == "cosh" || tail == "coshf" ||
           tail == "tanh" || tail == "tanhf" {
            return tail;
        }
    }
    return nm;
}

recursive fn mc_eval_call(call_nid: u32, ret_slot: i64, ret_ty: u32) {
    if g_mc_failed { return; }
    let n = g_ast_nodes[call_nid as i64];
    if n.kind != NK_CALL || n.b == NO_ID || n.b >= g_ast_calls.len {
        mc_fail(n.fileidx, n.line, "internal: invalid call node in native backend");
        return;
    }
    let cd = g_ast_calls[n.b as i64];
    let bi = g_tc_nbi[call_nid as i64];

    // ---- Builtins ----
    if bi != B_NONE {
        let abase = g_mc_call_args.len;
        bce_call_push_argnodes(call_nid, g_mc_call_args);
        let acnt = g_mc_call_args.len - abase;

        if bi == B_PRINT {
            let has_custom_fmt = bce_has_cinfo(call_nid) && g_tc_calls[g_tc_naux[call_nid as i64] as i64].fmtspecs_len > 0;
            if acnt <= 1 && !has_custom_fmt {
                if acnt == 1 { mc_emit_print_arg(g_mc_call_args[abase], has_custom_fmt); }
                mi_bl_lbl(g_mc_rt_print_nl);
                g_mc_call_args.pop_n(acnt);
                return;
            }
            // Evaluate all arguments left-to-right BEFORE writing stdout (matches C backend eval order!)
            let pbase = g_mc_arg_slots.len;
            var ai: i64 = 0;
            while ai < acnt {
                g_mc_arg_slots.push(0);
                g_mc_arg_is_addr.push(0); // kind tag: 1=i64, 2=u64, 3=bool, 4=f64, 5=str_slice(16B), 6=ptr_to_val, 7/8/9=custom fmt
                g_mc_arg_tys.push(NO_ID);
                ai += 1;
            }
            ai = 0;
            while ai < acnt {
                let anid = g_mc_call_args[abase + ai];
                let ty = tc_get_node_ty(anid);
                if ty != NO_ID {
                    let t0 = g_ast_types[ty as i64];
                    let eff_ty = if t0.kind == TY_REF { t0.sub } else { ty };
                    let t = g_ast_types[eff_ty as i64];
                    let fsp = if has_custom_fmt { mc_find_fmtspec(call_nid, ai, eff_ty) } else { NO_ID };
                    if fsp != NO_ID {
                        let ok_cf, csl, ctag = mc_eval_custom_fmt_arg(anid, eff_ty, fsp);
                        if ok_cf {
                            g_mc_arg_slots[pbase + ai] = csl;
                            g_mc_arg_is_addr[pbase + ai] = ctag;
                            g_mc_arg_tys[pbase + ai] = fsp;
                        } else {
                            let an = g_ast_nodes[anid as i64];
                            mc_fail(an.fileidx, an.line, "unsupported custom format() signature for print() in native backend");
                        }
                    } else if t.kind == TY_INT {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = if mc_int_signed(t.storage) { 1 } else { 2 };
                    } else if t.kind == TY_BOOL {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 3;
                    } else if t.kind == TY_FLT {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        if t.storage == FS_F32 { mi_flt_cvt(R_X0, false); }
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 4;
                    } else if (t.kind == TY_SLICE || t.kind == TY_ARRAY) &&
                              g_ast_types[t.sub as i64].kind == TY_INT && g_ast_types[t.sub as i64].storage == IS_U8 {
                        let sl = mc_alloc_slot(16, 8);
                        let base_ty = mc_eval_addr(anid, true);
                        mc_load_view_from_addr(R_X0, base_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        mi_st_mem(R_X1, R_X29, sl + 8, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 5;
                    } else if !has_custom_fmt && mc_can_print_ty(eff_ty, false, 0) {
                        let psl = mc_alloc_slot(8, 8);
                        let base_ty = mc_eval_addr(anid, true);
                        mi_st_mem(R_X0, R_X29, psl, 8);
                        g_mc_arg_slots[pbase + ai] = psl;
                        g_mc_arg_is_addr[pbase + ai] = 6;
                        g_mc_arg_tys[pbase + ai] = base_ty;
                    } else {
                        let an = g_ast_nodes[anid as i64];
                        mc_fail(an.fileidx, an.line, "unsupported argument type for print() in native backend");
                    }
                }
                ai += 1;
            }
            ai = 0;
            while ai < acnt {
                let tag = g_mc_arg_is_addr[pbase + ai];
                let sl = g_mc_arg_slots[pbase + ai];
                if tag == 1 { mi_ld_mem(R_X0, R_X29, sl, 8, false); mi_bl_lbl(g_mc_rt_print_i64); }
                else if tag == 2 { mi_ld_mem(R_X0, R_X29, sl, 8, false); mi_bl_lbl(g_mc_rt_print_u64); }
                else if tag == 3 { mi_ld_mem(R_X0, R_X29, sl, 8, false); mi_bl_lbl(g_mc_rt_print_bool); }
                else if tag == 4 { mi_ld_mem(R_X0, R_X29, sl, 8, false); mi_bl_lbl(g_mc_rt_print_f64); }
                else if tag == 5 {
                    mi_ld_mem(R_X0, R_X29, sl, 8, false);
                    mi_ld_mem(R_X1, R_X29, sl + 8, 8, true);
                    mi_bl_lbl(g_mc_rt_print_str);
                } else if tag == 6 {
                    mc_emit_print_from_ptr(sl, g_mc_arg_tys[pbase + ai], false);
                } else if tag >= 7 && tag <= 9 {
                    mc_emit_print_custom_fmt(g_mc_arg_tys[pbase + ai], tag, sl);
                }
                ai += 1;
            }
            g_mc_arg_slots.pop_n(acnt);
            g_mc_arg_is_addr.pop_n(acnt);
            g_mc_arg_tys.pop_n(acnt);
            mi_bl_lbl(g_mc_rt_print_nl);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_FORMAT {
            let has_custom_fmt = bce_has_cinfo(call_nid) && g_tc_calls[g_tc_naux[call_nid as i64] as i64].fmtspecs_len > 0;
            if acnt < 1 {
                mc_fail(n.fileidx, n.line, "unsupported format() call in native backend");
                g_mc_call_args.pop_n(acnt);
                return;
            }
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            if !mc_is_growable(recv_ty) {
                mc_fail(n.fileidx, n.line, "format() target must be growable u8 array in native backend");
                g_mc_call_args.pop_n(acnt);
                return;
            }
            let hdr_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, hdr_slot, 8);
            let vcnt = acnt - 1;
            let pbase = g_mc_arg_slots.len;
            var ai: i64 = 0;
            while ai < vcnt {
                g_mc_arg_slots.push(0);
                g_mc_arg_is_addr.push(0);
                g_mc_arg_tys.push(NO_ID);
                ai += 1;
            }
            ai = 0;
            while ai < vcnt {
                let anid = g_mc_call_args[abase + 1 + ai];
                let ty = tc_get_node_ty(anid);
                if ty != NO_ID {
                    let t0 = g_ast_types[ty as i64];
                    let eff_ty = if t0.kind == TY_REF { t0.sub } else { ty };
                    let t = g_ast_types[eff_ty as i64];
                    let fsp = if has_custom_fmt { mc_find_fmtspec(call_nid, ai, eff_ty) } else { NO_ID };
                    if fsp != NO_ID {
                        let ok_cf, csl, ctag = mc_eval_custom_fmt_arg(anid, eff_ty, fsp);
                        if ok_cf {
                            g_mc_arg_slots[pbase + ai] = csl;
                            g_mc_arg_is_addr[pbase + ai] = ctag;
                            g_mc_arg_tys[pbase + ai] = fsp;
                        } else {
                            let an = g_ast_nodes[anid as i64];
                            mc_fail(an.fileidx, an.line, "unsupported custom format() signature in native backend");
                        }
                    } else if t.kind == TY_INT {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = if mc_int_signed(t.storage) { 1 } else { 2 };
                    } else if t.kind == TY_BOOL {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 3;
                    } else if t.kind == TY_FLT {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        if t.storage == FS_F32 { mi_flt_cvt(R_X0, false); }
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 4;
                    } else if (t.kind == TY_SLICE || t.kind == TY_ARRAY) &&
                              g_ast_types[t.sub as i64].kind == TY_INT && g_ast_types[t.sub as i64].storage == IS_U8 {
                        let sl = mc_alloc_slot(16, 8);
                        let base_ty = mc_eval_addr(anid, true);
                        mc_load_view_from_addr(R_X0, base_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        mi_st_mem(R_X1, R_X29, sl + 8, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 5;
                    } else {
                        let an = g_ast_nodes[anid as i64];
                        mc_fail(an.fileidx, an.line, "unsupported argument type for format() in native backend");
                    }
                }
                ai += 1;
            }
            ai = 0;
            while ai < vcnt {
                let tag = g_mc_arg_is_addr[pbase + ai];
                let sl = g_mc_arg_slots[pbase + ai];
                if tag >= 1 && tag <= 4 {
                    mi_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                    mi_ld_mem(R_X1, R_X29, sl, 8, false);
                    if tag == 1 { mi_bl_lbl(g_mc_rt_str_i64); }
                    else if tag == 2 { mi_bl_lbl(g_mc_rt_str_u64); }
                    else if tag == 3 { mi_bl_lbl(g_mc_rt_str_bool); }
                    else { mi_bl_lbl(g_mc_rt_str_f64); }
                } else if tag == 5 {
                    mi_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                    mi_ld_mem(R_X1, R_X29, sl, 8, false);
                    mi_ld_mem(R_X2, R_X29, sl + 8, 8, true);
                    mi_bl_lbl(g_mc_rt_str_bytes);
                } else if tag >= 7 && tag <= 9 {
                    mi_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                    mc_call_custom_fmt(g_mc_arg_tys[pbase + ai], tag, sl);
                }
                ai += 1;
            }
            g_mc_arg_slots.pop_n(vcnt);
            g_mc_arg_is_addr.pop_n(vcnt);
            g_mc_arg_tys.pop_n(vcnt);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_STR {
            let has_custom_fmt = bce_has_cinfo(call_nid) && g_tc_calls[g_tc_naux[call_nid as i64] as i64].fmtspecs_len > 0;
            let pbase = g_mc_arg_slots.len;
            var ai: i64 = 0;
            while ai < acnt {
                g_mc_arg_slots.push(0);
                g_mc_arg_is_addr.push(0);
                g_mc_arg_tys.push(NO_ID);
                ai += 1;
            }
            ai = 0;
            while ai < acnt {
                let anid = g_mc_call_args[abase + ai];
                let ty = tc_get_node_ty(anid);
                if ty != NO_ID {
                    let t0 = g_ast_types[ty as i64];
                    let eff_ty = if t0.kind == TY_REF { t0.sub } else { ty };
                    let t = g_ast_types[eff_ty as i64];
                    let fsp = if has_custom_fmt { mc_find_fmtspec(call_nid, ai, eff_ty) } else { NO_ID };
                    if fsp != NO_ID {
                        let ok_cf, csl, ctag = mc_eval_custom_fmt_arg(anid, eff_ty, fsp);
                        if ok_cf {
                            g_mc_arg_slots[pbase + ai] = csl;
                            g_mc_arg_is_addr[pbase + ai] = ctag;
                            g_mc_arg_tys[pbase + ai] = fsp;
                        } else {
                            let an = g_ast_nodes[anid as i64];
                            mc_fail(an.fileidx, an.line, "unsupported custom format() signature for str() in native backend");
                        }
                    } else if t.kind == TY_INT {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = if mc_int_signed(t.storage) { 1 } else { 2 };
                    } else if t.kind == TY_BOOL {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 3;
                    } else if t.kind == TY_FLT {
                        let sl = mc_alloc_slot(8, 8);
                        mc_eval_scalar(anid, eff_ty);
                        if t.storage == FS_F32 { mi_flt_cvt(R_X0, false); }
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 4;
                    } else if (t.kind == TY_SLICE || t.kind == TY_ARRAY) &&
                              g_ast_types[t.sub as i64].kind == TY_INT && g_ast_types[t.sub as i64].storage == IS_U8 {
                        let sl = mc_alloc_slot(16, 8);
                        let base_ty = mc_eval_addr(anid, true);
                        mc_load_view_from_addr(R_X0, base_ty);
                        mi_st_mem(R_X0, R_X29, sl, 8);
                        mi_st_mem(R_X1, R_X29, sl + 8, 8);
                        g_mc_arg_slots[pbase + ai] = sl;
                        g_mc_arg_is_addr[pbase + ai] = 5;
                    } else {
                        let an = g_ast_nodes[anid as i64];
                        mc_fail(an.fileidx, an.line, "unsupported argument type for str() in native backend");
                    }
                }
                ai += 1;
            }
            if ret_slot != 0 {
                mi_mov_zero(R_X9);
                mi_st_mem(R_X9, R_X29, ret_slot, 8);
                mi_st_mem(R_X9, R_X29, ret_slot + 8, 8);
                mi_st_mem(R_X9, R_X29, ret_slot + 16, 8);
                ai = 0;
                while ai < acnt {
                    let tag = g_mc_arg_is_addr[pbase + ai];
                    let sl = g_mc_arg_slots[pbase + ai];
                    if tag >= 1 && tag <= 4 {
                        mi_add_off(R_X0, R_X29, ret_slot);
                        mi_ld_mem(R_X1, R_X29, sl, 8, false);
                        if tag == 1 { mi_bl_lbl(g_mc_rt_str_i64); }
                        else if tag == 2 { mi_bl_lbl(g_mc_rt_str_u64); }
                        else if tag == 3 { mi_bl_lbl(g_mc_rt_str_bool); }
                        else { mi_bl_lbl(g_mc_rt_str_f64); }
                    } else if tag == 5 {
                        mi_add_off(R_X0, R_X29, ret_slot);
                        mi_ld_mem(R_X1, R_X29, sl, 8, false);
                        mi_ld_mem(R_X2, R_X29, sl + 8, 8, true);
                        mi_bl_lbl(g_mc_rt_str_bytes);
                    } else if tag >= 7 && tag <= 9 {
                        mi_add_off(R_X0, R_X29, ret_slot);
                        mc_call_custom_fmt(g_mc_arg_tys[pbase + ai], tag, sl);
                    }
                    ai += 1;
                }
            }
            g_mc_arg_slots.pop_n(acnt);
            g_mc_arg_is_addr.pop_n(acnt);
            g_mc_arg_tys.pop_n(acnt);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_PROVE || bi == B_ENSURE {
            g_mc_call_args.pop_n(acnt);
            return; // Compile-time only BCE check; zero machine instructions.
        }
        if bi == B_REQUIRE && call_nid < g_bce_nobc.len && g_bce_nobc[call_nid as i64] != 0 {
            g_mc_call_args.pop_n(acnt);
            return; // Statically proved precondition; zero machine instructions.
        }
        if bi == B_ASSERT || bi == B_REQUIRE {
            let cond_nid = g_mc_call_args[abase];
            mc_eval_scalar(cond_nid, tc_get_node_ty(cond_nid));
            let ok_l = mi_new_label();
            mi_cbnz_lbl(R_X0, ok_l);
            mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_asrt);
            mi_mov_i64(R_X1, 16);
            mi_bl_lbl(g_mc_rt_abort);
            mi_bind_label(ok_l);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_ABORT {
            let msg_nid = g_mc_call_args[abase];
            let mty = mc_eval_addr(msg_nid, true);
            mc_load_view_from_addr(R_X0, mty);
            mi_bl_lbl(g_mc_rt_abort);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_EXIT {
            let c_nid = g_mc_call_args[abase];
            mc_eval_scalar(c_nid, tc_get_node_ty(c_nid));
            mi_call_c_i3(g_mc_imp_exit, 1);
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_FILE {
            let p = if n.fileidx >= 0 && n.fileidx < g_prog_files.len {
                ast_str(g_prog_files[n.fileidx as i64].path)
            } else { "" };
            let ro = mc_rodata_add(p);
            mi_lea_rel(R_X0, REL_RODATA, ro);
            mi_mov_i64(R_X1, p.len);
            if ret_ty != NO_ID {
                mi_st_mem(R_X0, R_X29, ret_slot, 8);
                mi_st_mem(R_X1, R_X29, ret_slot + 8, 8);
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_LINE {
            mi_mov_i64(R_X0, n.line);
            if ret_ty != NO_ID { mi_st_mem(R_X0, R_X29, ret_slot, 8); }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_COPY {
            let src_nid = g_mc_call_args[abase];
            if ret_ty != NO_ID && mc_is_growable(ret_ty) {
                // Deep copy growable array into a fresh heap allocation (never alias backing buffer!)
                let elem_ty = g_ast_types[ret_ty as i64].sub;
                let esz = mc_type_size(elem_ty);
                let src_ty = mc_eval_addr(src_nid, true);
                mc_load_view_from_addr(R_X0, src_ty);
                let sp_s = mc_alloc_slot(8, 8);
                let sn_s = mc_alloc_slot(8, 8);
                mi_st_mem(R_X0, R_X29, sp_s, 8);
                mi_st_mem(R_X1, R_X29, sn_s, 8);
                mi_add_off(R_X0, R_X29, ret_slot);
                mc_emit_zero(R_X0, 24);
                mi_ld_mem(R_X2, R_X29, sn_s, 8, true);
                let skip_c = mi_new_label();
                mi_cbz_lbl(R_X2, skip_c);
                mi_add_off(R_X0, R_X29, ret_slot);
                mi_mov_i64(R_X1, esz);
                mi_bl_lbl(g_mc_rt_vec_ensure);
                mi_ld_mem(R_X2, R_X29, sn_s, 8, true);
                mi_st_mem(R_X2, R_X29, ret_slot + 8, 8);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X2, R_X2, R_X3);
                mi_ld_mem(R_X0, R_X29, ret_slot, 8, false);
                mi_ld_mem(R_X1, R_X29, sp_s, 8, false);
                mi_call_c_i3(g_mc_imp_memcpy, 3);
                mi_bind_label(skip_c);
            } else if ret_ty != NO_ID {
                mc_eval_into(src_nid, ret_ty, ret_slot);
            } else {
                mc_eval_scalar(src_nid, tc_get_node_ty(call_nid));
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_DEFAULT {
            let dty = tc_get_node_ty(call_nid);
            if mc_is_scalar(dty) {
                mi_mov_i64(R_X0, 0);
                if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, dty); }
            } else if ret_ty != NO_ID {
                mi_add_off(R_X0, R_X29, ret_slot);
                mc_emit_zero(R_X0, mc_type_size(dty));
                if dty != NO_ID && g_ast_types[dty as i64].kind == TY_STRUCT {
                    let si = mc_find_sinst(dty);
                    if si != NO_ID {
                        let st = g_ast_structs[g_tc_sinsts[si as i64].st_id as i64];
                        var fi: u32 = 0;
                        while fi < st.fields_len {
                            let f = g_ast_fields[(st.fields_off + fi) as i64];
                            if !f.is_pad && f.default_val != NO_ID {
                                let foff, ft = mc_field_offset(dty, fi as i32);
                                mc_eval_into(f.default_val, ft, ret_slot + foff);
                            }
                            fi += 1;
                        }
                    }
                }
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_LEN || bi == B_CAP {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            if bi == B_CAP && g_ast_types[recv_ty as i64].kind == TY_ARRAY {
                if mc_is_growable(recv_ty) {
                    mi_ld_mem(R_X0, R_X0, 16, 8, true);
                } else {
                    mi_mov_i64(R_X0, mc_arr_count(recv_ty));
                }
            } else {
                mc_load_view_from_addr(R_X0, recv_ty);
                mi_mov(R_X0, R_X1);
            }
            if ret_ty != NO_ID { mi_st_mem(R_X0, R_X29, ret_slot, 8); }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_PUSH {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let hdr_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, hdr_slot, 8);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            let val_slot = mc_alloc_slot(esz, mc_type_align(elem_ty));
            mc_eval_into(g_mc_call_args[abase + 1], elem_ty, val_slot);
            if mc_is_growable(recv_ty) {
                mi_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X2, R_X0, 8, 8, true); // len
                mi_add_imm(R_X2, R_X2, 1);         // len + 1
                mi_mov_i64(R_X1, esz);
                mi_bl_lbl(g_mc_rt_vec_ensure);
                mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X0, R_X9, 0, 8, false); // ptr
                mi_ld_mem(R_X1, R_X9, 8, 8, true);  // old len
                mi_add_imm(R_X2, R_X1, 1);
                mi_st_mem(R_X2, R_X9, 8, 8);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X1, R_X1, R_X3);
                mi_add_reg(R_X0, R_X0, R_X1); // &ptr[old_len]
                let res_ptr_slot = mc_alloc_slot(8, 8);
                mi_st_mem(R_X0, R_X29, res_ptr_slot, 8);
                mi_add_off(R_X1, R_X29, val_slot);
                mc_emit_memcpy(R_X0, R_X1, esz);
                mi_ld_mem(R_X0, R_X29, res_ptr_slot, 8, false);
                if ret_ty != NO_ID { mi_st_mem(R_X0, R_X29, ret_slot, 8); }
            } else if g_ast_types[recv_ty as i64].kind == TY_ARRAY && g_ast_types[recv_ty as i64].akind == AK_LIMITED {
                let cap = mc_arr_count(recv_ty);
                let len_off = mc_align_up(cap * esz, 8);
                let nobc = call_nid < g_bce_nobc.len && g_bce_nobc[call_nid as i64] != 0;
                mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X1, R_X9, len_off, 8, true); // old len
                if !nobc {
                    let ok_p = mi_new_label();
                    mi_cmp_imm(R_X1, cap);
                    mi_bcond_lbl(CC_LT, ok_p);
                    mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                    mi_mov_i64(R_X1, 19);
                    mi_bl_lbl(g_mc_rt_abort);
                    mi_bind_label(ok_p);
                }
                mi_add_imm(R_X2, R_X1, 1);
                mi_st_mem(R_X2, R_X9, len_off, 8);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X1, R_X1, R_X3);
                mi_add_reg(R_X0, R_X9, R_X1);
                let res_ptr_slot = mc_alloc_slot(8, 8);
                mi_st_mem(R_X0, R_X29, res_ptr_slot, 8);
                mi_add_off(R_X1, R_X29, val_slot);
                mc_emit_memcpy(R_X0, R_X1, esz);
                mi_ld_mem(R_X0, R_X29, res_ptr_slot, 8, false);
                if ret_ty != NO_ID { mi_st_mem(R_X0, R_X29, ret_slot, 8); }
            } else {
                mc_fail(n.fileidx, n.line, "push() target not supported in native backend");
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_APPEND {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let hdr_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, hdr_slot, 8);
            let src_ty = mc_eval_addr(g_mc_call_args[abase + 1], true);
            mc_load_view_from_addr(R_X0, src_ty);
            let sp_slot = mc_alloc_slot(8, 8);
            let sn_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, sp_slot, 8);
            mi_st_mem(R_X1, R_X29, sn_slot, 8);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            if mc_is_growable(recv_ty) {
                let skip_l = mi_new_label();
                mi_cbz_lbl(R_X1, skip_l);
                let old_ptr_slot = mc_alloc_slot(8, 8);
                let old_end_slot = mc_alloc_slot(8, 8);
                mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X10, R_X9, 0, 8, false);
                mi_ld_mem(R_X11, R_X9, 8, 8, true);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X11, R_X11, R_X3);
                mi_add_reg(R_X11, R_X10, R_X11);
                mi_st_mem(R_X10, R_X29, old_ptr_slot, 8);
                mi_st_mem(R_X11, R_X29, old_end_slot, 8);
                mi_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X2, R_X0, 8, 8, true);
                mi_add_reg(R_X2, R_X2, R_X1); // len + sn
                mi_mov_i64(R_X1, esz);
                mi_bl_lbl(g_mc_rt_vec_ensure);
                mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X0, R_X9, 0, 8, false);
                mi_ld_mem(R_X1, R_X29, sp_slot, 8, false);
                mi_ld_mem(R_X2, R_X29, old_ptr_slot, 8, false);
                mi_ld_mem(R_X3, R_X29, old_end_slot, 8, false);
                let no_rebase = mi_new_label();
                mi_cmp_reg(R_X1, R_X2);
                mi_bcond_lbl(CC_LO, no_rebase);
                mi_cmp_reg(R_X1, R_X3);
                mi_bcond_lbl(CC_HS, no_rebase);
                mi_sub_reg(R_X1, R_X1, R_X2);
                mi_add_reg(R_X1, R_X0, R_X1);
                mi_st_mem(R_X1, R_X29, sp_slot, 8);
                mi_bind_label(no_rebase);
                mi_ld_mem(R_X10, R_X9, 8, 8, true);
                mi_ld_mem(R_X11, R_X29, sn_slot, 8, true);
                mi_add_reg(R_X2, R_X10, R_X11);
                mi_st_mem(R_X2, R_X9, 8, 8);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X10, R_X10, R_X3);
                mi_add_reg(R_X0, R_X0, R_X10);
                mi_ld_mem(R_X1, R_X29, sp_slot, 8, false);
                mi_mul(R_X2, R_X11, R_X3);
                mi_call_c_i3(g_mc_imp_memcpy, 3);
                mi_bind_label(skip_l);
            } else if g_ast_types[recv_ty as i64].kind == TY_ARRAY && g_ast_types[recv_ty as i64].akind == AK_LIMITED {
                let cap = mc_arr_count(recv_ty);
                let len_off = mc_align_up(cap * esz, 8);
                let skip_l = mi_new_label();
                mi_cbz_lbl(R_X1, skip_l);
                mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X10, R_X9, len_off, 8, true); // old len
                mi_add_reg(R_X2, R_X10, R_X1);            // new len
                let ok_a = mi_new_label();
                mi_cmp_imm(R_X2, cap);
                mi_bcond_lbl(CC_LE, ok_a);
                mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                mi_mov_i64(R_X1, 19);
                mi_bl_lbl(g_mc_rt_abort);
                mi_bind_label(ok_a);
                mi_st_mem(R_X2, R_X9, len_off, 8);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X10, R_X10, R_X3);
                mi_add_reg(R_X0, R_X9, R_X10);
                mi_ld_mem(R_X1, R_X29, sp_slot, 8, false);
                mi_ld_mem(R_X2, R_X29, sn_slot, 8, true);
                mi_mul(R_X2, R_X2, R_X3);
                mi_call_c_i3(g_mc_imp_memmove, 3);
                mi_bind_label(skip_l);
            } else {
                mc_fail(n.fileidx, n.line, "append() target not supported in native backend");
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_CLEAR {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            if mc_is_growable(recv_ty) {
                mi_st_mem(R_XZR, R_X0, 8, 8);
            } else if g_ast_types[recv_ty as i64].kind == TY_ARRAY && g_ast_types[recv_ty as i64].akind == AK_LIMITED {
                let len_off = mc_align_up(mc_arr_count(recv_ty) * mc_type_size(g_ast_types[recv_ty as i64].sub), 8);
                mi_st_mem(R_XZR, R_X0, len_off, 8);
            } else {
                mc_fail(n.fileidx, n.line, "clear() target not supported in native backend");
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_POP {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            if mc_is_growable(recv_ty) {
                mi_ld_mem(R_X1, R_X0, 8, 8, true);
                let ok_p = mi_new_label();
                mi_cmp_imm(R_X1, 0);
                mi_bcond_lbl(CC_GT, ok_p);
                mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                mi_mov_i64(R_X1, 19);
                mi_bl_lbl(g_mc_rt_abort);
                mi_bind_label(ok_p);
                mi_sub_imm(R_X1, R_X1, 1);
                mi_st_mem(R_X1, R_X0, 8, 8);
                mi_ld_mem(R_X2, R_X0, 0, 8, false);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X1, R_X1, R_X3);
                mi_add_reg(R_X1, R_X2, R_X1);
                if mc_is_scalar(elem_ty) {
                    mc_load_scalar_at(R_X0, R_X1, 0, elem_ty);
                    if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, elem_ty); }
                } else if ret_ty != NO_ID {
                    mi_add_off(R_X0, R_X29, ret_slot);
                    mc_emit_memcpy(R_X0, R_X1, esz);
                }
            } else if g_ast_types[recv_ty as i64].kind == TY_ARRAY && g_ast_types[recv_ty as i64].akind == AK_LIMITED {
                let len_off = mc_align_up(mc_arr_count(recv_ty) * esz, 8);
                mi_ld_mem(R_X1, R_X0, len_off, 8, true);
                let ok_p = mi_new_label();
                mi_cmp_imm(R_X1, 0);
                mi_bcond_lbl(CC_GT, ok_p);
                mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                mi_mov_i64(R_X1, 19);
                mi_bl_lbl(g_mc_rt_abort);
                mi_bind_label(ok_p);
                mi_sub_imm(R_X1, R_X1, 1);
                mi_st_mem(R_X1, R_X0, len_off, 8);
                mi_mov_i64(R_X3, esz);
                mi_mul(R_X1, R_X1, R_X3);
                mi_add_reg(R_X1, R_X0, R_X1);
                if mc_is_scalar(elem_ty) {
                    mc_load_scalar_at(R_X0, R_X1, 0, elem_ty);
                    if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, elem_ty); }
                } else if ret_ty != NO_ID {
                    mi_add_off(R_X0, R_X29, ret_slot);
                    mc_emit_memcpy(R_X0, R_X1, esz);
                }
            } else {
                mc_fail(n.fileidx, n.line, "pop() target not supported in native backend");
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_POP_N {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let hdr_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, hdr_slot, 8);
            let cnt_nid = g_mc_call_args[abase + 1];
            mc_eval_scalar(cnt_nid, tc_get_node_ty(cnt_nid));
            let cnt_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, cnt_slot, 8);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            let len_off: i64 = if mc_is_growable(recv_ty) { 8 }
                               else if g_ast_types[recv_ty as i64].kind == TY_ARRAY && g_ast_types[recv_ty as i64].akind == AK_LIMITED {
                mc_align_up(mc_arr_count(recv_ty) * esz, 8)
            } else { -1 };
            if len_off < 0 {
                mc_fail(n.fileidx, n.line, "pop_n() target not supported in native backend");
            } else {
                mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X1, R_X9, len_off, 8, true);
                mi_ld_mem(R_X2, R_X29, cnt_slot, 8, true);
                let bad_p = mi_new_label();
                let ok_p = mi_new_label();
                mi_cmp_imm(R_X2, 0);
                mi_bcond_lbl(CC_LT, bad_p);
                mi_cmp_reg(R_X2, R_X1);
                mi_bcond_lbl(CC_LE, ok_p);
                mi_bind_label(bad_p);
                mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                mi_mov_i64(R_X1, 19);
                mi_bl_lbl(g_mc_rt_abort);
                mi_bind_label(ok_p);
                mi_sub_reg(R_X1, R_X1, R_X2);
                mi_st_mem(R_X1, R_X9, len_off, 8);
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_RESIZE {
            let recv_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let hdr_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, hdr_slot, 8);
            let nlen_nid = g_mc_call_args[abase + 1];
            mc_eval_scalar(nlen_nid, tc_get_node_ty(nlen_nid));
            let nlen_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, nlen_slot, 8);
            let elem_ty = g_ast_types[recv_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            let has_fill = acnt >= 3;
            let fill_slot = if has_fill { mc_alloc_slot(esz, mc_type_align(elem_ty)) } else { 0 };
            if has_fill {
                mc_eval_into(g_mc_call_args[abase + 2], elem_ty, fill_slot);
            }
            let is_grow = mc_is_growable(recv_ty);
            let is_lim = g_ast_types[recv_ty as i64].kind == TY_ARRAY && g_ast_types[recv_ty as i64].akind == AK_LIMITED;
            if !is_grow && !is_lim {
                mc_fail(n.fileidx, n.line, "resize() target not supported in native backend");
            } else {
                // Negative length check
                let nonneg_l = mi_new_label();
                mi_ld_mem(R_X1, R_X29, nlen_slot, 8, true);
                mi_cmp_imm(R_X1, 0);
                mi_bcond_lbl(CC_GE, nonneg_l);
                mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                mi_mov_i64(R_X1, 19);
                mi_bl_lbl(g_mc_rt_abort);
                mi_bind_label(nonneg_l);

                let len_off: i64 = if is_grow { 8 } else { mc_align_up(mc_arr_count(recv_ty) * esz, 8) };
                if is_lim {
                    let cap = mc_arr_count(recv_ty);
                    let cap_ok = mi_new_label();
                    mi_ld_mem(R_X1, R_X29, nlen_slot, 8, true);
                    mi_cmp_imm(R_X1, cap);
                    mi_bcond_lbl(CC_LE, cap_ok);
                    mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                    mi_mov_i64(R_X1, 19);
                    mi_bl_lbl(g_mc_rt_abort);
                    mi_bind_label(cap_ok);
                }

                let old_slot = mc_alloc_slot(8, 8);
                mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                mi_ld_mem(R_X10, R_X9, len_off, 8, true);
                mi_st_mem(R_X10, R_X29, old_slot, 8);

                let done_l = mi_new_label();
                let grow_l = mi_new_label();
                mi_ld_mem(R_X11, R_X29, nlen_slot, 8, true);
                mi_cmp_reg(R_X11, R_X10);
                mi_bcond_lbl(CC_GT, grow_l);
                // Shrink or unchanged: update length and finish
                mi_st_mem(R_X11, R_X9, len_off, 8);
                mi_b_lbl(done_l);

                // Grow: require fill value, ensure capacity, update length, fill [old_len..new_len)
                mi_bind_label(grow_l);
                if !has_fill {
                    mi_lea_rel(R_X0, REL_RODATA, g_mc_ro_err_oob);
                    mi_mov_i64(R_X1, 19);
                    mi_bl_lbl(g_mc_rt_abort);
                } else {
                    if is_grow {
                        mi_ld_mem(R_X0, R_X29, hdr_slot, 8, false);
                        mi_mov_i64(R_X1, esz);
                        mi_ld_mem(R_X2, R_X29, nlen_slot, 8, true);
                        mi_bl_lbl(g_mc_rt_vec_ensure);
                    }
                    mi_ld_mem(R_X9, R_X29, hdr_slot, 8, false);
                    mi_ld_mem(R_X11, R_X29, nlen_slot, 8, true);
                    mi_st_mem(R_X11, R_X9, len_off, 8);
                    let base_slot = mc_alloc_slot(8, 8);
                    if is_grow {
                        mi_ld_mem(R_X10, R_X9, 0, 8, false);
                        mi_st_mem(R_X10, R_X29, base_slot, 8);
                    } else {
                        mi_st_mem(R_X9, R_X29, base_slot, 8);
                    }
                    let idx_slot = mc_alloc_slot(8, 8);
                    mi_ld_mem(R_X10, R_X29, old_slot, 8, true);
                    mi_st_mem(R_X10, R_X29, idx_slot, 8);
                    let fl_l = mi_new_label();
                    mi_bind_label(fl_l);
                    mi_ld_mem(R_X9, R_X29, idx_slot, 8, true);
                    mi_ld_mem(R_X10, R_X29, nlen_slot, 8, true);
                    mi_cmp_reg(R_X9, R_X10);
                    mi_bcond_lbl(CC_GE, done_l);
                    mi_mov_i64(R_X11, esz);
                    mi_mul(R_X11, R_X9, R_X11);
                    mi_ld_mem(R_X0, R_X29, base_slot, 8, false);
                    mi_add_reg(R_X0, R_X0, R_X11);
                    if mc_is_scalar(elem_ty) {
                        mc_load_scalar_at(R_X1, R_X29, fill_slot, elem_ty);
                        mc_store_scalar_at(R_X1, R_X0, 0, elem_ty);
                    } else {
                        mi_add_off(R_X1, R_X29, fill_slot);
                        mc_emit_memcpy(R_X0, R_X1, esz);
                    }
                    mi_ld_mem(R_X9, R_X29, idx_slot, 8, true);
                    mi_add_imm(R_X9, R_X9, 1);
                    mi_st_mem(R_X9, R_X29, idx_slot, 8);
                    mi_b_lbl(fl_l);
                }
                mi_bind_label(done_l);
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_INDEX_OF && acnt >= 2 {
            let base_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let elem_ty = g_ast_types[base_ty as i64].sub;
            let esz = mc_type_size(elem_ty);
            mc_load_view_from_addr(R_X0, base_ty);
            let bp_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, bp_slot, 8);
            let _ = mc_eval_addr(g_mc_call_args[abase + 1], true);
            if esz == 0 {
                mi_mov_zero(R_X0);
            } else {
                mi_ld_mem(R_X1, R_X29, bp_slot, 8, false);
                mi_sub_reg(R_X0, R_X0, R_X1);
                mi_mov_i64(R_X1, esz);
                mc_emit_divmod(false, true, R_X0, R_X0, R_X1);
            }
            if ret_ty != NO_ID && ret_slot != 0 { mc_store_scalar_at(R_X0, R_X29, ret_slot, ret_ty); }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        if bi == B_BYTES_OF && acnt >= 1 {
            let base_ty = mc_eval_addr(g_mc_call_args[abase], true);
            let bt = g_ast_types[base_ty as i64];
            if bt.kind == TY_ARRAY || bt.kind == TY_SLICE {
                let esz = mc_type_size(bt.sub);
                mc_load_view_from_addr(R_X0, base_ty);
                if esz != 1 {
                    mi_mov_i64(R_X2, esz);
                    mi_mul(R_X1, R_X1, R_X2);
                }
            } else {
                mi_mov_i64(R_X1, mc_type_size(base_ty));
            }
            if ret_slot != 0 {
                mi_st_mem(R_X0, R_X29, ret_slot, 8);
                mi_st_mem(R_X1, R_X29, ret_slot + 8, 8);
            }
            g_mc_call_args.pop_n(acnt);
            return;
        }
        g_mc_call_args.pop_n(acnt);
        mc_fail(n.fileidx, n.line, "unsupported builtin in native backend");
        return;
    }

    // ---- Regular / Generic / Extern / Function-Value / Dispatch Calls ----
    let has_ci = bce_has_cinfo(call_nid);
    if has_ci {
        let ci = g_tc_calls[g_tc_naux[call_nid as i64] as i64];
        // Specialized function-value / block-parameter inline body (`F(...)`, `each_split`, `heap_push`, etc.)
        if ci.fv_body != NO_ID && (ci.flags & CF_TASK_SCOPE) == 0 {
            var pi_fv: u32 = 0;
            while pi_fv < ci.fv_params_len {
                let pv = g_tc_var_ids[(ci.fv_params_off + pi_fv) as i64];
                if pv != NO_ID && pv < g_tc_vars.len {
                    let pty = g_tc_vars[pv as i64].type_id;
                    if pty != NO_ID && g_ast_types[pty as i64].kind != TY_FN {
                        let pslot = mc_ensure_local_slot(pv);
                        let init_n = if pi_fv < cd.args_len { g_ast_node_ids[(cd.args_off + pi_fv) as i64] } else { NO_ID };
                        if init_n != NO_ID {
                            if g_ast_types[pty as i64].kind == TY_REF {
                                let _ = mc_eval_addr(init_n, false);
                                mi_st_mem(R_X0, R_X29, pslot, 8);
                            } else {
                                mc_eval_into(init_n, pty, pslot);
                            }
                        } else {
                            mi_add_off(R_X0, R_X29, pslot);
                            mc_emit_zero(R_X0, mc_type_size(pty));
                        }
                    }
                }
                pi_fv += 1;
            }
            let fvb = ci.fv_body;
            let fvt = tc_get_node_ty(fvb);
            if mc_is_void(fvt) || mc_is_void(ret_ty) {
                mc_eval_into(fvb, NO_ID, 0);
            } else if mc_is_scalar(ret_ty) && ret_slot == 0 {
                let tmp_r = mc_alloc_slot(8, 8);
                mc_eval_into(fvb, ret_ty, tmp_r);
                mc_load_scalar_at(R_X0, R_X29, tmp_r, ret_ty);
            } else {
                mc_eval_into(fvb, ret_ty, ret_slot);
            }
            return;
        }
        // Enum multi-dispatch (`fn area(Circle)`, `fn area(Rect)`, `fn area(Shape)` called on `Shape`)
        if ci.dispatch_len > 0 {
            let sp0_id = g_tc_spec_ids[ci.dispatch_off as i64];
            let sp0 = g_tc_specs[sp0_id as i64];
            let sf0 = g_ast_fns[sp0.fn_id as i64];
            let pos = ci.dispatch_arg;
            let abase_d = g_mc_call_args.len;
            bce_call_push_argnodes(call_nid, g_mc_call_args);
            let acnt_d = g_mc_call_args.len - abase_d;
            let nparams_d = sp0.params_len;
            let sbase_d = g_mc_arg_slots.len;
            var pi_d: u32 = 0;
            while pi_d < nparams_d {
                g_mc_arg_slots.push(0);
                g_mc_arg_is_addr.push(0);
                pi_d += 1;
            }
            let disp_ptr_slot = mc_alloc_slot(8, 8);
            pi_d = 0;
            while pi_d < nparams_d {
                let a_nid = if pi_d < acnt_d { g_mc_call_args[abase_d + pi_d] }
                            else { g_ast_params[(sf0.params_off + pi_d) as i64].default_val };
                if (pi_d as i32) == pos {
                    let _ = mc_eval_addr(a_nid, true);
                    mi_st_mem(R_X0, R_X29, disp_ptr_slot, 8);
                } else {
                    let pty = if pi_d < sp0.argtypes_len { g_tc_type_ids[(sp0.argtypes_off + pi_d) as i64] }
                              else { g_ast_params[(sf0.params_off + pi_d) as i64].type_id };
                    if mc_is_scalar(pty) {
                        let sl = mc_alloc_slot(8, 8);
                        g_mc_arg_slots[sbase_d + pi_d] = sl;
                        g_mc_arg_is_addr[sbase_d + pi_d] = 0;
                        if a_nid != NO_ID { mc_eval_scalar(a_nid, pty); } else { mi_mov_i64(R_X0, 0); }
                        mi_st_mem(R_X0, R_X29, sl, 8);
                    } else {
                        let sz = mc_type_size(pty);
                        let sl = mc_alloc_slot(sz, mc_type_align(pty));
                        g_mc_arg_slots[sbase_d + pi_d] = sl;
                        g_mc_arg_is_addr[sbase_d + pi_d] = 1;
                        if a_nid != NO_ID { mc_eval_into(a_nid, pty, sl); }
                        else { mi_add_off(R_X0, R_X29, sl); mc_emit_zero(R_X0, sz); }
                    }
                }
                pi_d += 1;
            }
            g_mc_call_args.pop_n(acnt_d);
            let max_reg_d = mi_max_reg_args();
            let done_d = mi_new_label();
            let tag_slot = mc_alloc_slot(8, 8);
            mi_ld_mem(R_X9, R_X29, disp_ptr_slot, 8, false);
            mi_ld_mem(R_X9, R_X9, 0, 4, false);
            mi_st_mem(R_X9, R_X29, tag_slot, 8);
            var vi_d: u32 = 0;
            while vi_d < ci.dispatch_len {
                let sp_i = g_tc_spec_ids[(ci.dispatch_off + vi_d) as i64];
                let s_i = g_tc_specs[sp_i as i64];
                let lbl_i = g_mc_spec_lbl[sp_i as i64];
                if lbl_i == NO_ID {
                    g_mc_arg_slots.pop_n(nparams_d as i64);
                    g_mc_arg_is_addr.pop_n(nparams_d as i64);
                    mc_fail(n.fileidx, n.line, "internal: dispatch callee missing native label");
                    return;
                }
                let next_d = mi_new_label();
                mi_ld_mem(R_X9, R_X29, tag_slot, 8, false);
                mi_cmp_imm(R_X9, vi_d);
                mi_bcond_lbl(CC_NE, next_d);
                let pty_pos = if (pos as u32) < s_i.argtypes_len {
                    g_tc_type_ids[(s_i.argtypes_off + (pos as u32)) as i64]
                } else { NO_ID };
                let pos_inner = if pty_pos != NO_ID && g_ast_types[pty_pos as i64].kind == TY_REF {
                    g_ast_types[pty_pos as i64].sub
                } else { pty_pos };
                let pos_off: i64 = if pos_inner != NO_ID && g_ast_types[pos_inner as i64].kind == TY_VARIANT { 8 } else { 0 };
                let needs_sret_i = s_i.rets_len > 1 || (s_i.rets_len == 1 && !mc_is_scalar(g_tc_type_ids[s_i.rets_off as i64]));
                let n_stk_d: i64 = if s_i.params_len > max_reg_d { s_i.params_len - max_reg_d } else { 0 };
                let stk_b_d: i64 = if n_stk_d > 0 { mc_align_up(n_stk_d * 8, 16) } else { 0 };
                if stk_b_d > 0 {
                    mi_sub_imm(R_SP, R_SP, stk_b_d);
                    pi_d = max_reg_d;
                    while pi_d < s_i.params_len {
                        if (pi_d as i32) == pos {
                            mi_ld_mem(R_X0, R_X29, disp_ptr_slot, 8, false);
                            if pos_off > 0 { mi_add_off(R_X0, R_X0, pos_off); }
                        } else if g_mc_arg_is_addr[sbase_d + pi_d] != 0 {
                            mi_add_off(R_X0, R_X29, g_mc_arg_slots[sbase_d + pi_d]);
                        } else {
                            mi_ld_mem(R_X0, R_X29, g_mc_arg_slots[sbase_d + pi_d], 8, false);
                        }
                        mi_st_mem(R_X0, R_SP, ((pi_d - max_reg_d) as i64) * 8, 8);
                        pi_d += 1;
                    }
                }
                let reg_c_d = if s_i.params_len < max_reg_d { s_i.params_len } else { max_reg_d };
                pi_d = 0;
                while pi_d < reg_c_d {
                    if (pi_d as i32) == pos {
                        mi_ld_mem(pi_d, R_X29, disp_ptr_slot, 8, false);
                        if pos_off > 0 { mi_add_off(pi_d, pi_d, pos_off); }
                    } else if g_mc_arg_is_addr[sbase_d + pi_d] != 0 {
                        mi_add_off(pi_d, R_X29, g_mc_arg_slots[sbase_d + pi_d]);
                    } else {
                        mi_ld_mem(pi_d, R_X29, g_mc_arg_slots[sbase_d + pi_d], 8, false);
                    }
                    pi_d += 1;
                }
                if needs_sret_i {
                    if ret_ty != NO_ID && ret_slot != 0 {
                        mi_add_off(R_X8, R_X29, ret_slot);
                    } else {
                        var tot_d: i64 = 0;
                        var ri_d:  u32 = 0;
                        while ri_d < s_i.rets_len {
                            let rti = g_tc_type_ids[(s_i.rets_off + ri_d) as i64];
                            tot_d = mc_align_up(tot_d, mc_type_align(rti)) + mc_type_size(rti);
                            ri_d += 1;
                        }
                        let tmp_rd = mc_alloc_slot(tot_d, 8);
                        mi_add_off(R_X8, R_X29, tmp_rd);
                    }
                }
                mi_bl_lbl(lbl_i);
                if stk_b_d > 0 { mi_add_imm(R_SP, R_SP, stk_b_d); }
                if !needs_sret_i && s_i.rets_len == 1 && ret_ty != NO_ID && ret_slot != 0 {
                    mc_store_scalar_at(R_X0, R_X29, ret_slot, g_tc_type_ids[s_i.rets_off as i64]);
                }
                mi_b_lbl(done_d);
                mi_bind_label(next_d);
                vi_d += 1;
            }
            mi_bind_label(done_d);
            g_mc_arg_slots.pop_n(nparams_d as i64);
            g_mc_arg_is_addr.pop_n(nparams_d as i64);
            return;
        }
    }
    let sp_id = if has_ci && g_tc_calls[g_tc_naux[call_nid as i64] as i64].spec_id != NO_ID {
        g_tc_calls[g_tc_naux[call_nid as i64] as i64].spec_id
    } else { g_tc_nsym[call_nid as i64] };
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

    // Optional-chaining method call: `opt?.method(args...)`
    let is_opt_call = n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_DOT &&
                      (g_ast_nodes[n.a as i64].flags & NF_FLAG0) != 0 && acnt >= 1;
    var opt_done_lbl:  u32 = NO_ID;
    var opt_recv_slot: i64 = 0;
    if is_opt_call {
        let recv_nid = g_mc_call_args[abase];
        mc_eval_scalar(recv_nid, tc_get_node_ty(recv_nid));
        opt_done_lbl = mi_new_label();
        let opt_nonnull = mi_new_label();
        mi_cbnz_lbl(R_X0, opt_nonnull);
        mi_mov_zero(R_X0);
        if ret_ty != NO_ID && mc_is_scalar(ret_ty) { mc_store_scalar_at(R_X0, R_X29, ret_slot, ret_ty); }
        mi_b_lbl(opt_done_lbl);
        mi_bind_label(opt_nonnull);
        opt_recv_slot = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, opt_recv_slot, 8);
    }

    let nparams = if is_ext { sf.params_len } else { sp.params_len };
    let max_reg = mi_max_reg_args();

    // Fast direct-register call path for internal scalar-arg calls (zero arg stack spills!)
    let needs_sret = sp.rets_len > 1 || (sp.rets_len == 1 && !mc_is_scalar(g_tc_type_ids[sp.rets_off as i64]));
    if !is_ext && !is_opt_call && !needs_sret && nparams <= max_reg {
        var all_direct = nparams <= 1;
        if nparams == 1 {
            let pty0 = if sp.argtypes_len > 0 { g_tc_type_ids[sp.argtypes_off as i64] } else { g_ast_params[sf.params_off as i64].type_id };
            if !mc_is_scalar(pty0) { all_direct = false; }
        } else if nparams > 1 {
            all_direct = true;
            var qi: u32 = 0;
            while qi < nparams {
                let pty = if qi < sp.argtypes_len { g_tc_type_ids[(sp.argtypes_off + qi) as i64] } else { g_ast_params[(sf.params_off + qi) as i64].type_id };
                let an = if qi < acnt { g_mc_call_args[abase + qi] } else { g_ast_params[(sf.params_off + qi) as i64].default_val };
                if !mc_is_scalar(pty) { all_direct = false; break; }
                if qi > 0 && an != NO_ID {
                    let r_ok = mc_try_reg_var(an, pty) >= 0;
                    let c_ok, _ = mc_try_const_i64(an, pty);
                    if !r_ok && !c_ok { all_direct = false; break; }
                }
                qi += 1;
            }
        }
        if all_direct {
            var qi: u32 = 0;
            while qi < nparams {
                let pty = if qi < sp.argtypes_len { g_tc_type_ids[(sp.argtypes_off + qi) as i64] } else { g_ast_params[(sf.params_off + qi) as i64].type_id };
                let an = if qi < acnt { g_mc_call_args[abase + qi] } else { g_ast_params[(sf.params_off + qi) as i64].default_val };
                if an != NO_ID { mc_eval_scalar_to(an, pty, qi); }
                else { mi_mov_zero(qi); }
                qi += 1;
            }
            g_mc_call_args.pop_n(acnt);
            let lbl = g_mc_spec_lbl[sp_id as i64];
            if lbl == NO_ID {
                mc_fail(n.fileidx, n.line, "internal: callee specialization missing native label");
                return;
            }
            mi_bl_lbl(lbl);
            if sp.rets_len == 1 && ret_ty != NO_ID {
                mc_store_scalar_at(R_X0, R_X29, ret_slot, g_tc_type_ids[sp.rets_off as i64]);
            }
            return;
        }
    }

    // Evaluate all arguments into temporary frame slots first (safe across nested calls & >8 params!)
    let sbase = g_mc_arg_slots.len;
    var pi: u32 = 0;
    while pi < nparams {
        g_mc_arg_slots.push(0);
        g_mc_arg_is_addr.push(0);
        pi += 1;
    }
    pi = 0;
    while pi < nparams {
        let pty = if pi < sp.argtypes_len {
            g_tc_type_ids[(sp.argtypes_off + pi) as i64]
        } else {
            g_ast_params[(sf.params_off + pi) as i64].type_id
        };
        let a_nid = if pi < acnt { g_mc_call_args[abase + pi] }
                    else { g_ast_params[(sf.params_off + pi) as i64].default_val };
        if is_opt_call && pi == 0 {
            g_mc_arg_slots[sbase] = opt_recv_slot;
            g_mc_arg_is_addr[sbase] = 0;
            pi += 1;
            continue;
        }
        if mc_is_scalar(pty) {
            let sl = mc_alloc_slot(8, 8);
            g_mc_arg_slots[sbase + pi] = sl;
            g_mc_arg_is_addr[sbase + pi] = 0;
            if a_nid != NO_ID { mc_eval_scalar(a_nid, pty); }
            else { mi_mov_i64(R_X0, 0); }
            mi_st_mem(R_X0, R_X29, sl, 8);
        } else {
            let sz = mc_type_size(pty);
            let sl = mc_alloc_slot(sz, mc_type_align(pty));
            g_mc_arg_slots[sbase + pi] = sl;
            g_mc_arg_is_addr[sbase + pi] = 1;
            if a_nid != NO_ID { mc_eval_into(a_nid, pty, sl); }
            else { mi_add_off(R_X0, R_X29, sl); mc_emit_zero(R_X0, sz); }
        }
        pi += 1;
    }
    g_mc_call_args.pop_n(acnt);

    // Extern C ABI call marshaling (macOS ARM64, Linux SysV AMD64, Windows Win64)
    if is_ext {
        if sp.rets_len > 1 || (sp.rets_len == 1 && !mc_is_scalar(g_tc_type_ids[sp.rets_off as i64]) && !mc_is_void(g_tc_type_ids[sp.rets_off as i64])) {
            g_mc_arg_slots.pop_n(nparams as i64);
            g_mc_arg_is_addr.pop_n(nparams as i64);
            mc_fail(n.fileidx, n.line, "extern call with aggregate/multi return not yet implemented in native backend");
            return;
        }
        pi = 0;
        while pi < nparams {
            if g_mc_arg_is_addr[sbase + pi] != 0 {
                g_mc_arg_slots.pop_n(nparams as i64);
                g_mc_arg_is_addr.pop_n(nparams as i64);
                mc_fail(n.fileidx, n.line, "extern call with aggregate argument not yet implemented in native backend");
                return;
            }
            pi += 1;
        }
        let raw_ext_nm = if sf.cname.len > 0 { ast_str(sf.cname) } else { ast_str(sf.name) };
        // Portable inline lowering for core runtime bit/float intrinsics (`k_clz`, `k_ctz`, `k_popcount`, etc.)
        if (raw_ext_nm == "k_clz" || raw_ext_nm == "k_ctz" || raw_ext_nm == "k_popcount" ||
            raw_ext_nm == "k_f64_to_bits" || raw_ext_nm == "k_byte_swap16" ||
            raw_ext_nm == "k_byte_swap32" || raw_ext_nm == "k_byte_swap64") && nparams == 1 {
            mi_ld_mem(R_X9, R_X29, g_mc_arg_slots[sbase], 8, false);
            g_mc_arg_slots.pop_n(nparams as i64);
            g_mc_arg_is_addr.pop_n(nparams as i64);
            if raw_ext_nm == "k_f64_to_bits" {
                mi_mov(R_X0, R_X9);
            } else if raw_ext_nm == "k_clz" {
                let clz_nz = mi_new_label();
                let clz_loop = mi_new_label();
                let clz_done = mi_new_label();
                mi_mov_i64(R_X0, 64);
                mi_cbz_lbl(R_X9, clz_done);
                mi_bind_label(clz_nz);
                mi_mov_zero(R_X0);
                mi_bind_label(clz_loop);
                mi_cmp_imm(R_X9, 0);
                mi_bcond_lbl(CC_LT, clz_done);
                mi_lsl_imm(R_X9, R_X9, 1);
                mi_add_imm(R_X0, R_X0, 1);
                mi_b_lbl(clz_loop);
                mi_bind_label(clz_done);
            } else if raw_ext_nm == "k_ctz" {
                let ctz_loop = mi_new_label();
                let ctz_done = mi_new_label();
                mi_mov_i64(R_X0, 64);
                mi_cbz_lbl(R_X9, ctz_done);
                mi_mov_zero(R_X0);
                mi_bind_label(ctz_loop);
                mi_and_imm(R_X10, R_X9, 1);
                mi_cbnz_lbl(R_X10, ctz_done);
                mi_lsr_imm(R_X9, R_X9, 1);
                mi_add_imm(R_X0, R_X0, 1);
                mi_b_lbl(ctz_loop);
                mi_bind_label(ctz_done);
            } else if raw_ext_nm == "k_popcount" {
                let pop_loop = mi_new_label();
                let pop_done = mi_new_label();
                mi_mov_zero(R_X0);
                mi_bind_label(pop_loop);
                mi_cbz_lbl(R_X9, pop_done);
                mi_sub_imm(R_X10, R_X9, 1);
                mi_and_reg(R_X9, R_X9, R_X10);
                mi_add_imm(R_X0, R_X0, 1);
                mi_b_lbl(pop_loop);
                mi_bind_label(pop_done);
            } else {
                let nbytes: i64 = if raw_ext_nm == "k_byte_swap16" { 2 }
                                  else if raw_ext_nm == "k_byte_swap32" { 4 } else { 8 };
                mi_mov_zero(R_X0);
                var bi_s: i64 = 0;
                while bi_s < nbytes {
                    if bi_s > 0 { mi_lsl_imm(R_X0, R_X0, 8); }
                    mi_and_imm(R_X10, R_X9, 255);
                    mi_orr_reg(R_X0, R_X0, R_X10);
                    if bi_s + 1 < nbytes { mi_lsr_imm(R_X9, R_X9, 8); }
                    bi_s += 1;
                }
            }
            if sp.rets_len > 0 && ret_ty != NO_ID && ret_slot != 0 {
                mc_store_scalar_at(R_X0, R_X29, ret_slot, g_tc_type_ids[sp.rets_off as i64]);
            }
            return;
        }
        if (raw_ext_nm == "k_rotl32" || raw_ext_nm == "k_rotr32" ||
            raw_ext_nm == "k_rotl64" || raw_ext_nm == "k_rotr64") && nparams == 2 {
            let is32 = raw_ext_nm == "k_rotl32" || raw_ext_nm == "k_rotr32";
            let is_left = raw_ext_nm == "k_rotl32" || raw_ext_nm == "k_rotl64";
            let bits: i64 = if is32 { 32 } else { 64 };
            let rty = if is32 { g_tc_prim_ints[IS_U32 as i64] } else { g_tc_prim_ints[IS_U64 as i64] };
            mi_ld_mem(R_X0, R_X29, g_mc_arg_slots[sbase], 8, false);
            if is32 { mc_narrow_int(R_X0, IS_U32); }
            mi_ld_mem(R_X1, R_X29, g_mc_arg_slots[sbase + 1], 8, false);
            g_mc_arg_slots.pop_n(nparams as i64);
            g_mc_arg_is_addr.pop_n(nparams as i64);
            mi_and_imm(R_X1, R_X1, bits - 1);
            let rot_done = mi_new_label();
            mi_cbz_lbl(R_X1, rot_done);
            let xv_s = mc_alloc_slot(8, 8);
            let sh_s = mc_alloc_slot(8, 8);
            let p1_s = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, xv_s, 8);
            mi_st_mem(R_X1, R_X29, sh_s, 8);
            mc_emit_var_shift(if is_left { TK_SHL } else { TK_SHR }, false, rty, R_X0, R_X0, R_X1);
            if is32 { mc_narrow_int(R_X0, IS_U32); }
            mi_st_mem(R_X0, R_X29, p1_s, 8);
            mi_mov_i64(R_X1, bits);
            mi_ld_mem(R_X2, R_X29, sh_s, 8, false);
            mi_sub_reg(R_X1, R_X1, R_X2);
            mi_ld_mem(R_X0, R_X29, xv_s, 8, false);
            mc_emit_var_shift(if is_left { TK_SHR } else { TK_SHL }, false, rty, R_X0, R_X0, R_X1);
            mi_ld_mem(R_X1, R_X29, p1_s, 8, false);
            mi_orr_reg(R_X0, R_X0, R_X1);
            if is32 { mc_narrow_int(R_X0, IS_U32); }
            mi_bind_label(rot_done);
            if sp.rets_len > 0 && ret_ty != NO_ID && ret_slot != 0 {
                mc_store_scalar_at(R_X0, R_X29, ret_slot, g_tc_type_ids[sp.rets_off as i64]);
            }
            return;
        }
        let raw_nm = mc_canonical_extern_name(raw_ext_nm);
        if !mi_is_x64() {
            var gp_i: u32 = 0;
            var fp_i: u32 = 0;
            pi = 0;
            while pi < nparams {
                let pty = if pi < sp.argtypes_len { g_tc_type_ids[(sp.argtypes_off + pi) as i64] }
                          else { g_ast_params[(sf.params_off + pi) as i64].type_id };
                if mc_is_flt(pty) {
                    if fp_i >= 8 {
                        g_mc_arg_slots.pop_n(nparams as i64);
                        g_mc_arg_is_addr.pop_n(nparams as i64);
                        mc_fail(n.fileidx, n.line, "extern call with >8 float arguments not yet implemented in native backend");
                        return;
                    }
                    a64_ld_mem(R_X16, R_X29, g_mc_arg_slots[sbase + pi], 8, false);
                    if mc_is_f32(pty) { a64_fmov_s_from_w(fp_i, R_X16); } else { a64_fmov_d_from_x(fp_i, R_X16); }
                    fp_i += 1;
                } else {
                    if gp_i >= 8 {
                        g_mc_arg_slots.pop_n(nparams as i64);
                        g_mc_arg_is_addr.pop_n(nparams as i64);
                        mc_fail(n.fileidx, n.line, "extern call with >8 integer arguments not yet implemented in native backend");
                        return;
                    }
                    a64_ld_mem(gp_i, R_X29, g_mc_arg_slots[sbase + pi], 8, false);
                    gp_i += 1;
                }
                pi += 1;
            }
            g_mc_arg_slots.pop_n(nparams as i64);
            g_mc_arg_is_addr.pop_n(nparams as i64);
            var imp: u32 = 0;
            {
                var sym: u8[>..] = [];
                if !mi_is_linux() { sym.push('_'); }
                sym.append(raw_nm);
                imp = mc_intern_import(sym[..]);
            }
            a64_bl_import(imp);
            if sp.rets_len > 0 {
                let r0 = g_tc_type_ids[sp.rets_off as i64];
                if mc_is_flt(r0) {
                    if mc_is_f32(r0) { a64_fmov_w_from_s(R_X0, 0); } else { a64_fmov_x_from_d(R_X0, 0); }
                }
                if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, r0); }
            }
            return;
        }
        // x86_64 extern symbol lookup (Linux libc/libm or Windows msvcrt/ucrtbase for C99 math)
        if mi_is_win() && raw_nm == "fabsf" && nparams == 1 {
            // Windows ucrtbase.dll does not export fabsf (MSVC <math.h> inlines it); clear IEEE-754 sign bit directly.
            x64_ld_mem(X64_RAX, X64_RBP, g_mc_arg_slots[sbase], 4, false);
            x64_and_imm(X64_RAX, 0x7FFFFFFF);
            g_mc_arg_slots.pop_n(nparams as i64);
            g_mc_arg_is_addr.pop_n(nparams as i64);
            if sp.rets_len > 0 && ret_ty != NO_ID {
                let r0 = g_tc_type_ids[sp.rets_off as i64];
                mc_store_scalar_at(R_X0, R_X29, ret_slot, r0);
            }
            return;
        }
        var dll_tag: u8 = X64_DLL_LIBC;
        if raw_nm == "sin" || raw_nm == "cos" || raw_nm == "tan" || raw_nm == "asin" || raw_nm == "acos" ||
           raw_nm == "atan" || raw_nm == "atan2" || raw_nm == "sqrt" || raw_nm == "pow" || raw_nm == "exp" ||
           raw_nm == "exp2" || raw_nm == "expm1" || raw_nm == "log" || raw_nm == "log2" || raw_nm == "log10" ||
           raw_nm == "log1p" || raw_nm == "logb" || raw_nm == "ilogb" || raw_nm == "scalbn" || raw_nm == "ldexp" ||
           raw_nm == "frexp" || raw_nm == "modf" || raw_nm == "floor" || raw_nm == "ceil" || raw_nm == "trunc" ||
           raw_nm == "round" || raw_nm == "rint" || raw_nm == "nearbyint" || raw_nm == "fabs" || raw_nm == "fmod" ||
           raw_nm == "remainder" || raw_nm == "remquo" || raw_nm == "fma" || raw_nm == "hypot" || raw_nm == "cbrt" ||
           raw_nm == "fmin" || raw_nm == "fmax" || raw_nm == "fdim" || raw_nm == "nextafter" || raw_nm == "copysign" ||
           raw_nm == "sinh" || raw_nm == "cosh" || raw_nm == "tanh" || raw_nm == "asinh" || raw_nm == "acosh" ||
           raw_nm == "atanh" || raw_nm == "erf" || raw_nm == "erfc" || raw_nm == "tgamma" || raw_nm == "lgamma" ||
           raw_nm == "sinf" || raw_nm == "cosf" || raw_nm == "tanf" || raw_nm == "asinf" || raw_nm == "acosf" ||
           raw_nm == "atanf" || raw_nm == "atan2f" || raw_nm == "sqrtf" || raw_nm == "powf" || raw_nm == "expf" ||
           raw_nm == "exp2f" || raw_nm == "expm1f" || raw_nm == "logf" || raw_nm == "log2f" || raw_nm == "log10f" ||
           raw_nm == "log1pf" || raw_nm == "logbf" || raw_nm == "ilogbf" || raw_nm == "scalbnf" || raw_nm == "ldexpf" ||
           raw_nm == "frexpf" || raw_nm == "modff" || raw_nm == "floorf" || raw_nm == "ceilf" || raw_nm == "truncf" ||
           raw_nm == "roundf" || raw_nm == "rintf" || raw_nm == "nearbyintf" || raw_nm == "fabsf" || raw_nm == "fmodf" ||
           raw_nm == "remainderf" || raw_nm == "remquof" || raw_nm == "fmaf" || raw_nm == "hypotf" || raw_nm == "cbrtf" ||
           raw_nm == "fminf" || raw_nm == "fmaxf" || raw_nm == "fdimf" || raw_nm == "nextafterf" || raw_nm == "copysignf" ||
           raw_nm == "sinhf" || raw_nm == "coshf" || raw_nm == "tanhf" || raw_nm == "asinhf" || raw_nm == "acoshf" ||
           raw_nm == "atanhf" || raw_nm == "erff" || raw_nm == "erfcf" || raw_nm == "tgammaf" || raw_nm == "lgammaf" {
            dll_tag = X64_DLL_LIBM;
        }
        let imp_nm = if mi_is_win() && raw_nm == "hypotf" { "_hypotf" } else { raw_nm };
        let imp = x64_intern_import(imp_nm, dll_tag);
        if mi_is_win() {
            // Win64 ABI: positional slots 0..3 (RCX/XMM0, RDX/XMM1, R8/XMM2, R9/XMM3), >=4 at [RSP+32+...]
            let extra_args: i64 = if nparams > 4 { nparams - 4 } else { 0 };
            let call_stk = mc_align_up(32 + extra_args * 8, 16);
            x64_sub_imm(X64_RSP, call_stk);
            let w_gp: u32[4] = [X64_RCX, X64_RDX, X64_R8, X64_R9];
            pi = 0;
            while pi < nparams {
                let pty = if pi < sp.argtypes_len { g_tc_type_ids[(sp.argtypes_off + pi) as i64] }
                          else { g_ast_params[(sf.params_off + pi) as i64].type_id };
                if pi < 4 {
                    x64_ld_mem(X64_R11, X64_RBP, g_mc_arg_slots[sbase + pi], 8, false);
                    if mc_is_flt(pty) {
                        if mc_is_f32(pty) { x64_movd_xmm_gp(pi, X64_R11); } else { x64_movq_xmm_gp(pi, X64_R11); }
                        x64_mov_rr(w_gp[pi as i64], X64_R11);
                    } else {
                        x64_mov_rr(w_gp[pi as i64], X64_R11);
                    }
                } else {
                    x64_ld_mem(X64_R11, X64_RBP, g_mc_arg_slots[sbase + pi], 8, false);
                    x64_st_mem(X64_R11, X64_RSP, 32 + ((pi - 4) as i64) * 8, 8);
                }
                pi += 1;
            }
            g_mc_arg_slots.pop_n(nparams as i64);
            g_mc_arg_is_addr.pop_n(nparams as i64);
            x64_call_import(imp);
            x64_add_imm(X64_RSP, call_stk);
        } else {
            // Linux SysV AMD64 ABI: GP in RDI, RSI, RDX, RCX, R8, R9; FP in XMM0..XMM7; AL = fp_i
            let s_gp: u32[6] = [X64_RDI, X64_RSI, X64_RDX, X64_RCX, X64_R8, X64_R9];
            var gp_i: u32 = 0;
            var fp_i: u32 = 0;
            pi = 0;
            while pi < nparams {
                let pty = if pi < sp.argtypes_len { g_tc_type_ids[(sp.argtypes_off + pi) as i64] }
                          else { g_ast_params[(sf.params_off + pi) as i64].type_id };
                if mc_is_flt(pty) {
                    if fp_i >= 8 {
                        g_mc_arg_slots.pop_n(nparams as i64);
                        g_mc_arg_is_addr.pop_n(nparams as i64);
                        mc_fail(n.fileidx, n.line, "extern call with >8 float arguments not yet implemented in native backend");
                        return;
                    }
                    x64_ld_mem(X64_R11, X64_RBP, g_mc_arg_slots[sbase + pi], 8, false);
                    if mc_is_f32(pty) { x64_movd_xmm_gp(fp_i, X64_R11); } else { x64_movq_xmm_gp(fp_i, X64_R11); }
                    fp_i += 1;
                } else {
                    if gp_i >= 6 {
                        g_mc_arg_slots.pop_n(nparams as i64);
                        g_mc_arg_is_addr.pop_n(nparams as i64);
                        mc_fail(n.fileidx, n.line, "extern call with >6 integer arguments not yet implemented in native backend");
                        return;
                    }
                    x64_ld_mem(s_gp[gp_i as i64], X64_RBP, g_mc_arg_slots[sbase + pi], 8, false);
                    gp_i += 1;
                }
                pi += 1;
            }
            g_mc_arg_slots.pop_n(nparams as i64);
            g_mc_arg_is_addr.pop_n(nparams as i64);
            x64_mov_i64(X64_RAX, fp_i);
            x64_call_import(imp);
        }
        if sp.rets_len > 0 {
            let r0 = g_tc_type_ids[sp.rets_off as i64];
            if mc_is_flt(r0) {
                if mc_is_f32(r0) { x64_movd_gp_xmm(X64_RAX, 0); } else { x64_movq_gp_xmm(X64_RAX, 0); }
            }
            if ret_ty != NO_ID { mc_store_scalar_at(R_X0, R_X29, ret_slot, r0); }
        }
        return;
    }

    // Internal K function call:
    //   - params 0..max_reg-1 in V0..V{max_reg-1} (scalar value or aggregate address)
    //   - params >= max_reg on caller stack [SP + (pi - max_reg)*8] (16-byte aligned)
    //   - sret pointer in R_X8 (X8 on ARM64, R9 on x86_64) if needs_sret
    let n_stk_args: i64 = if sp.params_len > max_reg { sp.params_len - max_reg } else { 0 };
    let stk_bytes:  i64 = if n_stk_args > 0 { mc_align_up(n_stk_args * 8, 16) } else { 0 };
    if stk_bytes > 0 {
        mi_sub_imm(R_SP, R_SP, stk_bytes);
        pi = max_reg;
        while pi < sp.params_len {
            if g_mc_arg_is_addr[sbase + pi] != 0 {
                mi_add_off(R_X0, R_X29, g_mc_arg_slots[sbase + pi]);
            } else {
                mi_ld_mem(R_X0, R_X29, g_mc_arg_slots[sbase + pi], 8, false);
            }
            mi_st_mem(R_X0, R_SP, ((pi - max_reg) as i64) * 8, 8);
            pi += 1;
        }
    }
    let reg_cnt = if sp.params_len < max_reg { sp.params_len } else { max_reg };
    pi = 0;
    while pi < reg_cnt {
        if g_mc_arg_is_addr[sbase + pi] != 0 {
            mi_add_off(pi, R_X29, g_mc_arg_slots[sbase + pi]);
        } else {
            mi_ld_mem(pi, R_X29, g_mc_arg_slots[sbase + pi], 8, false);
        }
        pi += 1;
    }
    g_mc_arg_slots.pop_n(nparams as i64);
    g_mc_arg_is_addr.pop_n(nparams as i64);
    if needs_sret {
        if ret_ty != NO_ID {
            mi_add_off(R_X8, R_X29, ret_slot);
        } else {
            var tot: i64 = 0;
            var ri:  u32 = 0;
            while ri < sp.rets_len {
                let rti = g_tc_type_ids[(sp.rets_off + ri) as i64];
                tot = mc_align_up(tot, mc_type_align(rti)) + mc_type_size(rti);
                ri += 1;
            }
            let tmp_r = mc_alloc_slot(tot, 8);
            mi_add_off(R_X8, R_X29, tmp_r);
        }
    }
    let lbl = g_mc_spec_lbl[sp_id as i64];
    if lbl == NO_ID {
        mc_fail(n.fileidx, n.line, "internal: callee specialization missing native label");
        return;
    }
    mi_bl_lbl(lbl);
    if stk_bytes > 0 { mi_add_imm(R_SP, R_SP, stk_bytes); }
    if is_opt_call {
        if sp.rets_len == 1 && (g_tc_nflags[call_nid as i64] & TCNF_OPTCHAIN_TEMP) != 0 {
            let rty0 = g_tc_type_ids[sp.rets_off as i64];
            let oc_slot = mc_alloc_slot(mc_type_size(rty0), mc_type_align(rty0));
            if mc_is_scalar(rty0) { mc_store_scalar_at(R_X0, R_X29, oc_slot, rty0); }
            mi_add_off(R_X0, R_X29, oc_slot);
            if ret_ty != NO_ID && mc_is_scalar(ret_ty) { mc_store_scalar_at(R_X0, R_X29, ret_slot, ret_ty); }
        } else if !needs_sret && sp.rets_len == 1 && ret_ty != NO_ID {
            mc_store_scalar_at(R_X0, R_X29, ret_slot, g_tc_type_ids[sp.rets_off as i64]);
        }
        mi_bind_label(opt_done_lbl);
        return;
    }
    if !needs_sret && sp.rets_len == 1 && ret_ty != NO_ID {
        mc_store_scalar_at(R_X0, R_X29, ret_slot, g_tc_type_ids[sp.rets_off as i64]);
    }
}

// ---- Statements & Control Flow ---------------------------------------------

recursive fn mc_lower_block(blk_nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let bn = g_ast_nodes[blk_nid as i64];
    let dbase = g_mc_defers.len;
    let tail_ok = g_mc_in_tail_pos && want_val && val_slot == 0 && dbase == 0;
    g_mc_scopes.push(McScope { kind: MC_SC_PLAIN, defer_base: dbase });
    if bn.kind != NK_BLOCK {
        if want_val && !mc_is_void(val_ty) {
            if !(tail_ok && mc_try_emit_self_tco(blk_nid)) {
                mc_eval_into(blk_nid, val_ty, val_slot);
            }
        } else {
            mc_lower_stmt(blk_nid);
        }
    } else {
        let prev_tail = g_mc_in_tail_pos;
        var i: u32 = 0;
        while i < bn.b {
            g_mc_in_tail_pos = tail_ok && bn.c == NO_ID && i + 1 == bn.b;
            mc_lower_stmt(g_ast_node_ids[(bn.a + i) as i64]);
            i += 1;
        }
        g_mc_in_tail_pos = tail_ok && g_mc_defers.len == 0;
        if bn.c != NO_ID {
            if want_val && !mc_is_void(val_ty) {
                if !(g_mc_in_tail_pos && mc_try_emit_self_tco(bn.c)) {
                    mc_eval_into(bn.c, val_ty, val_slot);
                }
            } else {
                mc_lower_stmt(bn.c);
            }
        }
        g_mc_in_tail_pos = prev_tail;
    }
    if g_mc_defers.len > dbase {
        if want_val && val_slot == 0 && !mc_is_void(val_ty) {
            let rs = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, rs, 8);
            mc_emit_defers_down_to(dbase, false);
            mi_ld_mem(R_X0, R_X29, rs, 8, false);
        } else {
            mc_emit_defers_down_to(dbase, false);
        }
        let dcnt = g_mc_defers.len - dbase;
        g_mc_defers.pop_n(dcnt);
        g_mc_defer_is_err.pop_n(dcnt);
    }
    g_mc_scopes.pop_n(1);
}

recursive fn mc_lower_early_block(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let end_lbl = mi_new_label();
    let dbase = g_mc_defers.len;
    g_mc_scopes.push(McScope {
        kind:       MC_SC_BLOCK,
        brk_lbl:    end_lbl,
        defer_base: dbase,
        val_slot:   val_slot,
        val_ty:     if want_val { val_ty } else { NO_ID },
    });
    mc_lower_block(n.a, want_val, val_ty, val_slot);
    if g_mc_defers.len > dbase {
        if want_val && val_slot == 0 && !mc_is_void(val_ty) {
            let rs = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, rs, 8);
            mc_emit_defers_down_to(dbase, false);
            mi_ld_mem(R_X0, R_X29, rs, 8, false);
        } else {
            mc_emit_defers_down_to(dbase, false);
        }
        let dcnt = g_mc_defers.len - dbase;
        g_mc_defers.pop_n(dcnt);
        g_mc_defer_is_err.pop_n(dcnt);
    }
    mi_bind_label(end_lbl);
    g_mc_scopes.pop_n(1);
}

recursive fn mc_lower_inline_block(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let end_lbl = mi_new_label();
    let dbase = g_mc_defers.len;
    let ib_fn = if n.b != NO_ID && n.b < g_tc_specs.len { g_tc_specs[n.b as i64].fn_id } else { NO_ID };
    let tail_ib = g_mc_in_tail_pos && want_val && val_slot == 0 && dbase == 0;
    let prev_tail = g_mc_in_tail_pos;
    g_mc_in_tail_pos = tail_ib;
    g_mc_scopes.push(McScope {
        kind:       MC_SC_IB,
        brk_lbl:    end_lbl,
        ib_fn:      ib_fn,
        defer_base: dbase,
        val_slot:   val_slot,
        val_ty:     if want_val { val_ty } else { NO_ID },
        is_tail_ib: tail_ib,
    });
    mc_lower_block(n.c, want_val, val_ty, val_slot);
    mi_bind_label(end_lbl);
    g_mc_scopes.pop_n(1);
    g_mc_in_tail_pos = prev_tail;
}

// Helper: emit self-tail-call jump to `g_mc_cur_tail_lbl` if `ret_expr` directly calls `g_mc_cur_spec`.
recursive fn mc_try_emit_self_tco(ret_expr: u32) -> bool {
    if g_mc_defers.len != 0 || g_mc_cur_tail_lbl == NO_ID || g_mc_cur_spec == NO_ID { return false; }
    if ret_expr == NO_ID || g_ast_nodes[ret_expr as i64].kind != NK_CALL || g_tc_nbi[ret_expr as i64] != B_NONE {
        return false;
    }
    let sp = g_tc_specs[g_mc_cur_spec as i64];
    let has_ci = bce_has_cinfo(ret_expr);
    let csp_id = if has_ci { g_tc_calls[g_tc_naux[ret_expr as i64] as i64].spec_id } else { g_tc_nsym[ret_expr as i64] };
    if csp_id != g_mc_cur_spec || sp.params_len > mi_max_reg_args() { return false; }
    var tpi: u32 = 0;
    while tpi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + tpi) as i64];
        if !mc_is_scalar(g_tc_vars[pvid as i64].type_id) { return false; }
        tpi += 1;
    }
    let abase = g_mc_call_args.len;
    bce_call_push_argnodes(ret_expr, g_mc_call_args);
    let acnt = g_mc_call_args.len - abase;
    let sf = g_ast_fns[sp.fn_id as i64];
    // Fast zero-spill path: all args are direct reg vars or consts (e.g. tail_sum(n_1, acc_1))!
    var all_fast = true;
    tpi = 0;
    while tpi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + tpi) as i64];
        let pty = g_tc_vars[pvid as i64].type_id;
        let an = if tpi < acnt { g_mc_call_args[abase + tpi] }
                 else { g_ast_params[(sf.params_off + tpi) as i64].default_val };
        if an != NO_ID {
            let rv = mc_try_reg_var(an, pty);
            let cok, _ = mc_try_const_i64(an, pty);
            if rv < 0 && !cok { all_fast = false; break; }
        }
        tpi += 1;
    }
    if all_fast {
        tpi = 0;
        while tpi < sp.params_len {
            let pvid = g_tc_var_ids[(sp.params_off + tpi) as i64];
            let pty = g_tc_vars[pvid as i64].type_id;
            let an = if tpi < acnt { g_mc_call_args[abase + tpi] }
                     else { g_ast_params[(sf.params_off + tpi) as i64].default_val };
            if an != NO_ID { mc_eval_scalar_to(an, pty, tpi); }
            else { mi_mov_zero(tpi); }
            tpi += 1;
        }
        g_mc_call_args.pop_n(acnt);
        tpi = 0;
        while tpi < sp.params_len {
            let pvid = g_tc_var_ids[(sp.params_off + tpi) as i64];
            let pty = g_tc_vars[pvid as i64].type_id;
            if g_mc_var_kind[pvid as i64] == 4 {
                let preg = g_mc_var_off[pvid as i64] as u32;
                mi_mov(preg, tpi);
                if pty != NO_ID && g_ast_types[pty as i64].kind == TY_INT {
                    mc_narrow_int(preg, g_ast_types[pty as i64].storage);
                }
            } else {
                let slot = mc_ensure_local_slot(pvid);
                mi_st_mem(tpi, R_X29, slot, 8);
            }
            tpi += 1;
        }
        mi_b_lbl(g_mc_cur_tail_lbl);
        return true;
    }
    let sbase = g_mc_arg_slots.len;
    tpi = 0;
    while tpi < sp.params_len { g_mc_arg_slots.push(0); tpi += 1; }
    let prev_tail = g_mc_in_tail_pos;
    g_mc_in_tail_pos = false;
    tpi = 0;
    while tpi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + tpi) as i64];
        let pty = g_tc_vars[pvid as i64].type_id;
        let an = if tpi < acnt { g_mc_call_args[abase + tpi] }
                 else { g_ast_params[(sf.params_off + tpi) as i64].default_val };
        let sl = mc_alloc_slot(8, 8);
        g_mc_arg_slots[sbase + tpi] = sl;
        if an != NO_ID { mc_eval_scalar(an, pty); } else { mi_mov_zero(R_X0); }
        mi_st_mem(R_X0, R_X29, sl, 8);
        tpi += 1;
    }
    g_mc_in_tail_pos = prev_tail;
    g_mc_call_args.pop_n(acnt);
    tpi = 0;
    while tpi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + tpi) as i64];
        let pty = g_tc_vars[pvid as i64].type_id;
        if g_mc_var_kind[pvid as i64] == 4 {
            let preg = g_mc_var_off[pvid as i64] as u32;
            mi_ld_mem(preg, R_X29, g_mc_arg_slots[sbase + tpi], 8, false);
            if pty != NO_ID && g_ast_types[pty as i64].kind == TY_INT {
                mc_narrow_int(preg, g_ast_types[pty as i64].storage);
            }
        } else {
            let slot = mc_ensure_local_slot(pvid);
            mi_ld_mem(R_X0, R_X29, g_mc_arg_slots[sbase + tpi], 8, false);
            mi_st_mem(R_X0, R_X29, slot, 8);
        }
        tpi += 1;
    }
    g_mc_arg_slots.pop_n(sp.params_len as i64);
    mi_b_lbl(g_mc_cur_tail_lbl);
    true
}

// Fused compare-and-branch lowering (eliminates cset+cbz materialization!)
recursive fn mc_emit_branch(cond_nid: u32, target_lbl: u32, jump_if_true: bool) {
    if g_mc_failed { return; }
    let n = g_ast_nodes[cond_nid as i64];
    let k = n.kind;
    if k == NK_UNARY && n.op == TK_NOT {
        mc_emit_branch(n.a, target_lbl, !jump_if_true);
        return;
    }
    if k == NK_BINARY {
        let op = n.op;
        if op == TK_ANDAND {
            if !jump_if_true {
                mc_emit_branch(n.a, target_lbl, false);
                mc_emit_branch(n.b, target_lbl, false);
                return;
            }
            let fall = mi_new_label();
            mc_emit_branch(n.a, fall, false);
            mc_emit_branch(n.b, target_lbl, true);
            mi_bind_label(fall);
            return;
        }
        if op == TK_OROR {
            if jump_if_true {
                mc_emit_branch(n.a, target_lbl, true);
                mc_emit_branch(n.b, target_lbl, true);
                return;
            }
            let fall = mi_new_label();
            mc_emit_branch(n.a, fall, true);
            mc_emit_branch(n.b, target_lbl, false);
            mi_bind_label(fall);
            return;
        }
        if op == TK_EQ || op == TK_NEQ || op == TK_LT || op == TK_LTEQ || op == TK_GT || op == TK_GTEQ {
            let lt_raw = tc_get_node_ty(n.a);
            let rt_raw = tc_get_node_ty(n.b);
            let lt = if lt_raw != NO_ID && g_ast_types[lt_raw as i64].kind == TY_REF &&
                        (g_ast_nodes[n.b as i64].kind != NK_NULLLIT && g_ast_nodes[n.a as i64].kind != NK_NULLLIT) {
                g_ast_types[lt_raw as i64].sub
            } else { lt_raw };
            let is_agg = lt != NO_ID && (g_ast_types[lt as i64].kind == TY_SLICE || g_ast_types[lt as i64].kind == TY_ARRAY ||
                                         g_ast_types[lt as i64].kind == TY_STRUCT || g_ast_types[lt as i64].kind == TY_ENUM);
            let op_ty = if lt != NO_ID && !mc_is_void(lt) { lt } else { rt_raw };
            if !is_agg && !mc_is_flt(op_ty) {
                let is_signed = op_ty != NO_ID && g_ast_types[op_ty as i64].kind == TY_INT &&
                                mc_int_signed(g_ast_types[op_ty as i64].storage);
                let lreg = mc_try_reg_var(n.a, op_ty);
                let rreg = mc_try_reg_var(n.b, op_ty);
                let rc_ok, rc_val = mc_try_const_i64(n.b, op_ty);
                let cc_true = if op == TK_EQ { CC_EQ }
                              else if op == TK_NEQ { CC_NE }
                              else if op == TK_LT { if is_signed { CC_LT } else { CC_LO } }
                              else if op == TK_LTEQ { if is_signed { CC_LE } else { CC_LS } }
                              else if op == TK_GT { if is_signed { CC_GT } else { CC_HI } }
                              else { if is_signed { CC_GE } else { CC_HS } };
                let cc = if jump_if_true { cc_true } else { cc_true ^ 1 };
                if rc_ok {
                    var la: u32 = R_X0;
                    if lreg >= 0 { la = lreg as u32; } else { mc_eval_scalar(n.a, op_ty); }
                    if rc_val == 0 && (op == TK_EQ || op == TK_NEQ) {
                        if (op == TK_EQ) == jump_if_true { mi_cbz_lbl(la, target_lbl); }
                        else { mi_cbnz_lbl(la, target_lbl); }
                        return;
                    }
                    mi_cmp_imm(la, rc_val);
                    mi_bcond_lbl(cc, target_lbl);
                    return;
                }
                if rreg >= 0 {
                    var la: u32 = R_X0;
                    if lreg >= 0 { la = lreg as u32; } else { mc_eval_scalar(n.a, op_ty); }
                    mi_cmp_reg(la, rreg as u32);
                    mi_bcond_lbl(cc, target_lbl);
                    return;
                }
                if lreg >= 0 && mc_expr_is_pure_nocall(n.b) {
                    mc_eval_scalar(n.b, op_ty);
                    mi_cmp_reg(lreg as u32, R_X0);
                    mi_bcond_lbl(cc, target_lbl);
                    return;
                }
                if mc_expr_is_pure_nocall(n.b) && g_mc_scratch_depth < 3 {
                    let sreg = mc_scratch_reg(g_mc_scratch_depth);
                    g_mc_scratch_depth += 1;
                    mc_eval_scalar_to(n.a, op_ty, sreg);
                    mc_eval_scalar(n.b, op_ty);
                    g_mc_scratch_depth -= 1;
                    mi_cmp_reg(sreg, R_X0);
                    mi_bcond_lbl(cc, target_lbl);
                    return;
                }
                if g_mc_temp_reg_cur < g_mc_temp_reg_lim {
                    let treg = g_mc_temp_reg_cur;
                    g_mc_temp_reg_cur += 1;
                    mc_eval_scalar_to(n.a, op_ty, treg);
                    mc_eval_scalar(n.b, op_ty);
                    g_mc_temp_reg_cur -= 1;
                    mi_cmp_reg(treg, R_X0);
                    mi_bcond_lbl(cc, target_lbl);
                    return;
                }
                mc_eval_scalar(n.a, op_ty);
                let lsl = mc_alloc_slot(8, 8);
                mi_st_mem(R_X0, R_X29, lsl, 8);
                mc_eval_scalar(n.b, op_ty);
                mi_ld_mem(R_X1, R_X29, lsl, 8, false);
                mi_cmp_reg(R_X1, R_X0);
                mi_bcond_lbl(cc, target_lbl);
                return;
            }
        }
    }
    let cr = mc_try_reg_var(cond_nid, tc_get_node_ty(cond_nid));
    if cr >= 0 {
        if jump_if_true { mi_cbnz_lbl(cr as u32, target_lbl); }
        else { mi_cbz_lbl(cr as u32, target_lbl); }
        return;
    }
    mc_eval_scalar(cond_nid, tc_get_node_ty(cond_nid));
    if jump_if_true { mi_cbnz_lbl(R_X0, target_lbl); }
    else { mi_cbz_lbl(R_X0, target_lbl); }
}

recursive fn mc_lower_if(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let flat = (n.flags & NF_FLAG0) != 0;
    let else_lbl = mi_new_label();
    let end_lbl = mi_new_label();
    let saved_tail = g_mc_in_tail_pos;
    g_mc_in_tail_pos = false;
    if flat {
        // guard cond else { diverge }; rest...
        mc_emit_branch(n.a, end_lbl, true);
        if n.c != NO_ID { mc_lower_block(n.c, false, NO_ID, 0); }
        mi_bind_label(end_lbl);
        g_mc_in_tail_pos = saved_tail && want_val && val_slot == 0;
        if n.b != NO_ID { mc_lower_block(n.b, want_val, val_ty, val_slot); }
        g_mc_in_tail_pos = saved_tail;
        return;
    }
    mc_emit_branch(n.a, else_lbl, false);
    g_mc_in_tail_pos = saved_tail && want_val && val_slot == 0;
    mc_lower_block(n.b, want_val, val_ty, val_slot);
    if n.c != NO_ID {
        mi_b_lbl(end_lbl);
        mi_bind_label(else_lbl);
        g_mc_in_tail_pos = saved_tail && want_val && val_slot == 0;
        mc_lower_block(n.c, want_val, val_ty, val_slot);
        mi_bind_label(end_lbl);
    } else {
        mi_bind_label(else_lbl);
    }
    g_mc_in_tail_pos = saved_tail;
}

recursive fn mc_lower_loop_expr(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let top_lbl = mi_new_label();
    let end_lbl = mi_new_label();
    let dbase = g_mc_defers.len;
    g_mc_scopes.push(McScope {
        kind:       MC_SC_LOOP,
        brk_lbl:    end_lbl,
        cnt_lbl:    top_lbl,
        defer_base: dbase,
        val_slot:   val_slot,
        val_ty:     if want_val { val_ty } else { NO_ID },
    });
    mi_bind_label(top_lbl);
    mc_lower_block(n.a, false, NO_ID, 0);
    mi_b_lbl(top_lbl);
    mi_bind_label(end_lbl);
    g_mc_scopes.pop_n(1);
}

recursive fn mc_lower_match(nid: u32, want_val: bool, val_ty: u32, val_slot: i64) {
    let n = g_ast_nodes[nid as i64];
    let st_raw = tc_get_node_ty(n.a);
    let is_ref = st_raw != NO_ID && g_ast_types[st_raw as i64].kind == TY_REF;
    let st = if is_ref { g_ast_types[st_raw as i64].sub } else { st_raw };
    let is_enum = st != NO_ID && g_ast_types[st as i64].kind == TY_ENUM;
    let end_lbl = mi_new_label();

    if !is_enum {
        mc_eval_scalar(n.a, st);
        let scr_slot = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, scr_slot, 8);
        let is_signed = st != NO_ID && g_ast_types[st as i64].kind == TY_INT &&
                        mc_int_signed(g_ast_types[st as i64].storage);
        var ai: u32 = 0;
        while ai < n.c {
            let arm_idx = n.b + ai;
            let arm = g_ast_arms[arm_idx as i64];
            let next_arm = mi_new_label();
            if !arm.is_wildcard {
                let body_lbl = mi_new_label();
                let roff = g_tc_arm_rng_off[arm_idx as i64];
                let rlen = g_tc_arm_rng_len[arm_idx as i64];
                var ri: u32 = 0;
                while ri < rlen {
                    let mr = g_tc_arm_ranges[(roff + ri) as i64];
                    mi_ld_mem(R_X0, R_X29, scr_slot, 8, false);
                    if mr.lo == mr.hi {
                        mi_mov_i64(R_X1, mr.lo);
                        mi_cmp_reg(R_X0, R_X1);
                        mi_bcond_lbl(CC_EQ, body_lbl);
                    } else {
                        let miss_r = mi_new_label();
                        mi_mov_i64(R_X1, mr.lo);
                        mi_cmp_reg(R_X0, R_X1);
                        mi_bcond_lbl(if is_signed { CC_LT } else { CC_LO }, miss_r);
                        mi_mov_i64(R_X1, mr.hi);
                        mi_cmp_reg(R_X0, R_X1);
                        mi_bcond_lbl(if is_signed { CC_LE } else { CC_LS }, body_lbl);
                        mi_bind_label(miss_r);
                    }
                    ri += 1;
                }
                mi_b_lbl(next_arm);
                mi_bind_label(body_lbl);
            }
            mc_lower_block(arm.body, want_val, val_ty, val_slot);
            mi_b_lbl(end_lbl);
            mi_bind_label(next_arm);
            ai += 1;
        }
        mi_bind_label(end_lbl);
        return;
    }

    // Enum match (tag at +0 u32, payload at +8)
    let _ = mc_eval_addr(n.a, true);
    let enum_ptr_slot = mc_alloc_slot(8, 8);
    mi_st_mem(R_X0, R_X29, enum_ptr_slot, 8);
    let tag_slot = mc_alloc_slot(8, 8);
    mi_ld_mem(R_X1, R_X0, 0, 4, false);
    mi_st_mem(R_X1, R_X29, tag_slot, 8);

    var ai: u32 = 0;
    while ai < n.c {
        let arm_idx = n.b + ai;
        let arm = g_ast_arms[arm_idx as i64];
        let next_arm = mi_new_label();
        if !arm.is_wildcard {
            let body_lbl = mi_new_label();
            var j: u32 = 0;
            while j < arm.items_len {
                let pi = g_ast_patitems[(arm.items_off + j) as i64];
                let vi = g_tc_naux[pi.lo as i64] as i64;
                mi_ld_mem(R_X0, R_X29, tag_slot, 8, false);
                mi_mov_i64(R_X1, vi);
                mi_cmp_reg(R_X0, R_X1);
                mi_bcond_lbl(CC_EQ, body_lbl);
                j += 1;
            }
            mi_b_lbl(next_arm);
            mi_bind_label(body_lbl);
        }
        let binder = if arm_idx < g_tc_arm_binder.len { g_tc_arm_binder[arm_idx as i64] } else { NO_ID };
        if binder != NO_ID {
            let bty = g_tc_vars[binder as i64].type_id;
            let bslot = mc_ensure_local_slot(binder);
            mi_ld_mem(R_X1, R_X29, enum_ptr_slot, 8, false);
            mi_add_off(R_X1, R_X1, 8); // payload pointer
            if g_ast_types[bty as i64].kind == TY_REF {
                mi_st_mem(R_X1, R_X29, bslot, 8);
            } else {
                mi_add_off(R_X0, R_X29, bslot);
                mc_emit_memcpy(R_X0, R_X1, mc_type_size(bty));
            }
        }
        mc_lower_block(arm.body, want_val, val_ty, val_slot);
        mi_b_lbl(end_lbl);
        mi_bind_label(next_arm);
        ai += 1;
    }
    mi_bind_label(end_lbl);
}

recursive fn mc_lower_stmt(nid: u32) {
    if g_mc_failed || nid == NO_ID { return; }
    let n = g_ast_nodes[nid as i64];
    let k = n.kind;

    if k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL || k == NK_ALIASDECL { return; }
    if k == NK_DEFER {
        g_mc_defers.push(n.a);
        g_mc_defer_is_err.push(if (n.flags & NF_FLAG0) != 0 { 1 } else { 0 });
        return;
    }

    if k == NK_VARDECL {
        if (n.flags & NF_FLAG6) != 0 { return; }
        let vd = g_ast_vardecls[n.b as i64];
        // Struct destructuring binding: let { x, y } = expr;
        if vd.destruct_len > 0 {
            let voff = g_tc_naux[nid as i64];
            let byref = (n.flags & NF_FLAG0) != 0;
            let init0 = g_ast_node_ids[vd.inits_off as i64];
            let st_ty = mc_eval_addr(init0, true);
            if g_mc_failed || st_ty == NO_ID || g_ast_types[st_ty as i64].kind != TY_STRUCT { return; }
            let base_slot = mc_alloc_slot(8, 8);
            mi_st_mem(R_X0, R_X29, base_slot, 8);
            let st_d = g_ast_structs[g_ast_types[st_ty as i64].sub as i64];
            var i: u32 = 0;
            while i < vd.destruct_len {
                let dvid = g_tc_var_ids[(voff + i) as i64];
                let dty = g_tc_vars[dvid as i64].type_id;
                let fname_sp = g_ast_spans[(vd.destruct_off + i) as i64];
                var fi: i32 = -1;
                var fj: u32 = 0;
                while fj < st_d.fields_len {
                    let f = g_ast_fields[(st_d.fields_off + fj) as i64];
                    if !f.is_pad && ast_span_eq(f.name, fname_sp) { fi = fj as i32; break; }
                    fj += 1;
                }
                if fi >= 0 {
                    let foff, ft = mc_field_offset(st_ty, fi);
                    let dslot = mc_ensure_local_slot(dvid);
                    mi_ld_mem(R_X1, R_X29, base_slot, 8, false);
                    if foff != 0 { mi_add_off(R_X1, R_X1, foff); }
                    if g_ast_types[dty as i64].kind == TY_REF && (byref || g_ast_types[ft as i64].kind != TY_REF) {
                        if g_ast_types[ft as i64].kind == TY_REF { mi_ld_mem(R_X1, R_X1, 0, 8, false); }
                        mi_st_mem(R_X1, R_X29, dslot, 8);
                    } else if mc_is_scalar(dty) {
                        mc_load_scalar_at(R_X0, R_X1, 0, ft);
                        mc_store_scalar_at(R_X0, R_X29, dslot, dty);
                    } else {
                        mi_add_off(R_X0, R_X29, dslot);
                        mc_emit_memcpy(R_X0, R_X1, mc_type_size(dty));
                    }
                }
                i += 1;
            }
            return;
        }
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
                mi_add_off(R_X0, R_X29, dslot);
                mi_add_off(R_X1, R_X29, tup_slot + off);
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
            let init = if i < vd.inits_len { g_ast_node_ids[(vd.inits_off + i) as i64] } else { NO_ID };
            if dvid < g_mc_var_kind.len && g_mc_var_kind[dvid as i64] == 4 {
                let dreg = g_mc_var_off[dvid as i64] as u32;
                if init != NO_ID {
                    mc_eval_scalar_to(init, dty, dreg);
                    if dty != NO_ID && g_ast_types[dty as i64].kind == TY_INT {
                        mc_narrow_int(dreg, g_ast_types[dty as i64].storage);
                    }
                } else {
                    mi_mov_zero(dreg);
                }
            } else {
                let dslot = mc_ensure_local_slot(dvid);
                if init != NO_ID {
                    mc_eval_into(init, dty, dslot);
                } else {
                    mi_add_off(R_X0, R_X29, dslot);
                    mc_emit_zero(R_X0, mc_type_size(dty));
                }
            }
            i += 1;
        }
        return;
    }

    if k == NK_ASSIGN {
        let pointee = (g_tc_nflags[nid as i64] & TCNF_ASSIGN_POINTEE) != 0;
        // Fast in-register assignment & compound assignment (+=, -=, *=, etc.)!
        if !pointee && n.op != TK_DOTASSIGN && n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let lvid = g_tc_nsym[n.a as i64];
            if lvid != NO_ID && lvid < g_mc_var_kind.len && g_mc_var_kind[lvid as i64] == 4 {
                let lreg = g_mc_var_off[lvid as i64] as u32;
                let l_ty = g_tc_vars[lvid as i64].type_id;
                let is_int = l_ty != NO_ID && g_ast_types[l_ty as i64].kind == TY_INT;
                if n.op == TK_ASSIGN {
                    mc_eval_scalar_to(n.b, l_ty, lreg);
                    if is_int { mc_narrow_int(lreg, g_ast_types[l_ty as i64].storage); }
                    return;
                }
                let rhs_want = if n.op == TK_SHLEQ || n.op == TK_SHREQ { tc_get_node_ty(n.b) } else { l_ty };
                if mc_is_flt(l_ty) {
                    mc_eval_scalar(n.b, l_ty);
                    mi_flt_arith(n.op, mc_is_f32(l_ty), lreg, lreg, R_X0);
                    return;
                }
                let is_signed = is_int && mc_int_signed(g_ast_types[l_ty as i64].storage);
                let rc_ok, rc_val = mc_try_const_i64(n.b, rhs_want);
                let rreg = mc_try_reg_var(n.b, rhs_want);
                if rc_ok {
                    if n.op == TK_PLUSEQ && rc_val >= -4095 && rc_val <= 4095 {
                        if rc_val >= 0 { mi_add_imm(lreg, lreg, rc_val as u32); }
                        else { mi_sub_imm(lreg, lreg, (-rc_val) as u32); }
                        if is_int { mc_narrow_int(lreg, g_ast_types[l_ty as i64].storage); }
                        return;
                    }
                    if n.op == TK_MINUSEQ && rc_val >= -4095 && rc_val <= 4095 {
                        if rc_val >= 0 { mi_sub_imm(lreg, lreg, rc_val as u32); }
                        else { mi_add_imm(lreg, lreg, (-rc_val) as u32); }
                        if is_int { mc_narrow_int(lreg, g_ast_types[l_ty as i64].storage); }
                        return;
                    }
                    let sh_mask = ((1 as i64) << mc_int_shift_mask_bits(l_ty)) - 1;
                    if n.op == TK_SHLEQ && rc_val >= 0 {
                        let sh = (rc_val & sh_mask) as u32;
                        if sh > 0 { mi_lsl_imm(lreg, lreg, sh); }
                        if is_int { mc_narrow_int(lreg, g_ast_types[l_ty as i64].storage); }
                        return;
                    }
                    if n.op == TK_SHREQ && rc_val >= 0 {
                        let sh = (rc_val & sh_mask) as u32;
                        if sh > 0 {
                            if is_signed { mi_asr_imm(lreg, lreg, sh); }
                            else { mi_lsr_imm(lreg, lreg, sh); }
                        }
                        if is_int { mc_narrow_int(lreg, g_ast_types[l_ty as i64].storage); }
                        return;
                    }
                }
                var rhs_r: u32 = R_X0;
                if rreg >= 0 { rhs_r = rreg as u32; } else { mc_eval_scalar(n.b, rhs_want); }
                if n.op == TK_PLUSEQ { mi_add_reg(lreg, lreg, rhs_r); }
                else if n.op == TK_MINUSEQ { mi_sub_reg(lreg, lreg, rhs_r); }
                else if n.op == TK_MULEQ { mi_mul(lreg, lreg, rhs_r); }
                else if n.op == TK_DIVEQ || n.op == TK_MODEQ {
                    mc_emit_divmod(n.op == TK_MODEQ, is_signed, lreg, lreg, rhs_r);
                } else if n.op == TK_ANDEQ { mi_and_reg(lreg, lreg, rhs_r); }
                else if n.op == TK_OREQ { mi_orr_reg(lreg, lreg, rhs_r); }
                else if n.op == TK_XOREQ { mi_eor_reg(lreg, lreg, rhs_r); }
                else if n.op == TK_SHLEQ { mc_emit_var_shift(TK_SHL, is_signed, l_ty, lreg, lreg, rhs_r); }
                else if n.op == TK_SHREQ { mc_emit_var_shift(TK_SHR, is_signed, l_ty, lreg, lreg, rhs_r); }
                if is_int { mc_narrow_int(lreg, g_ast_types[l_ty as i64].storage); }
                return;
            }
        }
        let l_ty = mc_eval_addr(n.a, pointee || n.op != TK_DOTASSIGN);
        let addr_slot = mc_alloc_slot(8, 8);
        mi_st_mem(R_X0, R_X29, addr_slot, 8);
        if n.op == TK_ASSIGN || n.op == TK_DOTASSIGN {
            let sz = mc_type_size(l_ty);
            if mc_is_scalar(l_ty) {
                mc_eval_scalar(n.b, l_ty);
                mi_ld_mem(R_X1, R_X29, addr_slot, 8, false);
                mc_store_scalar_at(R_X0, R_X1, 0, l_ty);
            } else {
                let tmp = mc_alloc_slot(sz, mc_type_align(l_ty));
                mc_eval_into(n.b, l_ty, tmp);
                mi_ld_mem(R_X0, R_X29, addr_slot, 8, false);
                mi_add_off(R_X1, R_X29, tmp);
                mc_emit_memcpy(R_X0, R_X1, sz);
            }
            return;
        }
        // Compound assignment (+=, -=, *=, /=, %=, &=, |=, ^=, <<=, >>=)
        if !mc_is_scalar(l_ty) && g_ast_types[l_ty as i64].kind == TY_STRUCT {
            let sz = mc_type_size(l_ty);
            let al = mc_type_align(l_ty);
            let sa = mc_alloc_slot(sz, al);
            mi_add_off(R_X0, R_X29, sa);
            mi_ld_mem(R_X1, R_X29, addr_slot, 8, false);
            mc_emit_memcpy(R_X0, R_X1, sz);
            let tb_raw = tc_get_node_ty(n.b);
            let tb = if tb_raw != NO_ID && g_ast_types[tb_raw as i64].kind == TY_REF { g_ast_types[tb_raw as i64].sub } else { tb_raw };
            let b_sc = tb != NO_ID && mc_is_scalar(tb);
            let leaf_ty = if b_sc { mc_struct_leaf_scalar_ty(l_ty) } else { NO_ID };
            let sb = if b_sc { mc_alloc_slot(8, 8) } else { mc_alloc_slot(sz, al) };
            if b_sc {
                let want_b = if leaf_ty != NO_ID { leaf_ty } else { tb };
                mc_eval_scalar(n.b, want_b);
                mc_store_scalar_at(R_X0, R_X29, sb, want_b);
            } else {
                mc_eval_into(n.b, l_ty, sb);
            }
            if g_mc_failed { return; }
            let dst_t = mc_alloc_slot(sz, al);
            mi_add_off(R_X0, R_X29, dst_t);
            mc_emit_zero(R_X0, sz);
            mc_emit_struct_binop_at(dst_t, sa, sb, 0, l_ty, n.op, false, b_sc, n.fileidx, n.line);
            if g_mc_failed { return; }
            mi_ld_mem(R_X0, R_X29, addr_slot, 8, false);
            mi_add_off(R_X1, R_X29, dst_t);
            mc_emit_memcpy(R_X0, R_X1, sz);
            return;
        }
        mc_eval_scalar(n.b, if n.op == TK_SHLEQ || n.op == TK_SHREQ { tc_get_node_ty(n.b) } else { l_ty });
        mi_mov(R_X1, R_X0);
        mi_ld_mem(R_X2, R_X29, addr_slot, 8, false);
        mc_load_scalar_at(R_X0, R_X2, 0, l_ty);
        if mc_is_flt(l_ty) {
            mi_flt_arith(n.op, mc_is_f32(l_ty), R_X0, R_X0, R_X1);
        } else {
            let is_signed = g_ast_types[l_ty as i64].kind == TY_INT && mc_int_signed(g_ast_types[l_ty as i64].storage);
            if n.op == TK_PLUSEQ { mi_add_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_MINUSEQ { mi_sub_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_MULEQ { mi_mul(R_X0, R_X0, R_X1); }
            else if n.op == TK_DIVEQ || n.op == TK_MODEQ {
                mc_emit_divmod(n.op == TK_MODEQ, is_signed, R_X0, R_X0, R_X1);
            } else if n.op == TK_ANDEQ { mi_and_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_OREQ { mi_orr_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_XOREQ { mi_eor_reg(R_X0, R_X0, R_X1); }
            else if n.op == TK_SHLEQ { mc_emit_var_shift(TK_SHL, is_signed, l_ty, R_X0, R_X0, R_X1); }
            else if n.op == TK_SHREQ { mc_emit_var_shift(TK_SHR, is_signed, l_ty, R_X0, R_X0, R_X1); }
            mc_narrow_int(R_X0, g_ast_types[l_ty as i64].storage);
        }
        mi_ld_mem(R_X2, R_X29, addr_slot, 8, false);
        mc_store_scalar_at(R_X0, R_X2, 0, l_ty);
        return;
    }

    if k == NK_INCDEC {
        if n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_IDENT {
            let lvid = g_tc_nsym[n.a as i64];
            if lvid != NO_ID && lvid < g_mc_var_kind.len && g_mc_var_kind[lvid as i64] == 4 {
                let lreg = g_mc_var_off[lvid as i64] as u32;
                let l_ty = g_tc_vars[lvid as i64].type_id;
                if n.op == TK_INC { mi_add_imm(lreg, lreg, 1); }
                else { mi_sub_imm(lreg, lreg, 1); }
                if l_ty != NO_ID && g_ast_types[l_ty as i64].kind == TY_INT {
                    mc_narrow_int(lreg, g_ast_types[l_ty as i64].storage);
                }
                return;
            }
        }
        let l_ty = mc_eval_addr(n.a, true);
        mi_mov(R_X2, R_X0);
        mc_load_scalar_at(R_X0, R_X2, 0, l_ty);
        if n.op == TK_INC { mi_add_imm(R_X0, R_X0, 1); }
        else { mi_sub_imm(R_X0, R_X0, 1); }
        mc_narrow_int(R_X0, g_ast_types[l_ty as i64].storage);
        mc_store_scalar_at(R_X0, R_X2, 0, l_ty);
        return;
    }

    if k == NK_WHILE {
        // Loop inversion (cond at latch: 1 branch/iter instead of 2) + ARM64 large-constant bound hoisting!
        let body_lbl = mi_new_label();
        let cond_lbl = mi_new_label();
        let end_lbl = mi_new_label();
        var hoisted_reg: u32 = 0;
        var has_hoist = false;
        var hoist_lreg: u32 = 0;
        var hoist_cc:   u32 = 0;
        if !mi_is_x64() && g_mc_temp_reg_cur < g_mc_temp_reg_lim &&
           n.a != NO_ID && g_ast_nodes[n.a as i64].kind == NK_BINARY {
            let cn = g_ast_nodes[n.a as i64];
            if cn.op == TK_LT || cn.op == TK_LTEQ || cn.op == TK_GT || cn.op == TK_GTEQ || cn.op == TK_EQ || cn.op == TK_NEQ {
                let op_ty = tc_get_node_ty(cn.a);
                if op_ty != NO_ID && !mc_is_flt(op_ty) && g_ast_types[op_ty as i64].kind == TY_INT {
                    let lr = mc_try_reg_var(cn.a, op_ty);
                    let cok, cval = mc_try_const_i64(cn.b, op_ty);
                    if lr >= 0 && cok && (cval < 0 || cval > 4095) {
                        let is_s = mc_int_signed(g_ast_types[op_ty as i64].storage);
                        hoist_cc = if cn.op == TK_EQ { CC_EQ }
                                   else if cn.op == TK_NEQ { CC_NE }
                                   else if cn.op == TK_LT { if is_s { CC_LT } else { CC_LO } }
                                   else if cn.op == TK_LTEQ { if is_s { CC_LE } else { CC_LS } }
                                   else if cn.op == TK_GT { if is_s { CC_GT } else { CC_HI } }
                                   else { if is_s { CC_GE } else { CC_HS } };
                        hoist_lreg = lr as u32;
                        hoisted_reg = g_mc_temp_reg_cur;
                        g_mc_temp_reg_cur += 1;
                        has_hoist = true;
                        mi_mov_i64(hoisted_reg, cval);
                    }
                }
            }
        }
        let dbase = g_mc_defers.len;
        g_mc_scopes.push(McScope { kind: MC_SC_LOOP, brk_lbl: end_lbl, cnt_lbl: cond_lbl, defer_base: dbase });
        mi_b_lbl(cond_lbl);
        mi_bind_label(body_lbl);
        mc_lower_block(n.b, false, NO_ID, 0);
        mi_bind_label(cond_lbl);
        if has_hoist {
            mi_cmp_reg(hoist_lreg, hoisted_reg);
            mi_bcond_lbl(hoist_cc, body_lbl);
            g_mc_temp_reg_cur -= 1;
        } else {
            mc_emit_branch(n.a, body_lbl, true);
        }
        mi_bind_label(end_lbl);
        g_mc_scopes.pop_n(1);
        return;
    }

    if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let vdef = g_tc_nsym[nid as i64];
        let idxdef = if n.b < g_tc_for_idx.len { g_tc_for_idx[n.b as i64] } else { NO_ID };
        let ik = g_tc_naux[nid as i64] as u8;
        let top_lbl = mi_new_label();
        let step_lbl = mi_new_label();
        let end_lbl = mi_new_label();

        if ik == IK_RANGE || ik == IK_COUNT {
            let is_rng = g_ast_nodes[fd.iter as i64].kind == NK_RANGEEXPR;
            let ct = tc_get_node_ty(fd.iter);
            let is_signed = ct != NO_ID && g_ast_types[ct as i64].kind == TY_INT &&
                            mc_int_signed(g_ast_types[ct as i64].storage);
            let ctr_in_reg = vdef != NO_ID && vdef < g_mc_var_kind.len && g_mc_var_kind[vdef as i64] == 4;
            let ix_in_reg = idxdef != NO_ID && idxdef < g_mc_var_kind.len && g_mc_var_kind[idxdef as i64] == 4;
            let ctr_reg: u32 = if ctr_in_reg { g_mc_var_off[vdef as i64] as u32 } else { 0 };
            let ix_reg:  u32 = if ix_in_reg { g_mc_var_off[idxdef as i64] as u32 } else { 0 };
            let ctr_slot = if ctr_in_reg { 0 } else if vdef != NO_ID { mc_ensure_local_slot(vdef) } else { mc_alloc_slot(8, 8) };
            let ix_slot = if idxdef == NO_ID || ix_in_reg { 0 } else { mc_ensure_local_slot(idxdef) };
            var end_in_reg = false;
            var end_reg:  u32 = 0;
            var end_slot: i64 = 0;
            if g_mc_temp_reg_cur < g_mc_temp_reg_lim {
                end_in_reg = true;
                end_reg = g_mc_temp_reg_cur;
                g_mc_temp_reg_cur += 1;
            } else {
                end_slot = mc_alloc_slot(8, 8);
            }
            if is_rng {
                if ctr_in_reg { mc_eval_scalar_to(g_ast_nodes[fd.iter as i64].a, ct, ctr_reg); }
                else { mc_eval_scalar(g_ast_nodes[fd.iter as i64].a, ct); mi_st_mem(R_X0, R_X29, ctr_slot, 8); }
                if end_in_reg { mc_eval_scalar_to(g_ast_nodes[fd.iter as i64].b, ct, end_reg); }
                else { mc_eval_scalar(g_ast_nodes[fd.iter as i64].b, ct); mi_st_mem(R_X0, R_X29, end_slot, 8); }
            } else {
                if ctr_in_reg { mi_mov_zero(ctr_reg); }
                else { mi_st_mem(R_XZR, R_X29, ctr_slot, 8); }
                if end_in_reg { mc_eval_scalar_to(fd.iter, ct, end_reg); }
                else { mc_eval_scalar(fd.iter, ct); mi_st_mem(R_X0, R_X29, end_slot, 8); }
            }
            if idxdef != NO_ID {
                if ix_in_reg { mi_mov_zero(ix_reg); }
                else { mi_st_mem(R_XZR, R_X29, ix_slot, 8); }
            }
            let dbase = g_mc_defers.len;
            g_mc_scopes.push(McScope { kind: MC_SC_LOOP, brk_lbl: end_lbl, cnt_lbl: step_lbl, defer_base: dbase });
            // Rotated for-loop: single entry guard + single back-edge conditional branch per iteration!
            let cmp_l0 = if ctr_in_reg { ctr_reg } else { mi_ld_mem(R_X0, R_X29, ctr_slot, 8, false); R_X0 };
            let cmp_r0 = if end_in_reg { end_reg } else { mi_ld_mem(R_X1, R_X29, end_slot, 8, false); R_X1 };
            mi_cmp_reg(cmp_l0, cmp_r0);
            mi_bcond_lbl(if is_signed { CC_GE } else { CC_HS }, end_lbl);
            mi_bind_label(top_lbl);
            mc_lower_block(fd.body, false, NO_ID, 0);
            mi_bind_label(step_lbl);
            var cmp_l1: u32 = ctr_reg;
            if ctr_in_reg {
                mi_add_imm(ctr_reg, ctr_reg, 1);
            } else {
                mi_ld_mem(R_X0, R_X29, ctr_slot, 8, false);
                mi_add_imm(R_X0, R_X0, 1);
                mi_st_mem(R_X0, R_X29, ctr_slot, 8);
                cmp_l1 = R_X0;
            }
            if idxdef != NO_ID {
                if ix_in_reg {
                    mi_add_imm(ix_reg, ix_reg, 1);
                } else {
                    mi_ld_mem(R_X2, R_X29, ix_slot, 8, true);
                    mi_add_imm(R_X2, R_X2, 1);
                    mi_st_mem(R_X2, R_X29, ix_slot, 8);
                }
            }
            let cmp_r1 = if end_in_reg { end_reg } else { mi_ld_mem(R_X1, R_X29, end_slot, 8, false); R_X1 };
            mi_cmp_reg(cmp_l1, cmp_r1);
            mi_bcond_lbl(if is_signed { CC_LT } else { CC_LO }, top_lbl);
            mi_bind_label(end_lbl);
            g_mc_scopes.pop_n(1);
            if end_in_reg { g_mc_temp_reg_cur -= 1; }
            return;
        }

        // Array / Slice iteration
        let base_ty = mc_eval_addr(fd.iter, true);
        let elem_ty = g_ast_types[base_ty as i64].sub;
        let esz = mc_type_size(elem_ty);
        mc_load_view_from_addr(R_X0, base_ty);
        let p_slot = mc_alloc_slot(8, 8);
        let l_slot = mc_alloc_slot(8, 8);
        let i_in_reg = idxdef != NO_ID && idxdef < g_mc_var_kind.len && g_mc_var_kind[idxdef as i64] == 4;
        let i_reg: u32 = if i_in_reg { g_mc_var_off[idxdef as i64] as u32 } else { 0 };
        let i_slot = if i_in_reg { 0 } else if idxdef != NO_ID { mc_ensure_local_slot(idxdef) } else { mc_alloc_slot(8, 8) };
        mi_st_mem(R_X0, R_X29, p_slot, 8);
        mi_st_mem(R_X1, R_X29, l_slot, 8);
        if i_in_reg { mi_mov_zero(i_reg); } else { mi_st_mem(R_XZR, R_X29, i_slot, 8); }
        let v_slot = if vdef != NO_ID { mc_ensure_local_slot(vdef) } else { 0 };
        let v_is_ref = vdef != NO_ID && g_ast_types[g_tc_vars[vdef as i64].type_id as i64].kind == TY_REF;

        let dbase = g_mc_defers.len;
        g_mc_scopes.push(McScope { kind: MC_SC_LOOP, brk_lbl: end_lbl, cnt_lbl: step_lbl, defer_base: dbase });
        mi_bind_label(top_lbl);
        let iv_r = if i_in_reg { i_reg } else { mi_ld_mem(R_X0, R_X29, i_slot, 8, true); R_X0 };
        mi_ld_mem(R_X1, R_X29, l_slot, 8, true);
        mi_cmp_reg(iv_r, R_X1);
        mi_bcond_lbl(CC_GE, end_lbl);
        if vdef != NO_ID {
            let sh = mc_pow2_shift(esz);
            mi_ld_mem(R_X1, R_X29, p_slot, 8, false);
            if sh >= 0 {
                mi_add_reg_lsl(R_X1, R_X1, iv_r, sh as u32);
            } else {
                mi_mov_i64(R_X2, esz);
                mi_madd(R_X1, iv_r, R_X2, R_X1);
            }
            if v_is_ref {
                mi_st_mem(R_X1, R_X29, v_slot, 8);
            } else {
                mi_add_off(R_X0, R_X29, v_slot);
                mc_emit_memcpy(R_X0, R_X1, esz);
            }
        }
        mc_lower_block(fd.body, false, NO_ID, 0);
        mi_bind_label(step_lbl);
        if i_in_reg {
            mi_add_imm(i_reg, i_reg, 1);
        } else {
            mi_ld_mem(R_X0, R_X29, i_slot, 8, true);
            mi_add_imm(R_X0, R_X0, 1);
            mi_st_mem(R_X0, R_X29, i_slot, 8);
        }
        mi_b_lbl(top_lbl);
        mi_bind_label(end_lbl);
        g_mc_scopes.pop_n(1);
        return;
    }

    if k == NK_RETURN {
        let target_fn = g_tc_naux[nid as i64];
        let is_from = n.text.len > 0;
        let is_err_ret = is_from || (n.flags & NF_FLAG1) != 0;
        var si = g_mc_scopes.len - 1;
        while si >= 0 {
            if g_mc_scopes[si].kind == MC_SC_IB && g_mc_scopes[si].ib_fn == target_fn {
                let keep_x0 = n.b > 0 && g_mc_scopes[si].val_ty != NO_ID && g_mc_scopes[si].val_slot == 0;
                if n.b > 0 && g_mc_scopes[si].is_tail_ib && g_mc_defers.len == 0 {
                    if mc_try_emit_self_tco(g_ast_node_ids[n.a as i64]) { return; }
                }
                if n.b > 0 && g_mc_scopes[si].val_ty != NO_ID {
                    let prev_t = g_mc_in_tail_pos;
                    g_mc_in_tail_pos = g_mc_scopes[si].is_tail_ib && g_mc_defers.len == 0;
                    mc_eval_into(g_ast_node_ids[n.a as i64], g_mc_scopes[si].val_ty, g_mc_scopes[si].val_slot);
                    g_mc_in_tail_pos = prev_t;
                }
                if g_mc_defers.len > g_mc_scopes[si].defer_base {
                    if keep_x0 {
                        let rs = mc_alloc_slot(8, 8);
                        mi_st_mem(R_X0, R_X29, rs, 8);
                        mc_emit_defers_down_to(g_mc_scopes[si].defer_base, is_err_ret);
                        mi_ld_mem(R_X0, R_X29, rs, 8, false);
                    } else {
                        mc_emit_defers_down_to(g_mc_scopes[si].defer_base, is_err_ret);
                    }
                }
                mi_b_lbl(g_mc_scopes[si].brk_lbl);
                return;
            }
            si -= 1;
        }
        let sp = g_tc_specs[g_mc_cur_spec as i64];
        if is_from && target_fn != NO_ID && target_fn != sp.fn_id {
            mc_fail(n.fileidx, n.line, "non-local 'return ... from' across non-inlined call not yet implemented in native backend");
            return;
        }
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
                    mi_ld_mem(R_X0, R_X29, g_mc_cur_ret_slot, 8, false);
                    if off != 0 { mi_add_off(R_X0, R_X0, off); }
                    mi_add_off(R_X1, R_X29, tmp);
                    mc_emit_memcpy(R_X0, R_X1, sz);
                    off += sz;
                    ri += 1;
                }
            } else if sp.rets_len == 1 {
                let r0 = g_tc_type_ids[sp.rets_off as i64];
                let ret_expr = g_ast_node_ids[n.a as i64];
                if mc_try_emit_self_tco(ret_expr) { return; }
                let prev_t = g_mc_in_tail_pos;
                g_mc_in_tail_pos = g_mc_defers.len == 0;
                mc_eval_scalar(ret_expr, r0);
                g_mc_in_tail_pos = prev_t;
                if g_mc_defers.len > 0 {
                    let ret_save = mc_alloc_slot(8, 8);
                    mi_st_mem(R_X0, R_X29, ret_save, 8);
                    mc_emit_defers_down_to(0, is_err_ret);
                    mi_ld_mem(R_X0, R_X29, ret_save, 8, false);
                }
                mi_b_lbl(g_mc_cur_epilogue);
                return;
            }
        }
        mc_emit_defers_down_to(0, is_err_ret);
        mi_b_lbl(g_mc_cur_epilogue);
        return;
    }

    if k == NK_BREAK || k == NK_CONTINUE {
        var si = g_mc_scopes.len - 1;
        while si >= 0 {
            if g_mc_scopes[si].kind == MC_SC_LOOP || (k == NK_BREAK && g_mc_scopes[si].kind == MC_SC_BLOCK) {
                let keep_x0 = k == NK_BREAK && n.a != NO_ID && g_mc_scopes[si].val_ty != NO_ID && g_mc_scopes[si].val_slot == 0;
                if k == NK_BREAK && n.a != NO_ID && g_mc_scopes[si].val_ty != NO_ID {
                    mc_eval_into(n.a, g_mc_scopes[si].val_ty, g_mc_scopes[si].val_slot);
                }
                if g_mc_defers.len > g_mc_scopes[si].defer_base {
                    if keep_x0 {
                        let rs = mc_alloc_slot(8, 8);
                        mi_st_mem(R_X0, R_X29, rs, 8);
                        mc_emit_defers_down_to(g_mc_scopes[si].defer_base);
                        mi_ld_mem(R_X0, R_X29, rs, 8, false);
                    } else {
                        mc_emit_defers_down_to(g_mc_scopes[si].defer_base);
                    }
                }
                mi_b_lbl(if k == NK_BREAK { g_mc_scopes[si].brk_lbl } else { g_mc_scopes[si].cnt_lbl });
                return;
            }
            si -= 1;
        }
        return;
    }

    if k == NK_PROVE_BY || k == NK_REVEAL || k == NK_BROADCAST_USE { return; }
    if k == NK_BLOCK {
        if (n.flags & NF_FLAG6) != 0 { return; }
        mc_lower_block(nid, false, NO_ID, 0);
        return;
    }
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

fn mc_patch_prologue_frame(patch_off: u32, frame_bytes: i64, save_cnt: i64 = 0) {
    if mi_is_x64() {
        let saved_bytes = save_cnt * 8;
        let extra = mc_align_up(frame_bytes, 16) - saved_bytes;
        x64_patch_sub_rsp_or_nop(patch_off, extra as i32);
        return;
    }
    let saved_bytes = save_cnt * 16;
    let extra = if frame_bytes > saved_bytes { mc_align_up(frame_bytes - saved_bytes, 16) } else { 0 };
    if extra == 0 {
        g_mc_code[patch_off as i64] = 0xD503201F;
        g_mc_code[(patch_off + 1) as i64] = 0xD503201F;
        g_mc_code[(patch_off + 2) as i64] = 0xD503201F;
        return;
    }
    if extra <= 4095 {
        g_mc_code[patch_off as i64] = 0xD10003FF | (((extra as u32) & 0xFFF) << 10); // SUB sp, sp, #extra
        g_mc_code[(patch_off + 1) as i64] = 0xD503201F;
        g_mc_code[(patch_off + 2) as i64] = 0xD503201F;
        return;
    }
    let aligned = extra as u32;
    let lo = aligned & 0xFFFF;
    let hi = (aligned >> 16) & 0xFFFF;
    g_mc_code[patch_off as i64] = 0xD2800000 | (lo << 5) | R_X16;
    g_mc_code[(patch_off + 1) as i64] = 0xF2A00000 | (hi << 5) | R_X16;
}

// On ARM64: save_cnt = number of register pairs (X19..X28).
// On x86_64: save_cnt = number of callee-saved regs (0..5: RBX, R12, R13, R14, R15) saved via PUSH/POP.
fn mc_emit_prologue(save_cnt: i64 = 0) -> u32 {
    if mi_is_x64() {
        x64_push(X64_RBP);
        x64_mov_rr(X64_RBP, X64_RSP);
        var k: i64 = 0;
        while k < save_cnt {
            x64_push(mi_xr((19 + k) as u32));
            k += 1;
        }
        return x64_sub_rsp_imm32_patchable();
    }
    a64_stp_pre(R_X29, R_X30, R_SP, -16);
    a64_mov_sp(R_X29, R_SP);
    var p: i64 = 0;
    while p < save_cnt {
        let r1 = (19 + p * 2) as u32;
        let r2 = (20 + p * 2) as u32;
        a64_stp_pre(r1, r2, R_SP, -16);
        p += 1;
    }
    let movz_pc = mc_pc();
    a64_movz(R_X16, 0, 0);
    a64_movk(R_X16, 0, 1);
    mc_emit(0xCB3063FF); // SUB sp, sp, x16 (UXTX)
    movz_pc
}

fn mc_emit_epilogue(ep_lbl: u32, save_cnt: i64 = 0) {
    mi_bind_label(ep_lbl);
    if mi_is_x64() {
        let saved_bytes = save_cnt * 8;
        let extra = mc_align_up(g_mc_frame_bytes, 16) - saved_bytes;
        if extra > 0 {
            if save_cnt == 0 { x64_mov_rr(X64_RSP, X64_RBP); }
            else { x64_lea_disp(X64_RSP, X64_RBP, -saved_bytes); }
        }
        var k = save_cnt;
        while k > 0 {
            k -= 1;
            x64_pop(mi_xr((19 + k) as u32));
        }
        x64_pop(X64_RBP);
        x64_ret();
        return;
    }
    let saved_bytes = save_cnt * 16;
    if g_mc_frame_bytes > saved_bytes {
        if saved_bytes == 0 {
            a64_mov_sp(R_SP, R_X29);
        } else {
            a64_sub_imm(R_SP, R_X29, saved_bytes as u32, false);
        }
    }
    var p = save_cnt;
    while p > 0 {
        p -= 1;
        let r1 = (19 + p * 2) as u32;
        let r2 = (20 + p * 2) as u32;
        a64_ldp_post(r1, r2, R_SP, 16);
    }
    a64_ldp_post(R_X29, R_X30, R_SP, 16);
    a64_ret();
}

fn mc_lower_spec(sp_id: u32) {
    let sp = g_tc_specs[sp_id as i64];
    let lbl = g_mc_spec_lbl[sp_id as i64];
    mi_bind_label(lbl);

    g_mc_cur_spec = sp_id;
    g_mc_cur_epilogue = mi_new_label();
    g_mc_scopes.clear();
    g_mc_defers.clear();
    g_mc_defer_is_err.clear();

    // Plan callee-saved scalar register allocation (X19..X28 on ARM64; RBX/R12..R15 on x86_64)
    // with exact needed temp count and disjoint sibling NK_INLINEBLOCK register slot reuse!
    g_mc_reg_cands.clear();
    g_mc_cand_ib_id.clear();
    g_mc_need_cs_temps = 0;
    g_mc_scratch_depth = 0;
    g_mc_cur_ib_id = 0;
    g_mc_next_ib_id = 1;
    g_mc_ib_depth = 0;
    g_mc_ib_has_defer = false;
    g_mc_bin_depth = 0;
    g_mc_in_tail_pos = false;
    var pi: u32 = 0;
    while pi < sp.params_len {
        mc_add_reg_cand(g_tc_var_ids[(sp.params_off + pi) as i64]);
        pi += 1;
    }
    g_mc_fn_has_calls = mc_scan_reg_safety(sp.body, false);
    let max_cs = mi_max_cs_regs();
    var want_temps = g_mc_need_cs_temps;
    let max_t: i64 = if mi_is_x64() { 1 } else { 2 };
    if want_temps > max_t { want_temps = max_t; }
    let max_var_regs: i64 = max_cs - want_temps;
    // Pass A: assign function-wide (ib_id == 0) register candidates
    var n_base_regs: i64 = 0;
    var ci:          i64 = 0;
    while ci < g_mc_reg_cands.len && n_base_regs < max_var_regs {
        let vid = g_mc_reg_cands[ci];
        if g_mc_cand_ib_id[ci] == 0 && g_mc_var_badreg[vid as i64] == 0 {
            g_mc_var_kind[vid as i64] = 4;
            g_mc_var_off[vid as i64] = 19 + n_base_regs;
            n_base_regs += 1;
        }
        ci += 1;
    }
    // Pass B: assign disjoint sibling NK_INLINEBLOCK candidates reusing slots starting at n_base_regs!
    var max_ib_used: i64 = 0;
    var bid:         i32 = 1;
    while bid < g_mc_next_ib_id {
        var ib_used: i64 = 0;
        ci = 0;
        while ci < g_mc_reg_cands.len && (n_base_regs + ib_used) < max_var_regs {
            let vid = g_mc_reg_cands[ci];
            if g_mc_cand_ib_id[ci] == bid && g_mc_var_badreg[vid as i64] == 0 {
                g_mc_var_kind[vid as i64] = 4;
                g_mc_var_off[vid as i64] = 19 + n_base_regs + ib_used;
                ib_used += 1;
            }
            ci += 1;
        }
        if ib_used > max_ib_used { max_ib_used = ib_used; }
        bid += 1;
    }
    let n_var_regs = n_base_regs + max_ib_used;
    var total_regs = n_var_regs + want_temps;
    if total_regs > max_cs { total_regs = max_cs; }
    let save_cnt = if mi_is_x64() { total_regs } else { (total_regs + 1) / 2 };
    g_mc_save_pairs = save_cnt;
    g_mc_temp_reg_cur = (19 + n_var_regs) as u32;
    g_mc_temp_reg_lim = (19 + (if mi_is_x64() { total_regs } else { save_cnt * 2 })) as u32;
    g_mc_frame_bytes = if mi_is_x64() { save_cnt * 8 } else { save_cnt * 16 };
    g_mc_cur_tail_lbl = mi_new_label();

    let patch_off = mc_emit_prologue(save_cnt);

    let needs_sret = sp.rets_len > 1 || (sp.rets_len == 1 && !mc_is_scalar(g_tc_type_ids[sp.rets_off as i64]));
    if needs_sret {
        g_mc_cur_ret_slot = mc_alloc_slot(8, 8);
        mi_st_mem(R_X8, R_X29, g_mc_cur_ret_slot, 8);
    }

    let max_reg = mi_max_reg_args();
    var saved_ptrs: i64[>..] = [];
    for _ in 0..(sp.params_len as i64) { saved_ptrs.push(0); }
    // Pass 1: save register-passed parameters & materialize stack-passed scalar parameters
    pi = 0;
    while pi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pty = g_tc_vars[pvid as i64].type_id;
        let is_reg_arg = pi < max_reg;
        let stk_off: i64 = 16 + ((pi - max_reg) as i64) * 8;
        if mc_is_scalar(pty) {
            if g_mc_var_kind[pvid as i64] == 4 {
                let preg = g_mc_var_off[pvid as i64] as u32;
                if is_reg_arg { mi_mov(preg, pi); }
                else { mi_ld_mem(preg, R_X29, stk_off, 8, false); }
                if pty != NO_ID && g_ast_types[pty as i64].kind == TY_INT {
                    mc_narrow_int(preg, g_ast_types[pty as i64].storage);
                }
            } else {
                let slot = mc_ensure_local_slot(pvid);
                if is_reg_arg {
                    mi_st_mem(pi, R_X29, slot, 8);
                } else {
                    mi_ld_mem(R_X9, R_X29, stk_off, 8, false);
                    mi_st_mem(R_X9, R_X29, slot, 8);
                }
            }
        } else {
            let ps = mc_alloc_slot(8, 8);
            saved_ptrs[pi as i64] = ps;
            if is_reg_arg {
                mi_st_mem(pi, R_X29, ps, 8);
            } else {
                mi_ld_mem(R_X9, R_X29, stk_off, 8, false);
                mi_st_mem(R_X9, R_X29, ps, 8);
            }
        }
        pi += 1;
    }
    // Pass 2: copy aggregate parameters from caller pointers into local frame slots
    pi = 0;
    while pi < sp.params_len {
        let pvid = g_tc_var_ids[(sp.params_off + pi) as i64];
        let pty = g_tc_vars[pvid as i64].type_id;
        if !mc_is_scalar(pty) {
            let sz = mc_type_size(pty);
            let slot = mc_ensure_local_slot(pvid);
            mi_add_off(R_X0, R_X29, slot);
            mi_ld_mem(R_X1, R_X29, saved_ptrs[pi as i64], 8, false);
            mc_emit_memcpy(R_X0, R_X1, sz);
        }
        pi += 1;
    }

    mi_bind_label(g_mc_cur_tail_lbl);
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
                    if !mc_try_emit_self_tco(bn.c) {
                        g_mc_in_tail_pos = g_mc_defers.len == 0;
                        mc_eval_scalar(bn.c, r0);
                        g_mc_in_tail_pos = false;
                        if g_mc_defers.len > 0 {
                            let rs = mc_alloc_slot(8, 8);
                            mi_st_mem(R_X0, R_X29, rs, 8);
                            mc_emit_defers_down_to(0, false);
                            mi_ld_mem(R_X0, R_X29, rs, 8, false);
                        }
                    }
                } else if needs_sret && sp.rets_len == 1 {
                    let r0 = g_tc_type_ids[sp.rets_off as i64];
                    let sz = mc_type_size(r0);
                    let tmp = mc_alloc_slot(sz, mc_type_align(r0));
                    mc_eval_into(bn.c, r0, tmp);
                    mi_ld_mem(R_X0, R_X29, g_mc_cur_ret_slot, 8, false);
                    mi_add_off(R_X1, R_X29, tmp);
                    mc_emit_memcpy(R_X0, R_X1, sz);
                    mc_emit_defers_down_to(0, false);
                } else {
                    mc_lower_stmt(bn.c);
                    mc_emit_defers_down_to(0, false);
                }
            } else {
                mc_emit_defers_down_to(0, false);
            }
        } else {
            mc_lower_stmt(sp.body);
            mc_emit_defers_down_to(0, false);
        }
    }
    mc_emit_epilogue(g_mc_cur_epilogue, save_cnt);
    mc_patch_prologue_frame(patch_off, g_mc_frame_bytes, save_cnt);
}

// Entry point called by selfhost.k when `--backend=native` is selected.
fn comp_native_program(target: u8, ident: const u8[:], bin_out: u8[>..]&, err_out: u8[>..]&) -> bool {
    g_mc_target = target;
    mi_reset();
    g_mc_failed = false;
    g_mc_err.clear();
    g_mc_fallbacks.clear();
    g_mc_var_off.clear();
    g_mc_var_kind.clear();
    g_mc_var_badreg.clear();
    g_mc_reg_cands.clear();
    g_mc_cand_ib_id.clear();
    g_mc_cur_tail_lbl = NO_ID;
    g_mc_scratch_depth = 0;
    g_mc_spec_lbl.clear();
    g_mc_live_specs.clear();
    g_mc_scopes.clear();
    g_mc_defers.clear();
    g_mc_defer_is_err.clear();
    g_mc_call_args.clear();
    g_mc_arg_slots.clear();
    g_mc_arg_is_addr.clear();
    g_mc_arg_tys.clear();

    for _ in 0..g_tc_vars.len {
        g_mc_var_off.push(0);
        g_mc_var_kind.push(0);
        g_mc_var_badreg.push(0);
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

    // Allocate .bss storage for all global variables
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
    mi_bind_label(g_mc_rt_init_globals);
    g_mc_cur_spec = NO_ID;
    g_mc_cur_epilogue = mi_new_label();
    g_mc_frame_bytes = 0;
    let init_patch = mc_emit_prologue(0);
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
                mi_lea_rel(R_X0, REL_BSS, g_mc_var_off[gvid as i64]);
                mi_add_off(R_X1, R_X29, tmp);
                mc_emit_memcpy(R_X0, R_X1, sz);
            }
            i += 1;
        }
    }
    mc_emit_epilogue(g_mc_cur_epilogue, 0);
    mc_patch_prologue_frame(init_patch, g_mc_frame_bytes, 0);

    // Emit every live specialization (in fallback-report mode, audit all specs instead of bailing on first error).
    var any_failed = g_mc_failed;
    for si in 0..g_mc_live_specs.len {
        if g_mc_failed && !g_mc_collect_fallbacks { break; }
        if g_mc_collect_fallbacks { g_mc_failed = false; }
        mc_lower_spec(g_mc_live_specs[si]);
        if g_mc_failed { any_failed = true; }
    }
    g_mc_failed = any_failed;
    if g_mc_failed {
        err_out.append(g_mc_err[..]);
        return false;
    }

    let msp = g_tc_specs[main_sp as i64];
    if target == MC_TGT_MACOS_ARM64 {
        // Process entry point (LC_MAIN)
        g_mc_entry_insn = mc_pc();
        a64_stp_pre(R_X29, R_X30, R_SP, -16);
        a64_mov_sp(R_X29, R_SP);
        a64_bl_lbl(g_mc_rt_init_globals);
        a64_bl_lbl(g_mc_spec_lbl[main_sp as i64]);
        if msp.rets_len == 0 { a64_mov_i64(R_X0, 0); }
        a64_bl_import(g_mc_imp_exit);
        a64_ldp_post(R_X29, R_X30, R_SP, 16);
        a64_ret();
        if !mc_emit_macho_arm64(ident, bin_out) {
            mc_fail(-1, 0, "internal: unresolved branch label during Mach-O assembly");
            err_out.append(g_mc_err[..]);
            return false;
        }
        return true;
    }

    if target == MC_TGT_LINUX_ARM64 {
        // Linux ELF64 AArch64 _start entry (kernel enters with SP 16-byte aligned)
        g_mc_entry_insn = mc_pc();
        a64_movz(R_X29, 0, 0);
        a64_movz(R_X30, 0, 0);
        a64_bl_lbl(g_mc_rt_init_globals);
        a64_bl_lbl(g_mc_spec_lbl[main_sp as i64]);
        if msp.rets_len == 0 { a64_mov_i64(R_X0, 0); }
        a64_bl_import(g_mc_imp_exit);
        a64_ret();
        if !mc_emit_elf_arm64(bin_out) {
            mc_fail(-1, 0, "internal: unresolved branch label during ARM64 ELF64 assembly");
            err_out.append(g_mc_err[..]);
            return false;
        }
        return true;
    }

    if target == MC_TGT_LINUX_X64 {
        // Linux ELF64 _start entry (kernel enters with RSP 16-byte aligned)
        g_x64_entry_off = x64_pc();
        x64_xor_r32_r32(X64_RBP, X64_RBP);
        x64_and_imm(X64_RSP, -16);
        x64_call_lbl(g_mc_rt_init_globals);
        x64_call_lbl(g_mc_spec_lbl[main_sp as i64]);
        if msp.rets_len == 0 { x64_xor_r32_r32(X64_RAX, X64_RAX); }
        x64_mov_rr(X64_RDI, X64_RAX);
        x64_call_import(g_mc_imp_exit);
        x64_ret();
        if !mc_emit_elf_x64(bin_out) {
            mc_fail(-1, 0, "internal: unresolved branch label during ELF64 assembly");
            err_out.append(g_mc_err[..]);
            return false;
        }
        return true;
    }

    // Windows PE32+ entry (loader calls entry so RSP % 16 == 8; sub 40 aligns + 32B shadow space)
    g_x64_entry_off = x64_pc();
    x64_sub_imm(X64_RSP, 40);
    x64_call_lbl(g_mc_rt_init_globals);
    x64_call_lbl(g_mc_spec_lbl[main_sp as i64]);
    if msp.rets_len == 0 { x64_xor_r32_r32(X64_RAX, X64_RAX); }
    x64_mov_rr(X64_RCX, X64_RAX);
    x64_call_import(g_mc_imp_exit);
    x64_ret();
    if !mc_emit_pe_x64(bin_out) {
        mc_fail(-1, 0, "internal: unresolved branch label during PE32+ assembly");
        err_out.append(g_mc_err[..]);
        return false;
    }
    true
}

fn comp_native_arm64_program(ident: const u8[:], bin_out: u8[>..]&, err_out: u8[>..]&) -> bool {
    comp_native_program(MC_TGT_MACOS_ARM64, ident, bin_out, err_out)
}

fn comp_format_mc_fallbacks(out: u8[>..]&, json_mode: bool) {
    // Count how many live specializations had at least one fallback reason.
    var fb_specs: i64 = 0;
    var si:       i64 = 0;
    while si < g_mc_live_specs.len {
        let sp = g_mc_live_specs[si];
        var bad = false;
        var fi: i64 = 0;
        while fi < g_mc_fallbacks.len {
            if g_mc_fallbacks[fi].spec_id == sp { bad = true; break; }
            fi += 1;
        }
        if bad { fb_specs += 1; }
        si += 1;
    }
    let ready_specs = g_mc_live_specs.len - fb_specs;

    if json_mode {
        out.append("{\"live_specs\":");
        sh_append_i64(out, g_mc_live_specs.len);
        out.append(",\"native_ready\":");
        sh_append_i64(out, ready_specs);
        out.append(",\"fallback_specs\":");
        sh_append_i64(out, fb_specs);
        out.append(",\"fallbacks\":[");
        var i: i64 = 0;
        while i < g_mc_fallbacks.len {
            let r = g_mc_fallbacks[i];
            if i > 0 { out.push(','); }
            out.append("{\"function\":");
            if r.spec_id != NO_ID && r.spec_id < g_tc_specs.len {
                bce_json_append(out, ast_str(g_ast_fns[g_tc_specs[r.spec_id as i64].fn_id as i64].qname));
            } else {
                out.append("\"<globals>\"");
            }
            out.append(",\"file\":");
            if r.fileidx >= 0 && r.fileidx < g_prog_files.len {
                bce_json_append(out, ast_str(g_prog_files[r.fileidx as i64].path));
            } else {
                out.append("\"\"");
            }
            out.append(",\"line\":");
            sh_append_i64(out, r.line);
            out.append(",\"reason\":");
            bce_json_append(out, ast_str(r.reason));
            out.push('}');
            i += 1;
        }
        out.append("]}\n");
        return;
    }

    out.append("native-fallback-report: ");
    sh_append_i64(out, ready_specs);
    out.push('/');
    sh_append_i64(out, g_mc_live_specs.len);
    out.append(" live specialization(s) native-ready, ");
    sh_append_i64(out, fb_specs);
    out.append(" fallback(s)\n");
    var i: i64 = 0;
    while i < g_mc_fallbacks.len {
        let r = g_mc_fallbacks[i];
        out.append("  fallback ");
        if r.spec_id != NO_ID && r.spec_id < g_tc_specs.len {
            out.append(ast_str(g_ast_fns[g_tc_specs[r.spec_id as i64].fn_id as i64].qname));
        } else {
            out.append("<globals>");
        }
        if r.fileidx >= 0 && r.fileidx < g_prog_files.len {
            out.append(" (");
            out.append(ast_str(g_prog_files[r.fileidx as i64].path));
            if r.line > 0 { out.push(':'); sh_append_i64(out, r.line); }
            out.push(')');
        }
        out.append(": ");
        out.append(ast_str(r.reason));
        out.push('\n');
        i += 1;
    }
}
