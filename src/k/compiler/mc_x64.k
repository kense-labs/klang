// Pure-K native x86_64 (AMD64) instruction encoder, label/relocation patcher,
// and object section buffers (zero external assembler / linker dependency).
// Shared by mc_elf.k (Linux x86_64 ELF64 PIE) and mc_pe.k (Windows x86_64 PE32+).

import strutil;
import .mc_arm64;

// Physical x86_64 general-purpose registers (0..15)
const X64_RAX: u32 = 0;
const X64_RCX: u32 = 1;
const X64_RDX: u32 = 2;
const X64_RBX: u32 = 3;
const X64_RSP: u32 = 4;
const X64_RBP: u32 = 5;
const X64_RSI: u32 = 6;
const X64_RDI: u32 = 7;
const X64_R8:  u32 = 8;
const X64_R9:  u32 = 9;
const X64_R10: u32 = 10;
const X64_R11: u32 = 11;
const X64_R12: u32 = 12;
const X64_R13: u32 = 13;
const X64_R14: u32 = 14;
const X64_R15: u32 = 15;

// x86_64 condition codes (low 4 bits of 0F 8x / 0F 9x)
const XCC_B:  u32 = 0x2; // unsigned <
const XCC_AE: u32 = 0x3; // unsigned >=
const XCC_E:  u32 = 0x4; // ==
const XCC_NE: u32 = 0x5; // !=
const XCC_BE: u32 = 0x6; // unsigned <=
const XCC_A:  u32 = 0x7; // unsigned >
const XCC_S:  u32 = 0x8; // sign < 0
const XCC_NS: u32 = 0x9; // sign >= 0
const XCC_P:  u32 = 0xA; // parity / NaN
const XCC_NP: u32 = 0xB; // not parity / ordered
const XCC_L:  u32 = 0xC; // signed <
const XCC_GE: u32 = 0xD; // signed >=
const XCC_LE: u32 = 0xE; // signed <=
const XCC_G:  u32 = 0xF; // signed >

// Import DLL tags for PE32+ / ELF needed-library routing
const X64_DLL_LIBC:     u8 = 0; // libc.so.6 (Linux) / msvcrt.dll (Windows)
const X64_DLL_KERNEL32: u8 = 1; // kernel32.dll (Windows)
const X64_DLL_LIBM:     u8 = 2; // libm.so.6 (Linux) / msvcrt.dll (Windows)

struct X64Fixup {
    disp_off: u32 = 0, // byte offset of 4-byte rel32 in g_x64_code
    next_off: u32 = 0, // byte offset of next instruction (RIP base)
    label_id: u32 = 0,
}

struct X64Reloc {
    disp_off: u32 = 0, // byte offset of 4-byte rel32 in g_x64_code
    next_off: u32 = 0, // byte offset of next instruction (RIP base)
    kind:     u8  = 0, // REL_STUB_BL, REL_RODATA, REL_DATA, REL_BSS, REL_TEXT_ADDR
    sym_idx:  u32 = 0, // import index for REL_STUB_BL
    addend:   i64 = 0, // byte offset inside target section
}

// x86_64 codegen buffers (shares g_mc_rodata, g_mc_data, g_mc_bss_size, g_mc_imp_* with mc_arm64.k)
var g_x64_code:      u8[>..<]       = [];
var g_x64_labels:    i32[>..<]      = []; // byte offset in g_x64_code or -1
var g_x64_fixups:    X64Fixup[>..<] = [];
var g_x64_relocs:    X64Reloc[>..<] = [];
var g_x64_imp_dll:   u8[>..<]       = []; // parallel to g_mc_imp_spans
var g_x64_entry_off: u32            = 0;

fn x64_reset() {
    g_x64_code.clear();
    g_x64_labels.clear();
    g_x64_fixups.clear();
    g_x64_relocs.clear();
    g_x64_imp_dll.clear();
    g_x64_entry_off = 0;
}

fn x64_pc() -> u32 {
    g_x64_code.len as u32
}

fn x64_u8(b: u32) {
    g_x64_code.push((b & 0xFF) as u8);
}

fn x64_u16(v: u32) {
    x64_u8(v);
    x64_u8(v >> 8);
}

fn x64_u32(v: u32) {
    x64_u8(v);
    x64_u8(v >> 8);
    x64_u8(v >> 16);
    x64_u8(v >> 24);
}

fn x64_u64(v: u64) {
    x64_u32((v & 0xFFFFFFFF) as u32);
    x64_u32(((v >> 32) & 0xFFFFFFFF) as u32);
}

fn x64_patch_i32(off: i64, v: i32) {
    let u = v as u32;
    g_x64_code[off] = (u & 0xFF) as u8;
    g_x64_code[off + 1] = ((u >> 8) & 0xFF) as u8;
    g_x64_code[off + 2] = ((u >> 16) & 0xFF) as u8;
    g_x64_code[off + 3] = ((u >> 24) & 0xFF) as u8;
}

fn x64_new_label() -> u32 {
    let id = g_x64_labels.len as u32;
    g_x64_labels.push(-1);
    id
}

fn x64_bind_label(id: u32) {
    // Peephole: elide a redundant unconditional `JMP rel32 id` immediately preceding label `id`.
    if g_x64_fixups.len > 0 && g_x64_code.len >= 5 {
        let last = g_x64_fixups[g_x64_fixups.len - 1];
        if last.label_id == id && last.next_off == g_x64_code.len as u32 &&
           last.disp_off >= 1 && g_x64_code[(last.disp_off - 1) as i64] == 0xE9 {
            g_x64_fixups.pop_n(1);
            g_x64_code.pop_n(5);
        }
    }
    g_x64_labels[id as i64] = g_x64_code.len as i32;
}

fn x64_intern_import(sym: const u8[:], dll: u8) -> u32 {
    for i in 0..g_mc_imp_spans.len {
        let sp = g_mc_imp_spans[i];
        if sp.len == sym.len &&
           sh_bytes_eq(g_mc_imp_names[(sp.off as i64)..((sp.off + sp.len) as i64)], sym) {
            return i as u32;
        }
    }
    let idx = mc_intern_import(sym);
    while g_x64_imp_dll.len <= idx { g_x64_imp_dll.push(X64_DLL_LIBC); }
    g_x64_imp_dll[idx as i64] = dll;
    idx
}

// Map shared CC_* (from mc_arm64.k) to x86_64 condition nibble
fn x64_cc(cc: u32) -> u32 {
    if cc == CC_EQ { return XCC_E; }
    if cc == CC_NE { return XCC_NE; }
    if cc == CC_HS { return XCC_AE; }
    if cc == CC_LO { return XCC_B; }
    if cc == CC_HI { return XCC_A; }
    if cc == CC_LS { return XCC_BE; }
    if cc == CC_GE { return XCC_GE; }
    if cc == CC_LT { return XCC_L; }
    if cc == CC_GT { return XCC_G; }
    if cc == CC_LE { return XCC_LE; }
    if cc == CC_MI { return XCC_B; }
    if cc == CC_PL { return XCC_AE; }
    XCC_E
}

// ---- REX / ModRM / SIB Encoding Helpers ------------------------------------

fn x64_rex(w: bool, r: u32, x: u32, b: u32, force: bool) {
    var v: u32 = 0x40;
    if w { v |= 0x08; }
    if (r & 8) != 0 { v |= 0x04; }
    if (x & 8) != 0 { v |= 0x02; }
    if (b & 8) != 0 { v |= 0x01; }
    if force || v != 0x40 { x64_u8(v); }
}

fn x64_modrm_rr(reg: u32, rm: u32) {
    x64_u8(0xC0 | ((reg & 7) << 3) | (rm & 7));
}

// Emit ModRM + optional SIB + disp for [base + disp]
fn x64_modrm_mem(reg: u32, base: u32, disp: i64) {
    let b3 = base & 7;
    let r3 = reg & 7;
    if disp == 0 && b3 != 5 {
        x64_u8((r3 << 3) | b3);
        if b3 == 4 { x64_u8(0x24); }
    } else if disp >= -128 && disp <= 127 {
        x64_u8(0x40 | (r3 << 3) | b3);
        if b3 == 4 { x64_u8(0x24); }
        x64_u8((disp as u32) & 0xFF);
    } else {
        x64_u8(0x80 | (r3 << 3) | b3);
        if b3 == 4 { x64_u8(0x24); }
        x64_u32((disp as i32) as u32);
    }
}

// Emit ModRM + SIB for [base + idx * (1 << scale_log2)] (scale_log2 in 0..3, idx != RSP)
fn x64_modrm_sib(reg: u32, base: u32, idx: u32, scale_log2: u32) {
    let b3 = base & 7;
    let i3 = idx & 7;
    let r3 = reg & 7;
    let need_d8 = b3 == 5; // RBP/R13 require disp8=0 with mod=01
    let mod_b: u32 = if need_d8 { 0x40 } else { 0x00 };
    x64_u8(mod_b | (r3 << 3) | 4);
    x64_u8(((scale_log2 & 3) << 6) | (i3 << 3) | b3);
    if need_d8 { x64_u8(0); }
}

// ---- Core x86_64 Instructions ----------------------------------------------

fn x64_nop() { x64_u8(0x90); }
fn x64_ret() { x64_u8(0xC3); }

fn x64_push(r: u32) {
    if (r & 8) != 0 { x64_u8(0x41); }
    x64_u8(0x50 | (r & 7));
}

fn x64_pop(r: u32) {
    if (r & 8) != 0 { x64_u8(0x41); }
    x64_u8(0x58 | (r & 7));
}

fn x64_mov_rr(dst: u32, src: u32) {
    if dst == src { return; }
    x64_rex(true, src, 0, dst, false);
    x64_u8(0x89);
    x64_modrm_rr(src, dst);
}

fn x64_mov_r32_r32(dst: u32, src: u32) {
    // 32-bit move (zero-extends to 64 bits!)
    x64_rex(false, src, 0, dst, false);
    x64_u8(0x89);
    x64_modrm_rr(src, dst);
}

fn x64_xor_r32_r32(dst: u32, src: u32) {
    x64_rex(false, src, 0, dst, false);
    x64_u8(0x31);
    x64_modrm_rr(src, dst);
}

fn x64_mov_imm64(dst: u32, val: u64) {
    if val == 0 {
        x64_xor_r32_r32(dst, dst); // 2-3 byte zero idiom!
        return;
    }
    if val <= 0xFFFFFFFF {
        // MOV r32, imm32 (zero-extends to 64-bit, 5-6 bytes instead of 10!)
        x64_rex(false, 0, 0, dst, false);
        x64_u8(0xB8 | (dst & 7));
        x64_u32(val as u32);
        return;
    }
    let sv = val as i64;
    if sv >= -2147483648 && sv <= 2147483647 {
        // MOV r/m64, sign-extended imm32 (7 bytes)
        x64_rex(true, 0, 0, dst, false);
        x64_u8(0xC7);
        x64_modrm_rr(0, dst);
        x64_u32((sv as i32) as u32);
        return;
    }
    // MOVABS r64, imm64 (10 bytes)
    x64_rex(true, 0, 0, dst, false);
    x64_u8(0xB8 | (dst & 7));
    x64_u64(val);
}

fn x64_mov_i64(dst: u32, val: i64) {
    x64_mov_imm64(dst, val as u64);
}

// LEA dst, [base + disp] (handles arbitrary 64-bit offsets cleanly)
fn x64_lea_disp(dst: u32, base: u32, disp: i64) {
    if disp == 0 {
        x64_mov_rr(dst, base);
        return;
    }
    if disp >= -2147483648 && disp <= 2147483647 {
        x64_rex(true, dst, 0, base, false);
        x64_u8(0x8D);
        x64_modrm_mem(dst, base, disp);
        return;
    }
    // Fallback for huge >2GB displacement
    if dst == base {
        let tmp = if dst == X64_R11 { X64_R10 } else { X64_R11 };
        x64_mov_i64(tmp, disp);
        x64_add_rr(dst, tmp);
    } else {
        x64_mov_i64(dst, disp);
        x64_add_rr(dst, base);
    }
}

// LEA dst, [base + idx * (1 << sh)] for sh in 0..3
fn x64_lea_sib(dst: u32, base: u32, idx: u32, sh: u32) {
    x64_rex(true, dst, idx, base, false);
    x64_u8(0x8D);
    x64_modrm_sib(dst, base, idx, sh);
}

// ---- Integer ALU (64-bit 2-operand) ----------------------------------------

fn x64_alu_rr(op: u32, dst: u32, src: u32) {
    x64_rex(true, src, 0, dst, false);
    x64_u8(op);
    x64_modrm_rr(src, dst);
}

fn x64_add_rr(dst: u32, src: u32) { x64_alu_rr(0x01, dst, src); }
fn x64_add_r_mem(dst: u32, base: u32, disp: i64) {
    x64_rex(true, dst, 0, base, false);
    x64_u8(0x03);
    x64_modrm_mem(dst, base, disp);
}
fn x64_sub_rr(dst: u32, src: u32) { x64_alu_rr(0x29, dst, src); }
fn x64_and_rr(dst: u32, src: u32) { x64_alu_rr(0x21, dst, src); }
fn x64_or_rr(dst: u32, src: u32)  { x64_alu_rr(0x09, dst, src); }
fn x64_xor_rr(dst: u32, src: u32) { x64_alu_rr(0x31, dst, src); }
fn x64_cmp_rr(a: u32, b: u32)     { x64_alu_rr(0x39, a, b); }
fn x64_test_rr(a: u32, b: u32)    { x64_alu_rr(0x85, a, b); }

// 64-bit ALU reg, sign-extended imm8 or imm32 (ext: 0=ADD, 4=AND, 5=SUB, 6=XOR, 7=CMP, 1=OR)
fn x64_alu_imm32(ext: u32, dst: u32, imm: i64) {
    if imm >= -128 && imm <= 127 {
        x64_rex(true, 0, 0, dst, false);
        x64_u8(0x83);
        x64_modrm_rr(ext, dst);
        x64_u8((imm as u32) & 0xFF);
        return;
    }
    x64_rex(true, 0, 0, dst, false);
    x64_u8(0x81);
    x64_modrm_rr(ext, dst);
    x64_u32((imm as i32) as u32);
}

fn x64_add_imm(dst: u32, imm: i64) {
    if imm == 0 { return; }
    if imm >= -2147483648 && imm <= 2147483647 { x64_alu_imm32(0, dst, imm); return; }
    let tmp = if dst == X64_R11 { X64_R10 } else { X64_R11 };
    x64_mov_i64(tmp, imm);
    x64_add_rr(dst, tmp);
}

fn x64_sub_imm(dst: u32, imm: i64) {
    if imm == 0 { return; }
    if imm >= -2147483648 && imm <= 2147483647 { x64_alu_imm32(5, dst, imm); return; }
    let tmp = if dst == X64_R11 { X64_R10 } else { X64_R11 };
    x64_mov_i64(tmp, imm);
    x64_sub_rr(dst, tmp);
}

// Always emit 7-byte `SUB rsp, imm32` so prologue can patch frame size in-place!
fn x64_sub_rsp_imm32_patchable() -> u32 {
    x64_rex(true, 0, 0, X64_RSP, false);
    x64_u8(0x81);
    x64_modrm_rr(5, X64_RSP);
    let off = x64_pc();
    x64_u32(0);
    off
}

// Patch `x64_sub_rsp_imm32_patchable()`: if bytes==0, overwrite with a single 7-byte 0-uop NOP.
fn x64_patch_sub_rsp_or_nop(off: i64, bytes: i32) {
    if bytes == 0 && off >= 3 {
        let p = off - 3;
        g_x64_code[p]     = 0x0F;
        g_x64_code[p + 1] = 0x1F;
        g_x64_code[p + 2] = 0x80;
        g_x64_code[p + 3] = 0x00;
        g_x64_code[p + 4] = 0x00;
        g_x64_code[p + 5] = 0x00;
        g_x64_code[p + 6] = 0x00;
        return;
    }
    x64_patch_i32(off, bytes);
}

fn x64_or_imm(dst: u32, imm: i64) {
    if imm >= -2147483648 && imm <= 2147483647 { x64_alu_imm32(1, dst, imm); return; }
    let tmp = if dst == X64_R11 { X64_R10 } else { X64_R11 };
    x64_mov_i64(tmp, imm);
    x64_or_rr(dst, tmp);
}

fn x64_xor_imm(dst: u32, imm: i64) {
    if imm >= -2147483648 && imm <= 2147483647 { x64_alu_imm32(6, dst, imm); return; }
    let tmp = if dst == X64_R11 { X64_R10 } else { X64_R11 };
    x64_mov_i64(tmp, imm);
    x64_xor_rr(dst, tmp);
}

fn x64_and_imm(dst: u32, imm: i64) {
    if imm >= -2147483648 && imm <= 2147483647 { x64_alu_imm32(4, dst, imm); return; }
    let tmp = if dst == X64_R11 { X64_R10 } else { X64_R11 };
    x64_mov_i64(tmp, imm);
    x64_and_rr(dst, tmp);
}

fn x64_cmp_imm(dst: u32, imm: i64) {
    if imm == 0 {
        // TEST dst, dst is shorter than CMP dst, 0 — Wait: TEST clears CF/OF!
        // Use CMP dst, 0 so unsigned comparisons (CC_HS/CC_LO/CC_HI/CC_LS) stay 100% exact!
        x64_alu_imm32(7, dst, 0);
        return;
    }
    if imm >= -2147483648 && imm <= 2147483647 { x64_alu_imm32(7, dst, imm); return; }
    let tmp = if dst == X64_R11 { X64_R10 } else { X64_R11 };
    x64_mov_i64(tmp, imm);
    x64_cmp_rr(dst, tmp);
}

fn x64_imul_rr(dst: u32, src: u32) {
    x64_rex(true, dst, 0, src, false);
    x64_u8(0x0F);
    x64_u8(0xAF);
    x64_modrm_rr(dst, src);
}

fn x64_neg(dst: u32) {
    x64_rex(true, 0, 0, dst, false);
    x64_u8(0xF7);
    x64_modrm_rr(3, dst);
}

fn x64_not(dst: u32) {
    x64_rex(true, 0, 0, dst, false);
    x64_u8(0xF7);
    x64_modrm_rr(2, dst);
}

fn x64_cqo() {
    x64_u8(0x48);
    x64_u8(0x99);
}

fn x64_idiv(src: u32) {
    x64_rex(true, 0, 0, src, false);
    x64_u8(0xF7);
    x64_modrm_rr(7, src);
}

fn x64_div(src: u32) {
    x64_rex(true, 0, 0, src, false);
    x64_u8(0xF7);
    x64_modrm_rr(6, src);
}

// Shifts: ext 4=SHL, 5=SHR, 7=SAR
fn x64_shift_imm(ext: u32, dst: u32, sh: u32) {
    let s = sh & 63;
    if s == 0 { return; }
    x64_rex(true, 0, 0, dst, false);
    if s == 1 {
        x64_u8(0xD1);
        x64_modrm_rr(ext, dst);
    } else {
        x64_u8(0xC1);
        x64_modrm_rr(ext, dst);
        x64_u8(s);
    }
}

fn x64_shift_cl(ext: u32, dst: u32) {
    x64_rex(true, 0, 0, dst, false);
    x64_u8(0xD3);
    x64_modrm_rr(ext, dst);
}

fn x64_shift_mem_cl(ext: u32, base: u32, disp: i64) {
    x64_rex(true, 0, 0, base, false);
    x64_u8(0xD3);
    x64_modrm_mem(ext, base, disp);
}

// SETcc dst (zero-extended into 64-bit dst)
fn x64_setcc_zext(dst: u32, xcc: u32) {
    // Emit SETcc dst8 (force REX when dst in 4..7 so it targets SPL/BPL/SIL/DIL, not AH..BH)
    x64_rex(false, 0, 0, dst, dst >= 4 && dst <= 7);
    x64_u8(0x0F);
    x64_u8(0x90 | (xcc & 0xF));
    x64_modrm_rr(0, dst);
    // MOVZX r32, r8 (zero-extends all 64 bits of dst!)
    x64_rex(false, dst, 0, dst, dst >= 4 && dst <= 7);
    x64_u8(0x0F);
    x64_u8(0xB6);
    x64_modrm_rr(dst, dst);
}

// Sign / zero extensions (dst = ext(src))
fn x64_sxtb(dst: u32, src: u32) {
    x64_rex(true, dst, 0, src, false);
    x64_u8(0x0F); x64_u8(0xBE); x64_modrm_rr(dst, src);
}
fn x64_sxth(dst: u32, src: u32) {
    x64_rex(true, dst, 0, src, false);
    x64_u8(0x0F); x64_u8(0xBF); x64_modrm_rr(dst, src);
}
fn x64_sxtw(dst: u32, src: u32) {
    x64_rex(true, dst, 0, src, false);
    x64_u8(0x63); x64_modrm_rr(dst, src);
}
fn x64_uxtb(dst: u32, src: u32) {
    x64_rex(false, dst, 0, src, src >= 4 && src <= 7);
    x64_u8(0x0F); x64_u8(0xB6); x64_modrm_rr(dst, src);
}
fn x64_uxth(dst: u32, src: u32) {
    x64_rex(false, dst, 0, src, false);
    x64_u8(0x0F); x64_u8(0xB7); x64_modrm_rr(dst, src);
}
fn x64_uxtw(dst: u32, src: u32) {
    x64_mov_r32_r32(dst, src);
}

// ---- Memory Load / Store ---------------------------------------------------

fn x64_ld_mem(dst: u32, base: u32, disp: i64, size: i64, signed_ext: bool) {
    if size == 8 {
        x64_rex(true, dst, 0, base, false);
        x64_u8(0x8B);
        x64_modrm_mem(dst, base, disp);
    } else if size == 4 {
        if signed_ext {
            x64_rex(true, dst, 0, base, false);
            x64_u8(0x63); // MOVSXD r64, r/m32
            x64_modrm_mem(dst, base, disp);
        } else {
            x64_rex(false, dst, 0, base, false);
            x64_u8(0x8B); // MOV r32, r/m32 (zero-extends to 64)
            x64_modrm_mem(dst, base, disp);
        }
    } else if size == 2 {
        if signed_ext {
            x64_rex(true, dst, 0, base, false);
            x64_u8(0x0F); x64_u8(0xBF); // MOVSX r64, r/m16
            x64_modrm_mem(dst, base, disp);
        } else {
            x64_rex(false, dst, 0, base, false);
            x64_u8(0x0F); x64_u8(0xB7); // MOVZX r32, r/m16
            x64_modrm_mem(dst, base, disp);
        }
    } else {
        if signed_ext {
            x64_rex(true, dst, 0, base, false);
            x64_u8(0x0F); x64_u8(0xBE); // MOVSX r64, r/m8
            x64_modrm_mem(dst, base, disp);
        } else {
            x64_rex(false, dst, 0, base, false);
            x64_u8(0x0F); x64_u8(0xB6); // MOVZX r32, r/m8
            x64_modrm_mem(dst, base, disp);
        }
    }
}

fn x64_st_mem(src: u32, base: u32, disp: i64, size: i64) {
    if size == 8 {
        x64_rex(true, src, 0, base, false);
        x64_u8(0x89);
        x64_modrm_mem(src, base, disp);
    } else if size == 4 {
        x64_rex(false, src, 0, base, false);
        x64_u8(0x89);
        x64_modrm_mem(src, base, disp);
    } else if size == 2 {
        x64_u8(0x66);
        x64_rex(false, src, 0, base, false);
        x64_u8(0x89);
        x64_modrm_mem(src, base, disp);
    } else {
        x64_rex(false, src, 0, base, src >= 4 && src <= 7);
        x64_u8(0x88);
        x64_modrm_mem(src, base, disp);
    }
}

fn x64_st_zero(base: u32, disp: i64, size: i64) {
    if size == 8 {
        x64_rex(true, 0, 0, base, false);
        x64_u8(0xC7);
        x64_modrm_mem(0, base, disp);
        x64_u32(0);
    } else if size == 4 {
        x64_rex(false, 0, 0, base, false);
        x64_u8(0xC7);
        x64_modrm_mem(0, base, disp);
        x64_u32(0);
    } else if size == 2 {
        x64_u8(0x66);
        x64_rex(false, 0, 0, base, false);
        x64_u8(0xC7);
        x64_modrm_mem(0, base, disp);
        x64_u16(0);
    } else {
        x64_rex(false, 0, 0, base, false);
        x64_u8(0xC6);
        x64_modrm_mem(0, base, disp);
        x64_u8(0);
    }
}

// ---- SSE2 Scalar IEEE-754 Floating-Point (XMM0..XMM15) ---------------------

fn x64_movq_xmm_gp(xmm: u32, gp: u32) {
    x64_u8(0x66);
    x64_rex(true, xmm, 0, gp, false);
    x64_u8(0x0F); x64_u8(0x6E);
    x64_modrm_rr(xmm, gp);
}

fn x64_movq_gp_xmm(gp: u32, xmm: u32) {
    x64_u8(0x66);
    x64_rex(true, xmm, 0, gp, false);
    x64_u8(0x0F); x64_u8(0x7E);
    x64_modrm_rr(xmm, gp);
}

fn x64_movd_xmm_gp(xmm: u32, gp: u32) {
    x64_u8(0x66);
    x64_rex(false, xmm, 0, gp, false);
    x64_u8(0x0F); x64_u8(0x6E);
    x64_modrm_rr(xmm, gp);
}

fn x64_movd_gp_xmm(gp: u32, xmm: u32) {
    x64_u8(0x66);
    x64_rex(false, xmm, 0, gp, false);
    x64_u8(0x0F); x64_u8(0x7E);
    x64_modrm_rr(xmm, gp);
}

fn x64_sse_op(pfx: u32, op: u32, dst: u32, src: u32) {
    x64_u8(pfx);
    x64_rex(false, dst, 0, src, false);
    x64_u8(0x0F); x64_u8(op);
    x64_modrm_rr(dst, src);
}

fn x64_addsd(d: u32, s: u32) { x64_sse_op(0xF2, 0x58, d, s); }
fn x64_subsd(d: u32, s: u32) { x64_sse_op(0xF2, 0x5C, d, s); }
fn x64_mulsd(d: u32, s: u32) { x64_sse_op(0xF2, 0x59, d, s); }
fn x64_divsd(d: u32, s: u32) { x64_sse_op(0xF2, 0x5E, d, s); }
fn x64_addss(d: u32, s: u32) { x64_sse_op(0xF3, 0x58, d, s); }
fn x64_subss(d: u32, s: u32) { x64_sse_op(0xF3, 0x5C, d, s); }
fn x64_mulss(d: u32, s: u32) { x64_sse_op(0xF3, 0x59, d, s); }
fn x64_divss(d: u32, s: u32) { x64_sse_op(0xF3, 0x5E, d, s); }

fn x64_ucomisd(a: u32, b: u32) {
    x64_u8(0x66);
    x64_rex(false, a, 0, b, false);
    x64_u8(0x0F); x64_u8(0x2E);
    x64_modrm_rr(a, b);
}

fn x64_ucomiss(a: u32, b: u32) {
    x64_rex(false, a, 0, b, false);
    x64_u8(0x0F); x64_u8(0x2E);
    x64_modrm_rr(a, b);
}

fn x64_cvtsi2sd(xmm: u32, gp: u32) {
    x64_u8(0xF2);
    x64_rex(true, xmm, 0, gp, false);
    x64_u8(0x0F); x64_u8(0x2A);
    x64_modrm_rr(xmm, gp);
}

fn x64_cvtsi2ss(xmm: u32, gp: u32) {
    x64_u8(0xF3);
    x64_rex(true, xmm, 0, gp, false);
    x64_u8(0x0F); x64_u8(0x2A);
    x64_modrm_rr(xmm, gp);
}

fn x64_cvttsd2si(gp: u32, xmm: u32) {
    x64_u8(0xF2);
    x64_rex(true, gp, 0, xmm, false);
    x64_u8(0x0F); x64_u8(0x2C);
    x64_modrm_rr(gp, xmm);
}

fn x64_cvttss2si(gp: u32, xmm: u32) {
    x64_u8(0xF3);
    x64_rex(true, gp, 0, xmm, false);
    x64_u8(0x0F); x64_u8(0x2C);
    x64_modrm_rr(gp, xmm);
}

fn x64_cvtss2sd(d: u32, s: u32) { x64_sse_op(0xF3, 0x5A, d, s); }
fn x64_cvtsd2ss(d: u32, s: u32) { x64_sse_op(0xF2, 0x5A, d, s); }

// ---- Branches, Calls, RIP-Relative Relocations & Fixup Resolution ----------

fn x64_jmp_lbl(lbl: u32) {
    x64_u8(0xE9);
    let disp_off = x64_pc();
    x64_u32(0);
    g_x64_fixups.push(X64Fixup { disp_off: disp_off, next_off: x64_pc(), label_id: lbl });
}

fn x64_call_lbl(lbl: u32) {
    x64_u8(0xE8);
    let disp_off = x64_pc();
    x64_u32(0);
    g_x64_fixups.push(X64Fixup { disp_off: disp_off, next_off: x64_pc(), label_id: lbl });
}

fn x64_jcc_lbl(xcc: u32, lbl: u32) {
    x64_u8(0x0F);
    x64_u8(0x80 | (xcc & 0xF));
    let disp_off = x64_pc();
    x64_u32(0);
    g_x64_fixups.push(X64Fixup { disp_off: disp_off, next_off: x64_pc(), label_id: lbl });
}

fn x64_call_import(sym_idx: u32) {
    x64_u8(0xE8);
    let disp_off = x64_pc();
    x64_u32(0);
    g_x64_relocs.push(X64Reloc {
        disp_off: disp_off, next_off: x64_pc(),
        kind: REL_STUB_BL, sym_idx: sym_idx, addend: 0,
    });
}

fn x64_lea_rel(dst: u32, rel_kind: u8, addend: i64) {
    x64_rex(true, dst, 0, 0, false);
    x64_u8(0x8D);
    x64_u8(((dst & 7) << 3) | 5); // mod=00, rm=101 -> [rip + disp32]
    let disp_off = x64_pc();
    x64_u32(0);
    g_x64_relocs.push(X64Reloc {
        disp_off: disp_off, next_off: x64_pc(),
        kind: rel_kind, sym_idx: 0, addend: addend,
    });
}

fn x64_resolve_local_fixups() -> bool {
    for i in 0..g_x64_fixups.len {
        let fx = g_x64_fixups[i];
        let tgt = g_x64_labels[fx.label_id as i64];
        if tgt < 0 { return false; }
        let disp = (tgt as i64) - fx.next_off;
        if disp < -2147483648 || disp > 2147483647 { return false; }
        x64_patch_i32(fx.disp_off, disp as i32);
    }
    true
}
