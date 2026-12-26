// Pure-K target-neutral 16-register macro-assembler dispatch layer.
// Allows a single shared AST lowering pass (mc_lower.k) to emit native machine code
// for arm64-apple-darwin (Mach-O), x86_64-unknown-linux-gnu (ELF64 PIE), and
// x86_64-pc-windows-msvc (PE32+) with zero duplication.

import .token;
import .mc_arm64;
import .mc_x64;

const MC_TGT_MACOS_ARM64: u8 = 0;
const MC_TGT_LINUX_X64:   u8 = 1;
const MC_TGT_WINDOWS_X64: u8 = 2;
const MC_TGT_LINUX_ARM64: u8 = 3;

var g_mc_target: u8 = MC_TGT_MACOS_ARM64;

fn mi_is_x64() -> bool { g_mc_target == MC_TGT_LINUX_X64 || g_mc_target == MC_TGT_WINDOWS_X64 }
fn mi_is_win() -> bool { g_mc_target == MC_TGT_WINDOWS_X64 }
fn mi_is_linux() -> bool { g_mc_target == MC_TGT_LINUX_X64 || g_mc_target == MC_TGT_LINUX_ARM64 }

fn mi_max_reg_args() -> u32 { if mi_is_x64() { 6 } else { 8 } }
fn mi_max_cs_regs() -> i64 { if mi_is_x64() { 5 } else { 10 } }

// Map shared virtual register IDs (R_X0..R_X29, R_SP) to x86_64 physical registers.
// Callee-saved 19..23 map to RBX, R12, R13, R14, R15 (callee-saved on BOTH SysV & Win64!).
fn mi_xr(vr: u32) -> u32 {
    if vr == R_X0 { return X64_RAX; }
    if vr == R_X1 { return X64_RDI; }
    if vr == R_X2 { return X64_RSI; }
    if vr == R_X3 { return X64_RDX; }
    if vr == R_X4 { return X64_RCX; }
    if vr == R_X5 { return X64_R8;   }
    if vr == R_X8 { return X64_R9;   }
    if vr == R_X9 { return X64_R9;   }
    if vr == R_X10 { return X64_R10; }
    if vr == R_X11 { return X64_R11; }
    if vr == R_X19 { return X64_RBX; }
    if vr == R_X20 { return X64_R12; }
    if vr == R_X21 { return X64_R13; }
    if vr == R_X22 { return X64_R14; }
    if vr == R_X23 { return X64_R15; }
    if vr == R_X29 { return X64_RBP; }
    if vr == R_SP { return X64_RSP; }
    X64_RAX
}

// ---- Labels & Reset --------------------------------------------------------

fn mi_reset() {
    mc_reset();
    x64_reset();
}

fn mi_new_label() -> u32 {
    if mi_is_x64() { x64_new_label() } else { mc_new_label() }
}

fn mi_bind_label(lbl: u32) {
    if mi_is_x64() { x64_bind_label(lbl); } else { mc_bind_label(lbl); }
}

fn mi_ret() {
    if mi_is_x64() { x64_ret(); } else { a64_ret(); }
}

// ---- Data Movement & Immediates --------------------------------------------

fn mi_mov(rd: u32, rm: u32) {
    if mi_is_x64() { x64_mov_rr(mi_xr(rd), mi_xr(rm)); }
    else { a64_mov(rd, rm); }
}

fn mi_mov_zero(rd: u32) {
    if mi_is_x64() { x64_xor_r32_r32(mi_xr(rd), mi_xr(rd)); }
    else { a64_movz(rd, 0, 0); }
}

fn mi_mov_i64(rd: u32, v: i64) {
    if mi_is_x64() { x64_mov_i64(mi_xr(rd), v); }
    else { a64_mov_i64(rd, v); }
}

fn mi_mov_u64(rd: u32, v: u64) {
    if mi_is_x64() { x64_mov_imm64(mi_xr(rd), v); }
    else { a64_mov_u64(rd, v); }
}

fn mi_add_off(rd: u32, rn: u32, off: i64) {
    if mi_is_x64() { x64_lea_disp(mi_xr(rd), mi_xr(rn), off); }
    else { a64_add_off(rd, rn, off); }
}

fn mi_lea_rel(rd: u32, rel_kind: u8, addend: i64) {
    if mi_is_x64() { x64_lea_rel(mi_xr(rd), rel_kind, addend); }
    else { a64_adrp_add(rd, rel_kind, addend); }
}

// ---- Memory Load / Store ---------------------------------------------------

fn mi_ld_mem(rt: u32, base: u32, off: i64, size: i64, signed_ext: bool) {
    if mi_is_x64() { x64_ld_mem(mi_xr(rt), mi_xr(base), off, size, signed_ext); }
    else { a64_ld_mem(rt, base, off, size, signed_ext); }
}

fn mi_st_mem(rt: u32, base: u32, off: i64, size: i64) {
    if mi_is_x64() {
        if rt == R_XZR { x64_st_zero(mi_xr(base), off, size); }
        else { x64_st_mem(mi_xr(rt), mi_xr(base), off, size); }
    } else {
        a64_st_mem(rt, base, off, size);
    }
}

// ---- Integer ALU -----------------------------------------------------------

fn mi_add_imm(rd: u32, rn: u32, imm: i64) {
    if mi_is_x64() {
        let d = mi_xr(rd);
        let a = mi_xr(rn);
        if d == a { x64_add_imm(d, imm); }
        else { x64_lea_disp(d, a, imm); }
    } else {
        a64_add_off(rd, rn, imm);
    }
}

fn mi_sub_imm(rd: u32, rn: u32, imm: i64) {
    mi_add_imm(rd, rn, -imm);
}

fn mi_add_reg(rd: u32, rn: u32, rm: u32) {
    if !mi_is_x64() { a64_add_reg(rd, rn, rm); return; }
    let d = mi_xr(rd);
    let a = mi_xr(rn);
    let b = mi_xr(rm);
    if d == a { x64_add_rr(d, b); }
    else if d == b { x64_add_rr(d, a); }
    else if b != X64_RSP { x64_lea_sib(d, a, b, 0); }
    else { x64_mov_rr(d, a); x64_add_rr(d, b); }
}

fn mi_sub_reg(rd: u32, rn: u32, rm: u32) {
    if !mi_is_x64() { a64_sub_reg(rd, rn, rm); return; }
    let d = mi_xr(rd);
    let b = mi_xr(rm);
    if rn == R_XZR { x64_mov_rr(d, b); x64_neg(d); return; }
    let a = mi_xr(rn);
    if d == a { x64_sub_rr(d, b); }
    else if d == b { x64_neg(d); x64_add_rr(d, a); }
    else { x64_mov_rr(d, a); x64_sub_rr(d, b); }
}

fn mi_mul(rd: u32, rn: u32, rm: u32) {
    if !mi_is_x64() { a64_mul(rd, rn, rm); return; }
    let d = mi_xr(rd);
    let a = mi_xr(rn);
    let b = mi_xr(rm);
    if d == a { x64_imul_rr(d, b); }
    else if d == b { x64_imul_rr(d, a); }
    else { x64_mov_rr(d, a); x64_imul_rr(d, b); }
}

// rd = rn + (rm << sh)
fn mi_add_reg_lsl(rd: u32, rn: u32, rm: u32, sh: u32) {
    if !mi_is_x64() { a64_add_reg_lsl(rd, rn, rm, sh); return; }
    let d = mi_xr(rd);
    let a = mi_xr(rn);
    let b = mi_xr(rm);
    if sh <= 3 && b != X64_RSP {
        x64_lea_sib(d, a, b, sh);
        return;
    }
    if d != a {
        x64_mov_rr(d, b);
        x64_shift_imm(4, d, sh);
        x64_add_rr(d, a);
    } else {
        x64_push(a);
        x64_mov_rr(d, b);
        x64_shift_imm(4, d, sh);
        x64_add_r_mem(d, X64_RSP, 0);
        x64_add_imm(X64_RSP, 8);
    }
}

// rd = ra + rn * rm
fn mi_madd(rd: u32, rn: u32, rm: u32, ra: u32) {
    if !mi_is_x64() { a64_madd(rd, rn, rm, ra); return; }
    let d = mi_xr(rd);
    let n = mi_xr(rn);
    let m = mi_xr(rm);
    let a = mi_xr(ra);
    if d != a {
        mi_mul(rd, rn, rm);
        x64_add_rr(d, a);
    } else {
        x64_push(a);
        if d == n { x64_imul_rr(d, m); }
        else if d == m { x64_imul_rr(d, n); }
        else { x64_mov_rr(d, n); x64_imul_rr(d, m); }
        x64_add_r_mem(d, X64_RSP, 0);
        x64_add_imm(X64_RSP, 8);
    }
}

fn mi_and_imm(rd: u32, rn: u32, imm: i64) {
    if !mi_is_x64() { a64_mov_i64(R_X16, imm); a64_and_reg(rd, rn, R_X16); return; }
    let d = mi_xr(rd); let a = mi_xr(rn);
    if d != a { x64_mov_rr(d, a); }
    x64_and_imm(d, imm);
}

fn mi_or_imm(rd: u32, rn: u32, imm: i64) {
    if !mi_is_x64() { a64_mov_i64(R_X16, imm); a64_orr_reg(rd, rn, R_X16); return; }
    let d = mi_xr(rd); let a = mi_xr(rn);
    if d != a { x64_mov_rr(d, a); }
    x64_or_imm(d, imm);
}

fn mi_xor_imm(rd: u32, rn: u32, imm: i64) {
    if !mi_is_x64() { a64_mov_i64(R_X16, imm); a64_eor_reg(rd, rn, R_X16); return; }
    let d = mi_xr(rd); let a = mi_xr(rn);
    if d != a { x64_mov_rr(d, a); }
    x64_xor_imm(d, imm);
}

fn mi_and_reg(rd: u32, rn: u32, rm: u32) {
    if !mi_is_x64() { a64_and_reg(rd, rn, rm); return; }
    let d = mi_xr(rd); let a = mi_xr(rn); let b = mi_xr(rm);
    if d == a { x64_and_rr(d, b); }
    else if d == b { x64_and_rr(d, a); }
    else { x64_mov_rr(d, a); x64_and_rr(d, b); }
}

fn mi_orr_reg(rd: u32, rn: u32, rm: u32) {
    if !mi_is_x64() { a64_orr_reg(rd, rn, rm); return; }
    let d = mi_xr(rd); let a = mi_xr(rn); let b = mi_xr(rm);
    if d == a { x64_or_rr(d, b); }
    else if d == b { x64_or_rr(d, a); }
    else { x64_mov_rr(d, a); x64_or_rr(d, b); }
}

fn mi_eor_reg(rd: u32, rn: u32, rm: u32) {
    if !mi_is_x64() { a64_eor_reg(rd, rn, rm); return; }
    let d = mi_xr(rd); let a = mi_xr(rn); let b = mi_xr(rm);
    if d == a { x64_xor_rr(d, b); }
    else if d == b { x64_xor_rr(d, a); }
    else { x64_mov_rr(d, a); x64_xor_rr(d, b); }
}

fn mi_neg(rd: u32, rm: u32) {
    if !mi_is_x64() { a64_neg(rd, rm); return; }
    let d = mi_xr(rd);
    x64_mov_rr(d, mi_xr(rm));
    x64_neg(d);
}

fn mi_mvn(rd: u32, rm: u32) {
    if !mi_is_x64() { a64_mvn(rd, rm); return; }
    let d = mi_xr(rd);
    x64_mov_rr(d, mi_xr(rm));
    x64_not(d);
}

fn mi_lsl_imm(rd: u32, rn: u32, sh: u32) {
    if !mi_is_x64() { a64_lsl_imm(rd, rn, sh); return; }
    let d = mi_xr(rd);
    x64_mov_rr(d, mi_xr(rn));
    x64_shift_imm(4, d, sh);
}

fn mi_lsr_imm(rd: u32, rn: u32, sh: u32) {
    if !mi_is_x64() { a64_lsr_imm(rd, rn, sh); return; }
    let d = mi_xr(rd);
    x64_mov_rr(d, mi_xr(rn));
    x64_shift_imm(5, d, sh);
}

fn mi_asr_imm(rd: u32, rn: u32, sh: u32) {
    if !mi_is_x64() { a64_asr_imm(rd, rn, sh); return; }
    let d = mi_xr(rd);
    x64_mov_rr(d, mi_xr(rn));
    x64_shift_imm(7, d, sh);
}

fn mi_var_shift(op: u8, is_signed: bool, mask_bits: u32, rd: u32, la: u32, rb: u32) {
    if !mi_is_x64() {
        var sh_reg = rb;
        if mask_bits < 6 {
            a64_and_imm_lowbits(R_X16, rb, mask_bits);
            sh_reg = R_X16;
        }
        if op == TK_SHL { a64_lslv(rd, la, sh_reg); }
        else if is_signed { a64_asrv(rd, la, sh_reg); }
        else { a64_lsrv(rd, la, sh_reg); }
        return;
    }
    let ext: u32 = if op == TK_SHL { 4 } else if is_signed { 7 } else { 5 };
    let d = mi_xr(rd);
    let a = mi_xr(la);
    let b = mi_xr(rb);
    // Clobber-proof stack shift: push a ([rsp+16]), push b ([rsp+8]), push rcx ([rsp+0])
    x64_push(a);
    x64_push(b);
    x64_push(X64_RCX);
    x64_ld_mem(X64_RCX, X64_RSP, 8, 8, false);
    if mask_bits < 6 {
        x64_and_imm(X64_RCX, ((1 as i64) << mask_bits) - 1);
    }
    x64_shift_mem_cl(ext, X64_RSP, 16);
    x64_pop(X64_RCX);
    x64_add_imm(X64_RSP, 8);
    x64_pop(d);
}

// Clobber-proof signed/unsigned division & Euclidean modulo (matches C backend k_div/k_mod)
fn mi_divmod(is_mod: bool, is_signed: bool, rd: u32, ra: u32, rb: u32,
             ro_div0: i64, ro_divo: i64, rt_abort: u32) {
    if !mi_is_x64() {
        let ok_d = mc_new_label();
        a64_cbnz_lbl(rb, ok_d);
        a64_adrp_add(R_X0, REL_RODATA, ro_div0);
        a64_mov_i64(R_X1, 16);
        a64_bl_lbl(rt_abort);
        mc_bind_label(ok_d);
        if is_signed && !is_mod {
            let ok_ovf = mc_new_label();
            a64_cmn_imm(rb, 1);
            a64_bcond_lbl(CC_NE, ok_ovf);
            a64_mov_u64(R_X16, 0x8000000000000000);
            a64_cmp_reg(ra, R_X16);
            a64_bcond_lbl(CC_NE, ok_ovf);
            a64_adrp_add(R_X0, REL_RODATA, ro_divo);
            a64_mov_i64(R_X1, 17);
            a64_bl_lbl(rt_abort);
            mc_bind_label(ok_ovf);
        }
        if is_signed { a64_sdiv(R_X16, ra, rb); } else { a64_udiv(R_X16, ra, rb); }
        if !is_mod { a64_mov(rd, R_X16); return; }
        a64_msub(R_X17, R_X16, rb, ra);
        if is_signed {
            let mod_done = mc_new_label();
            let mod_negb = mc_new_label();
            a64_cmp_imm(R_X17, 0);
            a64_bcond_lbl(CC_GE, mod_done);
            a64_cmp_imm(rb, 0);
            a64_bcond_lbl(CC_LT, mod_negb);
            a64_add_reg(R_X17, R_X17, rb);
            a64_b_lbl(mod_done);
            mc_bind_label(mod_negb);
            a64_sub_reg(R_X17, R_X17, rb);
            mc_bind_label(mod_done);
        }
        a64_mov(rd, R_X17);
        return;
    }
    let d = mi_xr(rd);
    let a = mi_xr(ra);
    let b = mi_xr(rb);
    // Stack frame (6 pushes = 48 bytes, preserves 16-byte RSP alignment for rt_abort call!):
    //   [rsp+40] = a_val, [rsp+32] = b_val, [rsp+24] = res_slot,
    //   [rsp+16] = saved RAX, [rsp+8] = saved RDX, [rsp+0] = saved R11
    x64_push(a);
    x64_push(b);
    x64_push(X64_RAX); // placeholder for result
    x64_push(X64_RAX);
    x64_push(X64_RDX);
    x64_push(X64_R11);

    x64_ld_mem(X64_R11, X64_RSP, 32, 8, false); // R11 = b
    x64_ld_mem(X64_RAX, X64_RSP, 40, 8, false); // RAX = a
    let ok_d = x64_new_label();
    x64_test_rr(X64_R11, X64_R11);
    x64_jcc_lbl(XCC_NE, ok_d);
    x64_lea_rel(X64_RAX, REL_RODATA, ro_div0);
    x64_mov_i64(X64_RDI, 16);
    x64_call_lbl(rt_abort);
    x64_bind_label(ok_d);

    let done_div = x64_new_label();
    if is_signed {
        let ok_ovf = x64_new_label();
        x64_cmp_imm(X64_R11, -1);
        x64_jcc_lbl(XCC_NE, ok_ovf);
        x64_mov_imm64(X64_RDX, 0x8000000000000000);
        x64_cmp_rr(X64_RAX, X64_RDX);
        x64_jcc_lbl(XCC_NE, ok_ovf);
        if is_mod {
            // INT64_MIN % -1 == 0 without hardware #DE trap
            x64_xor_r32_r32(X64_RAX, X64_RAX);
            x64_st_mem(X64_RAX, X64_RSP, 24, 8);
            x64_jmp_lbl(done_div);
        } else {
            x64_lea_rel(X64_RAX, REL_RODATA, ro_divo);
            x64_mov_i64(X64_RDI, 17);
            x64_call_lbl(rt_abort);
        }
        x64_bind_label(ok_ovf);
        x64_cqo();
        x64_idiv(X64_R11);
    } else {
        x64_xor_r32_r32(X64_RDX, X64_RDX);
        x64_div(X64_R11);
    }

    if !is_mod {
        x64_st_mem(X64_RAX, X64_RSP, 24, 8);
    } else {
        if is_signed {
            let mod_done = x64_new_label();
            let mod_negb = x64_new_label();
            x64_cmp_imm(X64_RDX, 0);
            x64_jcc_lbl(XCC_GE, mod_done);
            x64_cmp_imm(X64_R11, 0);
            x64_jcc_lbl(XCC_L, mod_negb);
            x64_add_rr(X64_RDX, X64_R11);
            x64_jmp_lbl(mod_done);
            x64_bind_label(mod_negb);
            x64_sub_rr(X64_RDX, X64_R11);
            x64_bind_label(mod_done);
        }
        x64_st_mem(X64_RDX, X64_RSP, 24, 8);
    }

    x64_bind_label(done_div);
    x64_pop(X64_R11);
    x64_pop(X64_RDX);
    x64_pop(X64_RAX);
    x64_pop(d);
    x64_add_imm(X64_RSP, 16);
}

// ---- Comparisons, CSET, Sign/Zero Extensions -------------------------------

fn mi_cmp_reg(rn: u32, rm: u32) {
    if mi_is_x64() { x64_cmp_rr(mi_xr(rn), mi_xr(rm)); }
    else { a64_cmp_reg(rn, rm); }
}

fn mi_cmp_imm(rn: u32, v: i64) {
    if mi_is_x64() { x64_cmp_imm(mi_xr(rn), v); }
    else { a64_cmp_imm_signed(rn, v); }
}

fn mi_cset(rd: u32, cc: u32) {
    if mi_is_x64() { x64_setcc_zext(mi_xr(rd), x64_cc(cc)); }
    else { a64_cset(rd, cc); }
}

fn mi_sxtb(rd: u32, rn: u32) { if mi_is_x64() { x64_sxtb(mi_xr(rd), mi_xr(rn)); } else { a64_sxtb(rd, rn); } }
fn mi_sxth(rd: u32, rn: u32) { if mi_is_x64() { x64_sxth(mi_xr(rd), mi_xr(rn)); } else { a64_sxth(rd, rn); } }
fn mi_sxtw(rd: u32, rn: u32) { if mi_is_x64() { x64_sxtw(mi_xr(rd), mi_xr(rn)); } else { a64_sxtw(rd, rn); } }
fn mi_uxtb(rd: u32, rn: u32) { if mi_is_x64() { x64_uxtb(mi_xr(rd), mi_xr(rn)); } else { a64_uxtb(rd, rn); } }
fn mi_uxth(rd: u32, rn: u32) { if mi_is_x64() { x64_uxth(mi_xr(rd), mi_xr(rn)); } else { a64_uxth(rd, rn); } }
fn mi_uxtw(rd: u32, rn: u32) { if mi_is_x64() { x64_uxtw(mi_xr(rd), mi_xr(rn)); } else { a64_uxtw(rd, rn); } }

// ---- Branches & Calls ------------------------------------------------------

fn mi_b_lbl(lbl: u32) {
    if mi_is_x64() { x64_jmp_lbl(lbl); } else { a64_b_lbl(lbl); }
}

fn mi_bl_lbl(lbl: u32) {
    if mi_is_x64() { x64_call_lbl(lbl); } else { a64_bl_lbl(lbl); }
}

fn mi_bcond_lbl(cc: u32, lbl: u32) {
    if mi_is_x64() { x64_jcc_lbl(x64_cc(cc), lbl); } else { a64_bcond_lbl(cc, lbl); }
}

fn mi_cbz_lbl(rt: u32, lbl: u32) {
    if mi_is_x64() {
        let r = mi_xr(rt);
        x64_test_rr(r, r);
        x64_jcc_lbl(XCC_E, lbl);
    } else {
        a64_cbz_lbl(rt, lbl);
    }
}

fn mi_cbnz_lbl(rt: u32, lbl: u32) {
    if mi_is_x64() {
        let r = mi_xr(rt);
        x64_test_rr(r, r);
        x64_jcc_lbl(XCC_NE, lbl);
    } else {
        a64_cbnz_lbl(rt, lbl);
    }
}

// ---- Scalar IEEE-754 Floating-Point Operations (raw bits in GP regs) -------

fn mi_flt_neg(rd: u32, is_f32: bool) {
    if !mi_is_x64() {
        if is_f32 { a64_fmov_s_from_w(0, rd); a64_fneg_s(0, 0); a64_fmov_w_from_s(rd, 0); }
        else { a64_fmov_d_from_x(0, rd); a64_fneg_d(0, 0); a64_fmov_x_from_d(rd, 0); }
        return;
    }
    let d = mi_xr(rd);
    let tmp = if d == X64_R11 { X64_R10 } else { X64_R11 };
    if is_f32 { x64_mov_imm64(tmp, 0x80000000); }
    else { x64_mov_imm64(tmp, 0x8000000000000000); }
    x64_xor_rr(d, tmp);
}

// rd = ra <op> rb (op in TK_PLUS/MINUS/MUL/DIV/PLUSEQ/MINUSEQ/MULEQ/DIVEQ)
fn mi_flt_arith(op: u8, is_f32: bool, rd: u32, ra: u32, rb: u32) {
    if !mi_is_x64() {
        if is_f32 { a64_fmov_s_from_w(0, ra); a64_fmov_s_from_w(1, rb); }
        else { a64_fmov_d_from_x(0, ra); a64_fmov_d_from_x(1, rb); }
        if op == TK_PLUS || op == TK_PLUSEQ { if is_f32 { a64_fadd_s(0, 0, 1); } else { a64_fadd_d(0, 0, 1); } }
        else if op == TK_MINUS || op == TK_MINUSEQ { if is_f32 { a64_fsub_s(0, 0, 1); } else { a64_fsub_d(0, 0, 1); } }
        else if op == TK_MUL || op == TK_MULEQ { if is_f32 { a64_fmul_s(0, 0, 1); } else { a64_fmul_d(0, 0, 1); } }
        else { if is_f32 { a64_fdiv_s(0, 0, 1); } else { a64_fdiv_d(0, 0, 1); } }
        if is_f32 { a64_fmov_w_from_s(rd, 0); } else { a64_fmov_x_from_d(rd, 0); }
        return;
    }
    let a = mi_xr(ra);
    let b = mi_xr(rb);
    let d = mi_xr(rd);
    if is_f32 { x64_movd_xmm_gp(0, a); x64_movd_xmm_gp(1, b); }
    else { x64_movq_xmm_gp(0, a); x64_movq_xmm_gp(1, b); }
    if op == TK_PLUS || op == TK_PLUSEQ { if is_f32 { x64_addss(0, 1); } else { x64_addsd(0, 1); } }
    else if op == TK_MINUS || op == TK_MINUSEQ { if is_f32 { x64_subss(0, 1); } else { x64_subsd(0, 1); } }
    else if op == TK_MUL || op == TK_MULEQ { if is_f32 { x64_mulss(0, 1); } else { x64_mulsd(0, 1); } }
    else { if is_f32 { x64_divss(0, 1); } else { x64_divsd(0, 1); } }
    if is_f32 { x64_movd_gp_xmm(d, 0); } else { x64_movq_gp_xmm(d, 0); }
}

// IEEE-754 NaN-exact float comparison: rd = (ra <op> rb) ? 1 : 0
fn mi_flt_cmp_set(op: u8, is_f32: bool, rd: u32, ra: u32, rb: u32) {
    if !mi_is_x64() {
        if is_f32 { a64_fmov_s_from_w(0, ra); a64_fmov_s_from_w(1, rb); a64_fcmp_s(0, 1); }
        else { a64_fmov_d_from_x(0, ra); a64_fmov_d_from_x(1, rb); a64_fcmp_d(0, 1); }
        if op == TK_EQ { a64_cset(rd, CC_EQ); }
        else if op == TK_NEQ { a64_cset(rd, CC_NE); }
        else if op == TK_LT { a64_cset(rd, CC_MI); }
        else if op == TK_LTEQ { a64_cset(rd, CC_LS); }
        else if op == TK_GT { a64_cset(rd, CC_GT); }
        else { a64_cset(rd, CC_GE); }
        return;
    }
    let a = mi_xr(ra);
    let b = mi_xr(rb);
    let d = mi_xr(rd);
    if is_f32 { x64_movd_xmm_gp(0, a); x64_movd_xmm_gp(1, b); }
    else { x64_movq_xmm_gp(0, a); x64_movq_xmm_gp(1, b); }
    if op == TK_LT || op == TK_LTEQ {
        // Swap operands: (a < b) <=> (b > a) [SETA], (a <= b) <=> (b >= a) [SETAE] — NaN -> false!
        if is_f32 { x64_ucomiss(1, 0); } else { x64_ucomisd(1, 0); }
        x64_setcc_zext(d, if op == TK_LT { XCC_A } else { XCC_AE });
        return;
    }
    if is_f32 { x64_ucomiss(0, 1); } else { x64_ucomisd(0, 1); }
    if op == TK_GT { x64_setcc_zext(d, XCC_A); return; }
    if op == TK_GTEQ { x64_setcc_zext(d, XCC_AE); return; }
    let tmp = if d == X64_R11 { X64_R10 } else { X64_R11 };
    if op == TK_EQ {
        // Ordered equal: ZF=1 && PF=0
        x64_setcc_zext(d, XCC_E);
        x64_setcc_zext(tmp, XCC_NP);
        x64_and_rr(d, tmp);
    } else {
        // Unordered not-equal: ZF=0 || PF=1
        x64_setcc_zext(d, XCC_NE);
        x64_setcc_zext(tmp, XCC_P);
        x64_or_rr(d, tmp);
    }
}

// Convert integer in `rd` to IEEE-754 float bits in `rd`
fn mi_int_to_flt(rd: u32, src_signed: bool, dst_f32: bool) {
    if !mi_is_x64() {
        if dst_f32 {
            if src_signed { a64_scvtf_s_x(0, rd); } else { a64_ucvtf_s_x(0, rd); }
            a64_fmov_w_from_s(rd, 0);
        } else {
            if src_signed { a64_scvtf_d_x(0, rd); } else { a64_ucvtf_d_x(0, rd); }
            a64_fmov_x_from_d(rd, 0);
        }
        return;
    }
    let d = mi_xr(rd);
    if src_signed {
        if dst_f32 { x64_cvtsi2ss(0, d); x64_movd_gp_xmm(d, 0); }
        else { x64_cvtsi2sd(0, d); x64_movq_gp_xmm(d, 0); }
        return;
    }
    // Unsigned u64 -> f32/f64 exact round-to-nearest-even
    let big_lbl = x64_new_label();
    let done_lbl = x64_new_label();
    let t1 = if d == X64_R11 { X64_R10 } else { X64_R11 };
    x64_test_rr(d, d);
    x64_jcc_lbl(XCC_S, big_lbl);
    if dst_f32 { x64_cvtsi2ss(0, d); } else { x64_cvtsi2sd(0, d); }
    x64_jmp_lbl(done_lbl);
    x64_bind_label(big_lbl);
    x64_mov_rr(t1, d);
    x64_shift_imm(5, d, 1); // d >>= 1
    x64_and_imm(t1, 1);     // sticky bit
    x64_or_rr(d, t1);
    if dst_f32 { x64_cvtsi2ss(0, d); x64_addss(0, 0); }
    else { x64_cvtsi2sd(0, d); x64_addsd(0, 0); }
    x64_bind_label(done_lbl);
    if dst_f32 { x64_movd_gp_xmm(d, 0); } else { x64_movq_gp_xmm(d, 0); }
}

// Convert IEEE-754 float bits in `rd` to integer in `rd`
fn mi_flt_to_int(rd: u32, src_f32: bool, dst_signed: bool) {
    if !mi_is_x64() {
        if src_f32 {
            a64_fmov_s_from_w(0, rd);
            if dst_signed { a64_fcvtzs_x_s(rd, 0); } else { a64_fcvtzu_x_s(rd, 0); }
        } else {
            a64_fmov_d_from_x(0, rd);
            if dst_signed { a64_fcvtzs_x_d(rd, 0); } else { a64_fcvtzu_x_d(rd, 0); }
        }
        return;
    }
    let d = mi_xr(rd);
    if src_f32 { x64_movd_xmm_gp(0, d); } else { x64_movq_xmm_gp(0, d); }
    if dst_signed {
        if src_f32 { x64_cvttss2si(d, 0); } else { x64_cvttsd2si(d, 0); }
        return;
    }
    // Unsigned f32/f64 -> u64 (threshold 2^63)
    let tmp = if d == X64_R11 { X64_R10 } else { X64_R11 };
    let big_lbl = x64_new_label();
    let done_lbl = x64_new_label();
    if src_f32 {
        x64_mov_imm64(tmp, 0x5F000000); // 2^63 as f32
        x64_movd_xmm_gp(1, tmp);
        x64_ucomiss(0, 1);
    } else {
        x64_mov_imm64(tmp, 0x43E0000000000000); // 2^63 as f64
        x64_movq_xmm_gp(1, tmp);
        x64_ucomisd(0, 1);
    }
    x64_jcc_lbl(XCC_AE, big_lbl);
    if src_f32 { x64_cvttss2si(d, 0); } else { x64_cvttsd2si(d, 0); }
    x64_jmp_lbl(done_lbl);
    x64_bind_label(big_lbl);
    if src_f32 { x64_subss(0, 1); x64_cvttss2si(d, 0); }
    else { x64_subsd(0, 1); x64_cvttsd2si(d, 0); }
    x64_mov_imm64(tmp, 0x8000000000000000);
    x64_xor_rr(d, tmp);
    x64_bind_label(done_lbl);
}

fn mi_flt_cvt(rd: u32, to_f32: bool) {
    if !mi_is_x64() {
        if to_f32 { a64_fmov_d_from_x(0, rd); a64_fcvt_s_from_d(0, 0); a64_fmov_w_from_s(rd, 0); }
        else { a64_fmov_s_from_w(0, rd); a64_fcvt_d_from_s(0, 0); a64_fmov_x_from_d(rd, 0); }
        return;
    }
    let d = mi_xr(rd);
    if to_f32 { x64_movq_xmm_gp(0, d); x64_cvtsd2ss(0, 0); x64_movd_gp_xmm(d, 0); }
    else { x64_movd_xmm_gp(0, d); x64_cvtss2sd(0, 0); x64_movq_gp_xmm(d, 0); }
}

// ---- Platform C-ABI Helper Calls (memcpy, memset, exit) --------------------

// Call imported C function with 1..3 integer arguments currently in virtual R_X0..R_X2.
// Handles macOS ARM64, Linux SysV AMD64, and Windows Win64 (with 32B shadow space).
fn mi_call_c_i3(imp_idx: u32, nargs: i64) {
    if !mi_is_x64() {
        a64_bl_import(imp_idx);
        return;
    }
    // Inputs are in virtual R_X0 (RAX), R_X1 (RDI), R_X2 (RSI).
    if mi_is_win() {
        // Win64: RCX = arg0 (RAX), RDX = arg1 (RDI), R8 = arg2 (RSI)
        if nargs >= 3 { x64_mov_rr(X64_R8, X64_RSI); }
        if nargs >= 2 { x64_mov_rr(X64_RDX, X64_RDI); }
        if nargs >= 1 { x64_mov_rr(X64_RCX, X64_RAX); }
        x64_sub_imm(X64_RSP, 32);
        x64_call_import(imp_idx);
        x64_add_imm(X64_RSP, 32);
    } else {
        // SysV AMD64: RDI = arg0 (RAX), RSI = arg1 (RDI), RDX = arg2 (RSI)
        if nargs >= 3 { x64_mov_rr(X64_RDX, X64_RSI); }
        if nargs >= 2 { x64_mov_rr(X64_RSI, X64_RDI); }
        if nargs >= 1 { x64_mov_rr(X64_RDI, X64_RAX); }
        x64_call_import(imp_idx);
    }
}
