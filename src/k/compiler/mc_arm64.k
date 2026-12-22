// Pure-K native AArch64 (ARM64) instruction encoder, label/relocation patcher,
// and object section buffers (zero C compiler / assembler dependency).

import strutil;

// AArch64 general-purpose registers
const R_X0:  u32 = 0;
const R_X1:  u32 = 1;
const R_X2:  u32 = 2;
const R_X3:  u32 = 3;
const R_X4:  u32 = 4;
const R_X5:  u32 = 5;
const R_X6:  u32 = 6;
const R_X7:  u32 = 7;
const R_X8:  u32 = 8;
const R_X9:  u32 = 9;
const R_X10: u32 = 10;
const R_X11: u32 = 11;
const R_X12: u32 = 12;
const R_X13: u32 = 13;
const R_X14: u32 = 14;
const R_X15: u32 = 15;
const R_X16: u32 = 16;
const R_X17: u32 = 17;
const R_X19: u32 = 19;
const R_X20: u32 = 20;
const R_X21: u32 = 21;
const R_X22: u32 = 22;
const R_X23: u32 = 23;
const R_X24: u32 = 24;
const R_X25: u32 = 25;
const R_X26: u32 = 26;
const R_X27: u32 = 27;
const R_X28: u32 = 28;
const R_X29: u32 = 29; // FP
const R_X30: u32 = 30; // LR
const R_SP:  u32 = 31;
const R_XZR: u32 = 31;

// AArch64 condition codes
const CC_EQ: u32 = 0;
const CC_NE: u32 = 1;
const CC_HS: u32 = 2;
const CC_LO: u32 = 3;
const CC_MI: u32 = 4;
const CC_PL: u32 = 5;
const CC_HI: u32 = 8;
const CC_LS: u32 = 9;
const CC_GE: u32 = 10;
const CC_LT: u32 = 11;
const CC_GT: u32 = 12;
const CC_LE: u32 = 13;

// Fixup kinds for local branch labels
const FX_B:    u8 = 0;
const FX_BL:   u8 = 1;
const FX_BCON: u8 = 2;
const FX_CBZ:  u8 = 3;
const FX_CBNZ: u8 = 4;

// Section-level relocation kinds (patched by mc_macho.k once VM addresses are final)
const REL_STUB_BL:   u8 = 0; // BL to imported dylib stub index
const REL_RODATA:    u8 = 1; // ADRP + ADD pair to __TEXT,__const + addend
const REL_DATA:      u8 = 2; // ADRP + ADD pair to __DATA,__data + addend
const REL_BSS:       u8 = 3; // ADRP + ADD pair to __DATA,__bss + addend
const REL_TEXT_ADDR: u8 = 4; // ADRP + ADD pair to __TEXT,__text + addend (function addr)

struct McFixup {
    insn_idx: u32 = 0,
    label_id: u32 = 0,
    kind:     u8  = 0,
    aux:      u8  = 0, // cond for FX_BCON, reg for FX_CBZ/FX_CBNZ
}

struct McReloc {
    insn_idx: u32 = 0, // index into g_mc_code (ADRP for pair, BL for stub)
    kind:     u8  = 0, // REL_*
    rd:       u8  = 0, // destination reg for ADRP+ADD
    sym_idx:  u32 = 0, // import index (for REL_STUB_BL)
    addend:   i64 = 0, // byte offset inside target section
}

struct McImportSpan {
    off: u32 = 0,
    len: u32 = 0,
}

// Global native codegen buffers
var g_mc_code:       u32[>..<]          = [];
var g_mc_labels:     i32[>..<]          = []; // insn index or -1 if unbound
var g_mc_fixups:     McFixup[>..<]      = [];
var g_mc_relocs:     McReloc[>..<]      = [];
var g_mc_rodata:     u8[>..<]           = [];
var g_mc_data:       u8[>..<]           = [];
var g_mc_bss_size:   i64                = 0;
var g_mc_imp_names:  u8[>..<]           = []; // packed NUL-free symbol bytes
var g_mc_imp_spans:  McImportSpan[>..<] = [];
var g_mc_entry_insn: u32                = 0;

fn mc_reset() {
    g_mc_code.clear();
    g_mc_labels.clear();
    g_mc_fixups.clear();
    g_mc_relocs.clear();
    g_mc_rodata.clear();
    g_mc_data.clear();
    g_mc_bss_size = 0;
    g_mc_imp_names.clear();
    g_mc_imp_spans.clear();
    g_mc_entry_insn = 0;
}

fn mc_emit(w: u32) {
    g_mc_code.push(w);
}

fn mc_pc() -> u32 {
    g_mc_code.len as u32
}

fn mc_new_label() -> u32 {
    let id = g_mc_labels.len as u32;
    g_mc_labels.push(-1);
    id
}

fn mc_bind_label(id: u32) {
    // Peephole: elide a redundant unconditional `B id` immediately preceding label `id`.
    if g_mc_fixups.len > 0 && g_mc_code.len > 0 {
        let last = g_mc_fixups[g_mc_fixups.len - 1];
        if last.kind == FX_B && last.label_id == id && last.insn_idx == (g_mc_code.len - 1) as u32 {
            g_mc_fixups.pop_n(1);
            g_mc_code.pop_n(1);
        }
    }
    g_mc_labels[id as i64] = g_mc_code.len as i32;
}

fn mc_rodata_align(al: i64) {
    while (g_mc_rodata.len % al) != 0 { g_mc_rodata.push(0); }
}

fn mc_rodata_add(bytes: const u8[:]) -> i64 {
    let off = g_mc_rodata.len;
    g_mc_rodata.append(bytes);
    g_mc_rodata.push(0); // NUL-terminate so C interop / debugging is clean
    off
}

fn mc_rodata_add_u64(v: u64) -> i64 {
    mc_rodata_align(8);
    let off = g_mc_rodata.len;
    for i in 0..8 { g_mc_rodata.push(((v >> ((i * 8) as u64)) & 0xFF) as u8); }
    off
}

fn mc_bss_alloc(size: i64, align: i64) -> i64 {
    let al = if align > 1 { align } else { 1 };
    let rem = g_mc_bss_size % al;
    if rem != 0 { g_mc_bss_size += al - rem; }
    let off = g_mc_bss_size;
    g_mc_bss_size += if size > 0 { size } else { 1 };
    off
}

// Intern a dynamic symbol from /usr/lib/libSystem.B.dylib (must include leading '_', e.g. "_write").
fn mc_intern_import(sym: const u8[:]) -> u32 {
    for i in 0..g_mc_imp_spans.len {
        let sp = g_mc_imp_spans[i];
        if sp.len == sym.len &&
           sh_bytes_eq(g_mc_imp_names[(sp.off as i64)..((sp.off + sp.len) as i64)], sym) {
            return i as u32;
        }
    }
    let idx = g_mc_imp_spans.len as u32;
    let off = g_mc_imp_names.len as u32;
    g_mc_imp_names.append(sym);
    g_mc_imp_spans.push(McImportSpan { off: off, len: sym.len as u32 });
    idx
}

// ---- Core AArch64 Instructions ---------------------------------------------

fn a64_nop() { mc_emit(0xD503201F); }
fn a64_ret() { mc_emit(0xD65F03C0); }
fn a64_br(rn: u32) { mc_emit(0xD61F0000 | ((rn & 31) << 5)); }
fn a64_blr(rn: u32) { mc_emit(0xD63F0000 | ((rn & 31) << 5)); }

fn a64_mov_sp(rd: u32, rn: u32) {
    // ADD Xd, Xn, #0 (valid for SP)
    mc_emit(0x91000000 | ((rn & 31) << 5) | (rd & 31));
}

fn a64_mov(rd: u32, rm: u32) {
    if rd == R_SP || rm == R_SP { a64_mov_sp(rd, rm); return; }
    // ORR Xd, XZR, Xm
    mc_emit(0xAA0003E0 | ((rm & 31) << 16) | (rd & 31));
}

fn a64_movz(rd: u32, imm16: u32, hw: u32) {
    mc_emit(0xD2800000 | ((hw & 3) << 21) | ((imm16 & 0xFFFF) << 5) | (rd & 31));
}

fn a64_movk(rd: u32, imm16: u32, hw: u32) {
    mc_emit(0xF2800000 | ((hw & 3) << 21) | ((imm16 & 0xFFFF) << 5) | (rd & 31));
}

fn a64_movn(rd: u32, imm16: u32, hw: u32) {
    mc_emit(0x92800000 | ((hw & 3) << 21) | ((imm16 & 0xFFFF) << 5) | (rd & 31));
}

fn a64_mov_u64(rd: u32, val: u64) {
    if val == 0 {
        a64_movz(rd, 0, 0);
        return;
    }
    let inv = ~val;
    if inv <= 0xFFFF {
        a64_movn(rd, inv as u32, 0);
        return;
    }
    var started = false;
    var hw: u32 = 0;
    while hw < 4 {
        let part = ((val >> (hw * 16)) & 0xFFFF) as u32;
        if part != 0 {
            if !started {
                a64_movz(rd, part, hw);
                started = true;
            } else {
                a64_movk(rd, part, hw);
            }
        }
        hw += 1;
    }
}

fn a64_mov_i64(rd: u32, val: i64) {
    a64_mov_u64(rd, val as u64);
}

fn a64_add_imm(rd: u32, rn: u32, imm12: u32, sh12: bool) {
    let sh: u32 = if sh12 { 1 } else { 0 };
    mc_emit(0x91000000 | (sh << 22) | ((imm12 & 0xFFF) << 10) | ((rn & 31) << 5) | (rd & 31));
}

fn a64_sub_imm(rd: u32, rn: u32, imm12: u32, sh12: bool) {
    let sh: u32 = if sh12 { 1 } else { 0 };
    mc_emit(0xD1000000 | (sh << 22) | ((imm12 & 0xFFF) << 10) | ((rn & 31) << 5) | (rd & 31));
}

// Adjust register by arbitrary non-negative byte offset (safe for SP too, uses X16 scratch if > 4095)
fn a64_add_off(rd: u32, rn: u32, off: i64) {
    if off == 0 {
        if rd != rn { a64_mov_sp(rd, rn); }
        return;
    }
    if off > 0 && off <= 4095 {
        a64_add_imm(rd, rn, off as u32, false);
        return;
    }
    if off < 0 && off >= -4095 {
        a64_sub_imm(rd, rn, (-off) as u32, false);
        return;
    }
    if off >= -0xFFFFFF && off <= 0xFFFFFF {
        let abs_o = if off < 0 { -off } else { off };
        let hi = ((abs_o >> 12) & 0xFFF) as u32;
        let lo = (abs_o & 0xFFF) as u32;
        if off > 0 {
            a64_add_imm(rd, rn, hi, true);
            if lo != 0 { a64_add_imm(rd, rd, lo, false); }
        } else {
            a64_sub_imm(rd, rn, hi, true);
            if lo != 0 { a64_sub_imm(rd, rd, lo, false); }
        }
        return;
    }
    let tmp = if rn == R_X16 || rd == R_X16 {
        if rn == R_X17 || rd == R_X17 { R_X15 } else { R_X17 }
    } else { R_X16 };
    a64_mov_i64(tmp, off);
    if rn == R_SP || rd == R_SP {
        // ADD (extended register): ADD Xd, SP, tmp, UXTX
        mc_emit(0x8B206000 | (tmp << 16) | ((rn & 31) << 5) | (rd & 31));
    } else {
        a64_add_reg(rd, rn, tmp);
    }
}

fn a64_add_reg(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x8B000000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_add_reg_lsl(rd: u32, rn: u32, rm: u32, sh: u32) {
    mc_emit(0x8B000000 | ((rm & 31) << 16) | ((sh & 63) << 10) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_sub_reg(rd: u32, rn: u32, rm: u32) {
    mc_emit(0xCB000000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_mul(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x9B007C00 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_madd(rd: u32, rn: u32, rm: u32, ra: u32) {
    mc_emit(0x9B000000 | ((rm & 31) << 16) | ((ra & 31) << 10) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_msub(rd: u32, rn: u32, rm: u32, ra: u32) {
    mc_emit(0x9B008000 | ((rm & 31) << 16) | ((ra & 31) << 10) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_sdiv(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x9AC00C00 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_udiv(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x9AC00800 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_and_reg(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x8A000000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
// AND Xd, Xn, #((1 << k) - 1) for 1 <= k <= 63
fn a64_and_imm_lowbits(rd: u32, rn: u32, k: u32) {
    mc_emit(0x92400000 | (((k - 1) & 63) << 10) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_orr_reg(rd: u32, rn: u32, rm: u32) {
    mc_emit(0xAA000000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_eor_reg(rd: u32, rn: u32, rm: u32) {
    mc_emit(0xCA000000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_mvn(rd: u32, rm: u32) {
    mc_emit(0xAA2003E0 | ((rm & 31) << 16) | (rd & 31));
}
fn a64_neg(rd: u32, rm: u32) {
    a64_sub_reg(rd, R_XZR, rm);
}
fn a64_lslv(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x9AC02000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_lsrv(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x9AC02400 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_asrv(rd: u32, rn: u32, rm: u32) {
    mc_emit(0x9AC02800 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_lsl_imm(rd: u32, rn: u32, sh: u32) {
    let s = sh & 63;
    if s == 0 {
        if rd != rn { a64_mov(rd, rn); }
        return;
    }
    let immr = (64 - s) & 63;
    let imms = 63 - s;
    mc_emit(0xD3400000 | (immr << 16) | (imms << 10) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_lsr_imm(rd: u32, rn: u32, sh: u32) {
    let s = sh & 63;
    if s == 0 {
        if rd != rn { a64_mov(rd, rn); }
        return;
    }
    mc_emit(0xD340FC00 | (s << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_asr_imm(rd: u32, rn: u32, sh: u32) {
    let s = sh & 63;
    if s == 0 {
        if rd != rn { a64_mov(rd, rn); }
        return;
    }
    mc_emit(0x9340FC00 | (s << 16) | ((rn & 31) << 5) | (rd & 31));
}
fn a64_cmp_reg(rn: u32, rm: u32) {
    mc_emit(0xEB00001F | ((rm & 31) << 16) | ((rn & 31) << 5));
}
fn a64_cmp_imm(rn: u32, imm12: u32) {
    mc_emit(0xF100001F | ((imm12 & 0xFFF) << 10) | ((rn & 31) << 5));
}
fn a64_cmn_imm(rn: u32, imm12: u32) {
    mc_emit(0xB100001F | ((imm12 & 0xFFF) << 10) | ((rn & 31) << 5));
}
fn a64_cmp_imm_signed(rn: u32, v: i64) {
    if v >= 0 && v <= 4095 {
        a64_cmp_imm(rn, v as u32);
    } else if v < 0 && v >= -4095 {
        a64_cmn_imm(rn, (-v) as u32);
    } else {
        let tmp = if rn == R_X16 { R_X17 } else { R_X16 };
        a64_mov_i64(tmp, v);
        a64_cmp_reg(rn, tmp);
    }
}
fn a64_cset(rd: u32, cc: u32) {
    mc_emit(0x9A9F07E0 | (((cc ^ 1) & 15) << 12) | (rd & 31));
}

// Sign / zero extensions
fn a64_sxtb(rd: u32, rn: u32) { mc_emit(0x93401C00 | ((rn & 31) << 5) | (rd & 31)); }
fn a64_sxth(rd: u32, rn: u32) { mc_emit(0x93403C00 | ((rn & 31) << 5) | (rd & 31)); }
fn a64_sxtw(rd: u32, rn: u32) { mc_emit(0x93407C00 | ((rn & 31) << 5) | (rd & 31)); }
fn a64_uxtb(rd: u32, rn: u32) { mc_emit(0x53001C00 | ((rn & 31) << 5) | (rd & 31)); }
fn a64_uxth(rd: u32, rn: u32) { mc_emit(0x53003C00 | ((rn & 31) << 5) | (rd & 31)); }
fn a64_uxtw(rd: u32, rn: u32) { mc_emit(0x2A0003E0 | ((rn & 31) << 16) | (rd & 31)); }

// ---- Memory Load / Store ---------------------------------------------------

fn a64_stp_pre(rt1: u32, rt2: u32, rn: u32, off: i64) {
    let imm7 = ((off / 8) & 0x7F) as u32;
    mc_emit(0xA9800000 | (imm7 << 15) | ((rt2 & 31) << 10) | ((rn & 31) << 5) | (rt1 & 31));
}
fn a64_ldp_post(rt1: u32, rt2: u32, rn: u32, off: i64) {
    let imm7 = ((off / 8) & 0x7F) as u32;
    mc_emit(0xA8C00000 | (imm7 << 15) | ((rt2 & 31) << 10) | ((rn & 31) << 5) | (rt1 & 31));
}

fn a64_ldr64_uoff(rt: u32, rn: u32, off: i64) {
    let imm12 = ((off / 8) & 0xFFF) as u32;
    mc_emit(0xF9400000 | (imm12 << 10) | ((rn & 31) << 5) | (rt & 31));
}
fn a64_str64_uoff(rt: u32, rn: u32, off: i64) {
    let imm12 = ((off / 8) & 0xFFF) as u32;
    mc_emit(0xF9000000 | (imm12 << 10) | ((rn & 31) << 5) | (rt & 31));
}

// Arbitrary signed byte offset load/store (uses X16 scratch if out of LDUR/STUR range [-256,255])
fn a64_ld_mem(rt: u32, rn: u32, off: i64, size: i64, signed_ext: bool) {
    var base = rn;
    var disp = off;
    if disp < -256 || disp > 255 {
        let tmp = if rn == R_X16 || rt == R_X16 {
            if rn == R_X17 || rt == R_X17 { R_X15 } else { R_X17 }
        } else { R_X16 };
        a64_add_off(tmp, rn, disp);
        base = tmp;
        disp = 0;
    }
    let simm9 = (disp & 0x1FF) as u32;
    var op: u32 = 0xF8400000; // LDUR Xt (8B)
    if size == 1 { op = if signed_ext { 0x38800000 } else { 0x38400000 }; }
    else if size == 2 { op = if signed_ext { 0x78800000 } else { 0x78400000 }; }
    else if size == 4 { op = if signed_ext { 0xB8800000 } else { 0xB8400000 }; }
    mc_emit(op | (simm9 << 12) | ((base & 31) << 5) | (rt & 31));
}

fn a64_st_mem(rt: u32, rn: u32, off: i64, size: i64) {
    var base = rn;
    var disp = off;
    if disp < -256 || disp > 255 {
        let tmp = if rn == R_X16 || rt == R_X16 {
            if rn == R_X17 || rt == R_X17 { R_X15 } else { R_X17 }
        } else { R_X16 };
        a64_add_off(tmp, rn, disp);
        base = tmp;
        disp = 0;
    }
    let simm9 = (disp & 0x1FF) as u32;
    var op: u32 = 0xF8000000; // STUR Xt (8B)
    if size == 1 { op = 0x38000000; }
    else if size == 2 { op = 0x78000000; }
    else if size == 4 { op = 0xB8000000; }
    mc_emit(op | (simm9 << 12) | ((base & 31) << 5) | (rt & 31));
}

// ---- Scalar IEEE-754 Floating-Point (D0..D31 / S0..S31) --------------------

fn a64_fmov_d_from_x(dd: u32, rn: u32) { mc_emit(0x9E670000 | ((rn & 31) << 5) | (dd & 31)); }
fn a64_fmov_x_from_d(rd: u32, dn: u32) { mc_emit(0x9E660000 | ((dn & 31) << 5) | (rd & 31)); }
fn a64_fmov_s_from_w(sd: u32, rn: u32) { mc_emit(0x1E270000 | ((rn & 31) << 5) | (sd & 31)); }
fn a64_fmov_w_from_s(rd: u32, sn: u32) { mc_emit(0x1E260000 | ((sn & 31) << 5) | (rd & 31)); }
fn a64_fadd_d(dd: u32, dn: u32, dm: u32) { mc_emit(0x1E602800 | ((dm & 31) << 16) | ((dn & 31) << 5) | (dd & 31)); }
fn a64_fsub_d(dd: u32, dn: u32, dm: u32) { mc_emit(0x1E603800 | ((dm & 31) << 16) | ((dn & 31) << 5) | (dd & 31)); }
fn a64_fmul_d(dd: u32, dn: u32, dm: u32) { mc_emit(0x1E600800 | ((dm & 31) << 16) | ((dn & 31) << 5) | (dd & 31)); }
fn a64_fdiv_d(dd: u32, dn: u32, dm: u32) { mc_emit(0x1E601800 | ((dm & 31) << 16) | ((dn & 31) << 5) | (dd & 31)); }
fn a64_fneg_d(dd: u32, dn: u32) { mc_emit(0x1E614000 | ((dn & 31) << 5) | (dd & 31)); }
fn a64_fcmp_d(dn: u32, dm: u32) { mc_emit(0x1E602000 | ((dm & 31) << 16) | ((dn & 31) << 5)); }
fn a64_fadd_s(sd: u32, sn: u32, sm: u32) { mc_emit(0x1E202800 | ((sm & 31) << 16) | ((sn & 31) << 5) | (sd & 31)); }
fn a64_fsub_s(sd: u32, sn: u32, sm: u32) { mc_emit(0x1E203800 | ((sm & 31) << 16) | ((sn & 31) << 5) | (sd & 31)); }
fn a64_fmul_s(sd: u32, sn: u32, sm: u32) { mc_emit(0x1E200800 | ((sm & 31) << 16) | ((sn & 31) << 5) | (sd & 31)); }
fn a64_fdiv_s(sd: u32, sn: u32, sm: u32) { mc_emit(0x1E201800 | ((sm & 31) << 16) | ((sn & 31) << 5) | (sd & 31)); }
fn a64_fneg_s(sd: u32, sn: u32) { mc_emit(0x1E214000 | ((sn & 31) << 5) | (sd & 31)); }
fn a64_fcmp_s(sn: u32, sm: u32) { mc_emit(0x1E202000 | ((sm & 31) << 16) | ((sn & 31) << 5)); }
fn a64_scvtf_d_x(dd: u32, rn: u32) { mc_emit(0x9E620000 | ((rn & 31) << 5) | (dd & 31)); }
fn a64_ucvtf_d_x(dd: u32, rn: u32) { mc_emit(0x9E630000 | ((rn & 31) << 5) | (dd & 31)); }
fn a64_scvtf_s_x(sd: u32, rn: u32) { mc_emit(0x9E220000 | ((rn & 31) << 5) | (sd & 31)); }
fn a64_ucvtf_s_x(sd: u32, rn: u32) { mc_emit(0x9E230000 | ((rn & 31) << 5) | (sd & 31)); }
fn a64_fcvtzs_x_d(rd: u32, dn: u32) { mc_emit(0x9E780000 | ((dn & 31) << 5) | (rd & 31)); }
fn a64_fcvtzu_x_d(rd: u32, dn: u32) { mc_emit(0x9E790000 | ((dn & 31) << 5) | (rd & 31)); }
fn a64_fcvtzs_x_s(rd: u32, sn: u32) { mc_emit(0x9E380000 | ((sn & 31) << 5) | (rd & 31)); }
fn a64_fcvtzu_x_s(rd: u32, sn: u32) { mc_emit(0x9E390000 | ((sn & 31) << 5) | (rd & 31)); }
fn a64_fcvt_d_from_s(dd: u32, sn: u32) { mc_emit(0x1E22C000 | ((sn & 31) << 5) | (dd & 31)); }
fn a64_fcvt_s_from_d(sd: u32, dn: u32) { mc_emit(0x1E624000 | ((dn & 31) << 5) | (sd & 31)); }

// ---- Branches, Labels & Relocations ----------------------------------------

fn a64_b_lbl(lbl: u32) {
    g_mc_fixups.push(McFixup { insn_idx: mc_pc(), label_id: lbl, kind: FX_B, aux: 0 });
    mc_emit(0x14000000);
}

fn a64_bl_lbl(lbl: u32) {
    g_mc_fixups.push(McFixup { insn_idx: mc_pc(), label_id: lbl, kind: FX_BL, aux: 0 });
    mc_emit(0x94000000);
}

fn a64_bcond_lbl(cc: u32, lbl: u32) {
    g_mc_fixups.push(McFixup { insn_idx: mc_pc(), label_id: lbl, kind: FX_BCON, aux: cc as u8 });
    mc_emit(0x54000000 | (cc & 15));
}

fn a64_cbz_lbl(rt: u32, lbl: u32) {
    g_mc_fixups.push(McFixup { insn_idx: mc_pc(), label_id: lbl, kind: FX_CBZ, aux: rt as u8 });
    mc_emit(0xB4000000 | (rt & 31));
}

fn a64_cbnz_lbl(rt: u32, lbl: u32) {
    g_mc_fixups.push(McFixup { insn_idx: mc_pc(), label_id: lbl, kind: FX_CBNZ, aux: rt as u8 });
    mc_emit(0xB5000000 | (rt & 31));
}

fn a64_bl_import(sym_idx: u32) {
    g_mc_relocs.push(McReloc { insn_idx: mc_pc(), kind: REL_STUB_BL, rd: 0, sym_idx: sym_idx, addend: 0 });
    mc_emit(0x94000000);
}

fn a64_adrp_add(rd: u32, rel_kind: u8, addend: i64) {
    g_mc_relocs.push(McReloc { insn_idx: mc_pc(), kind: rel_kind, rd: rd as u8, sym_idx: 0, addend: addend });
    mc_emit(0x90000000 | (rd & 31)); // ADRP placeholder
    mc_emit(0x91000000 | ((rd & 31) << 5) | (rd & 31)); // ADD placeholder
}

// Encode ADRP instruction given exact PC and target virtual addresses
fn a64_encode_adrp(rd: u32, pc_vm: u64, target_vm: u64) -> u32 {
    let pc_pg = (pc_vm & ~4095) as i64;
    let tgt_pg = (target_vm & ~4095) as i64;
    let delta = (tgt_pg - pc_pg) >> 12;
    let immlo = (delta & 3) as u32;
    let immhi = ((delta >> 2) & 0x7FFFF) as u32;
    0x90000000 | (immlo << 29) | (immhi << 5) | (rd & 31)
}

fn mc_resolve_local_fixups() -> bool {
    for i in 0..g_mc_fixups.len {
        let fx = g_mc_fixups[i];
        let tgt = g_mc_labels[fx.label_id as i64];
        if tgt < 0 { return false; }
        let disp = (tgt as i64) - fx.insn_idx;
        let idx = fx.insn_idx as i64;
        if fx.kind == FX_B {
            if disp < -33554432 || disp > 33554431 { return false; }
            g_mc_code[idx] = 0x14000000 | ((disp as u32) & 0x03FFFFFF);
        } else if fx.kind == FX_BL {
            if disp < -33554432 || disp > 33554431 { return false; }
            g_mc_code[idx] = 0x94000000 | ((disp as u32) & 0x03FFFFFF);
        } else if fx.kind == FX_BCON {
            if disp < -262144 || disp > 262143 { return false; }
            g_mc_code[idx] = 0x54000000 | (((disp as u32) & 0x7FFFF) << 5) | ((fx.aux as u32) & 15);
        } else if fx.kind == FX_CBZ {
            if disp < -262144 || disp > 262143 { return false; }
            g_mc_code[idx] = 0xB4000000 | (((disp as u32) & 0x7FFFF) << 5) | ((fx.aux as u32) & 31);
        } else if fx.kind == FX_CBNZ {
            if disp < -262144 || disp > 262143 { return false; }
            g_mc_code[idx] = 0xB5000000 | (((disp as u32) & 0x7FFFF) << 5) | ((fx.aux as u32) & 31);
        }
    }
    true
}
