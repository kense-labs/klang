// Pure-K Linux x86_64 (x86_64-unknown-linux-gnu) ELF64 PIE executable emitter.
// Produces a directly executable, dynamically linked (libc.so.6 / libm.so.6 via
// DT_BIND_NOW + R_X86_64_GLOB_DAT) ELF64 PIE binary with ZERO external gcc/ld calls.

import strutil;
import .mc_arm64;
import .mc_x64;

const ELF_PAGE:     u64 = 4096;
const ELF_PAGE_A64: u64 = 65536;

fn elf_is_libm_sym(s: const u8[:]) -> bool {
    s == "sin" || s == "cos" || s == "tan" || s == "asin" || s == "acos" ||
    s == "atan" || s == "atan2" || s == "sqrt" || s == "pow" || s == "exp" ||
    s == "exp2" || s == "expm1" || s == "log" || s == "log2" || s == "log10" ||
    s == "log1p" || s == "logb" || s == "ilogb" || s == "scalbn" || s == "ldexp" ||
    s == "frexp" || s == "modf" || s == "floor" || s == "ceil" || s == "trunc" ||
    s == "round" || s == "rint" || s == "nearbyint" || s == "fabs" || s == "fmod" ||
    s == "remainder" || s == "remquo" || s == "fma" || s == "hypot" || s == "cbrt" ||
    s == "fmin" || s == "fmax" || s == "fdim" || s == "nextafter" || s == "copysign" ||
    s == "sinh" || s == "cosh" || s == "tanh" || s == "asinh" || s == "acosh" ||
    s == "atanh" || s == "erf" || s == "erfc" || s == "tgamma" || s == "lgamma" ||
    s == "sinf" || s == "cosf" || s == "tanf" || s == "asinf" || s == "acosf" ||
    s == "atanf" || s == "atan2f" || s == "sqrtf" || s == "powf" || s == "expf" ||
    s == "exp2f" || s == "expm1f" || s == "logf" || s == "log2f" || s == "log10f" ||
    s == "log1pf" || s == "logbf" || s == "ilogbf" || s == "scalbnf" || s == "ldexpf" ||
    s == "frexpf" || s == "modff" || s == "floorf" || s == "ceilf" || s == "truncf" ||
    s == "roundf" || s == "rintf" || s == "nearbyintf" || s == "fabsf" || s == "fmodf" ||
    s == "remainderf" || s == "remquof" || s == "fmaf" || s == "hypotf" || s == "cbrtf" ||
    s == "fminf" || s == "fmaxf" || s == "fdimf" || s == "nextafterf" || s == "copysignf" ||
    s == "sinhf" || s == "coshf" || s == "tanhf" || s == "asinhf" || s == "acoshf" ||
    s == "atanhf" || s == "erff" || s == "erfcf" || s == "tgammaf" || s == "lgammaf"
}

fn elf_align_u64(v: u64, al: u64) -> u64 {
    let rem = v % al;
    if rem == 0 { v } else { v + (al - rem) }
}

fn elf_u16(out: u8[>..]&, v: u16) {
    out.push((v & 0xFF) as u8);
    out.push(((v >> 8) & 0xFF) as u8);
}

fn elf_u32(out: u8[>..]&, v: u32) {
    out.push((v & 0xFF) as u8);
    out.push(((v >> 8) & 0xFF) as u8);
    out.push(((v >> 16) & 0xFF) as u8);
    out.push(((v >> 24) & 0xFF) as u8);
}

fn elf_u64(out: u8[>..]&, v: u64) {
    elf_u32(out, (v & 0xFFFFFFFF) as u32);
    elf_u32(out, ((v >> 32) & 0xFFFFFFFF) as u32);
}

fn elf_pad_to(out: u8[>..]&, target_len: i64) {
    while out.len < target_len { out.push(0); }
}

fn elf_phdr(out: u8[>..]&, p_type: u32, p_flags: u32, p_offset: u64,
            p_vaddr: u64, p_filesz: u64, p_memsz: u64, p_align: u64) {
    elf_u32(out, p_type);
    elf_u32(out, p_flags);
    elf_u64(out, p_offset);
    elf_u64(out, p_vaddr);
    elf_u64(out, p_vaddr); // p_paddr
    elf_u64(out, p_filesz);
    elf_u64(out, p_memsz);
    elf_u64(out, p_align);
}

fn elf_shdr(out: u8[>..]&, sh_name: u32, sh_type: u32, sh_flags: u64, sh_addr: u64,
            sh_offset: u64, sh_size: u64, sh_link: u32, sh_info: u32,
            sh_addralign: u64, sh_entsize: u64) {
    elf_u32(out, sh_name);
    elf_u32(out, sh_type);
    elf_u64(out, sh_flags);
    elf_u64(out, sh_addr);
    elf_u64(out, sh_offset);
    elf_u64(out, sh_size);
    elf_u32(out, sh_link);
    elf_u32(out, sh_info);
    elf_u64(out, sh_addralign);
    elf_u64(out, sh_entsize);
}

fn elf_dyn(out: u8[>..]&, tag: u64, val: u64) {
    elf_u64(out, tag);
    elf_u64(out, val);
}

fn elf_strtab_add(tab: u8[>..]&, s: const u8[:]) -> u32 {
    let off = tab.len as u32;
    tab.append(s);
    tab.push(0);
    off
}

// Assemble final Linux x86_64 ELF64 PIE executable from g_x64_* / g_mc_* buffers.
fn mc_emit_elf_x64(out: u8[>..]&) -> bool {
    out.clear();
    if !x64_resolve_local_fixups() { return false; }

    let n_imports = g_mc_imp_spans.len;
    var need_libm = false;
    for i in 0..n_imports {
        if i < g_x64_imp_dll.len && g_x64_imp_dll[i] == X64_DLL_LIBM { need_libm = true; }
    }

    // Build .dynstr
    var dynstr: u8[>..] = [];
    dynstr.push(0);
    let str_libc = elf_strtab_add(dynstr, "libc.so.6");
    let str_libm = if need_libm { elf_strtab_add(dynstr, "libm.so.6") } else { 0 };
    var sym_name_offs: u32[>..] = [];
    for i in 0..n_imports {
        let sp = g_mc_imp_spans[i];
        let s = g_mc_imp_names[(sp.off as i64)..((sp.off + sp.len) as i64)];
        sym_name_offs.push(elf_strtab_add(dynstr, s));
    }

    // Build .shstrtab (makes `readelf -S` and `objdump -d` work cleanly)
    var shstr: u8[>..] = [];
    shstr.push(0);
    let sh_n_interp = elf_strtab_add(shstr, ".interp");
    let sh_n_hash = elf_strtab_add(shstr, ".hash");
    let sh_n_dynsym = elf_strtab_add(shstr, ".dynsym");
    let sh_n_dynstr = elf_strtab_add(shstr, ".dynstr");
    let sh_n_rela = elf_strtab_add(shstr, ".rela.dyn");
    let sh_n_text = elf_strtab_add(shstr, ".text");
    let sh_n_plt = elf_strtab_add(shstr, ".plt");
    let sh_n_rodata = elf_strtab_add(shstr, ".rodata");
    let sh_n_dynamic = elf_strtab_add(shstr, ".dynamic");
    let sh_n_got = elf_strtab_add(shstr, ".got");
    let sh_n_data = elf_strtab_add(shstr, ".data");
    let sh_n_bss = elf_strtab_add(shstr, ".bss");
    let sh_n_shstr = elf_strtab_add(shstr, ".shstrtab");

    let interp_str: const u8[:] = "/lib64/ld-linux-x86-64.so.2";
    let interp_sz = (interp_str.len + 1) as u64; // 28 bytes

    // ---- Segment 1 (R+X): ELF header + 6 PHDRs + dynamic metadata + .text + .plt + .rodata ----
    let phnum: u64 = 6;
    let phoff: u64 = 64;
    let phsz:  u64 = phnum * 56; // 336

    let interp_off = phoff + phsz; // 400
    let hash_off = elf_align_u64(interp_off + interp_sz, 8);
    let hash_sz = ((2 + 1 + (n_imports + 1)) * 4) as u64; // nbucket=1, nchain=n_imports+1

    let dynsym_off = elf_align_u64(hash_off + hash_sz, 8);
    let dynsym_sz = ((n_imports + 1) * 24) as u64;

    let dynstr_off = dynsym_off + dynsym_sz;
    let dynstr_sz = dynstr.len as u64;

    let rela_off = elf_align_u64(dynstr_off + dynstr_sz, 8);
    let rela_sz = (n_imports * 24) as u64;

    let text_off = elf_align_u64(rela_off + rela_sz, 16);
    let text_sz = g_x64_code.len as u64;

    let plt_off = elf_align_u64(text_off + text_sz, 16);
    let plt_sz = (n_imports * 6) as u64; // 6-byte `FF 25 <rip_rel32>` per import

    let rodata_off = elf_align_u64(plt_off + plt_sz, 16);
    let rodata_sz = g_mc_rodata.len as u64;

    let rx_filesz = rodata_off + rodata_sz;

    // ---- Segment 2 (R+W): .dynamic + .got + .data + .bss ----
    let rw_off = elf_align_u64(rx_filesz, ELF_PAGE);
    let rw_vaddr = rw_off; // Exact page congruence for ET_DYN PIE

    // Count .dynamic entries:
    //   NEEDED(libc) + [NEEDED(libm)] + HASH + STRTAB + SYMTAB + STRSZ + SYMENT +
    //   [RELA + RELASZ + RELAENT] + FLAGS + FLAGS_1 + NULL
    var n_dyn: u64 = 9;
    if need_libm { n_dyn += 1; }
    if n_imports > 0 { n_dyn += 3; }
    let dynamic_off = rw_off;
    let dynamic_sz = n_dyn * 16;

    let got_off = elf_align_u64(dynamic_off + dynamic_sz, 8);
    let got_sz = (n_imports * 8) as u64;

    let data_off = elf_align_u64(got_off + got_sz, 16);
    let data_sz = g_mc_data.len as u64;

    let bss_vaddr = elf_align_u64(data_off + data_sz, 16);
    let bss_sz = g_mc_bss_size as u64;

    let rw_filesz = (data_off + data_sz) - rw_off;
    let rw_memsz = (bss_vaddr + bss_sz) - rw_vaddr;

    // Non-alloc section metadata at end of file (.shstrtab + section headers)
    let shstr_off = data_off + data_sz;
    let shstr_sz = shstr.len as u64;
    let shoff = elf_align_u64(shstr_off + shstr_sz, 8);
    let shnum:    u16 = 14; // NULL + 12 sections + .shstrtab
    let shstrndx: u16 = 13;

    // ---- Patch all x86_64 RIP-relative relocations now that virtual addresses are final ----
    for i in 0..g_x64_relocs.len {
        let r = g_x64_relocs[i];
        let next_vm = text_off + r.next_off;
        var tgt_vm: u64 = rodata_off;
        if r.kind == REL_STUB_BL {
            tgt_vm = plt_off + ((r.sym_idx as u64) * 6);
        } else {
            if r.kind == REL_DATA { tgt_vm = data_off; }
            else if r.kind == REL_BSS { tgt_vm = bss_vaddr; }
            else if r.kind == REL_TEXT_ADDR { tgt_vm = text_off; }
            tgt_vm = ((tgt_vm as i64) + r.addend) as u64;
        }
        let disp = (tgt_vm as i64) - (next_vm as i64);
        if disp < -2147483648 || disp > 2147483647 { return false; }
        x64_patch_i32(r.disp_off, disp as i32);
    }

    // ---- 1. ELF64 Header (64 bytes) ----
    out.push(0x7F); out.push('E'); out.push('L'); out.push('F');
    out.push(2); // ELFCLASS64
    out.push(1); // ELFDATA2LSB
    out.push(1); // EV_CURRENT
    out.push(0); // ELFOSABI_NONE
    for _ in 0..8 { out.push(0); }
    elf_u16(out, 3);  // ET_DYN (PIE executable)
    elf_u16(out, 62); // EM_X86_64
    elf_u32(out, 1);  // EV_CURRENT
    elf_u64(out, text_off + g_x64_entry_off); // e_entry
    elf_u64(out, phoff);
    elf_u64(out, shoff);
    elf_u32(out, 0);  // e_flags
    elf_u16(out, 64); // e_ehsize
    elf_u16(out, 56); // e_phentsize
    elf_u16(out, phnum as u16);
    elf_u16(out, 64); // e_shentsize
    elf_u16(out, shnum);
    elf_u16(out, shstrndx);

    // ---- 2. Program Headers (6 * 56 = 336 bytes) ----
    elf_phdr(out, 6, 4, phoff, phoff, phsz, phsz, 8);                       // PT_PHDR (R)
    elf_phdr(out, 3, 4, interp_off, interp_off, interp_sz, interp_sz, 1);   // PT_INTERP (R)
    elf_phdr(out, 1, 5, 0, 0, rx_filesz, rx_filesz, ELF_PAGE);              // PT_LOAD #1 (R+X)
    elf_phdr(out, 1, 6, rw_off, rw_vaddr, rw_filesz, rw_memsz, ELF_PAGE);   // PT_LOAD #2 (R+W)
    elf_phdr(out, 2, 6, dynamic_off, dynamic_off, dynamic_sz, dynamic_sz, 8); // PT_DYNAMIC (R+W)
    elf_phdr(out, 0x6474E551, 6, 0, 0, 0, 0, 16);                           // PT_GNU_STACK (R+W, NX)

    // ---- 3. .interp ----
    elf_pad_to(out, interp_off as i64);
    out.append(interp_str);
    out.push(0);

    // ---- 4. .hash (SysV hash table: nbucket=1, nchain=n_imports+1, all zeros) ----
    elf_pad_to(out, hash_off as i64);
    elf_u32(out, 1);
    elf_u32(out, (n_imports + 1) as u32);
    elf_u32(out, 0);
    for _ in 0..(n_imports + 1) { elf_u32(out, 0); }

    // ---- 5. .dynsym ----
    elf_pad_to(out, dynsym_off as i64);
    for _ in 0..24 { out.push(0); } // STN_UNDEF
    for i in 0..n_imports {
        elf_u32(out, sym_name_offs[i]);
        out.push(0x12); // STB_GLOBAL (1) << 4 | STT_FUNC (2)
        out.push(0);    // STV_DEFAULT
        elf_u16(out, 0); // SHN_UNDEF
        elf_u64(out, 0); // st_value
        elf_u64(out, 0); // st_size
    }

    // ---- 6. .dynstr ----
    elf_pad_to(out, dynstr_off as i64);
    out.append(dynstr[..]);

    // ---- 7. .rela.dyn (R_X86_64_GLOB_DAT = 6) ----
    elf_pad_to(out, rela_off as i64);
    for i in 0..n_imports {
        elf_u64(out, got_off + ((i as u64) * 8));
        let r_info: u64 = (((i + 1) as u64) << 32) | 6;
        elf_u64(out, r_info);
        elf_u64(out, 0);
    }

    // ---- 8. .text ----
    elf_pad_to(out, text_off as i64);
    out.append(g_x64_code[..]);

    // ---- 9. .plt (6-byte `FF 25 <rip_rel32>` GOT jump stubs) ----
    elf_pad_to(out, plt_off as i64);
    for i in 0..n_imports {
        let stub_next = plt_off + ((i as u64) * 6) + 6;
        let slot_vm = got_off + ((i as u64) * 8);
        let disp = ((slot_vm as i64) - (stub_next as i64)) as i32;
        out.push(0xFF);
        out.push(0x25);
        elf_u32(out, disp as u32);
    }

    // ---- 10. .rodata ----
    elf_pad_to(out, rodata_off as i64);
    out.append(g_mc_rodata[..]);

    // ---- 11. .dynamic (Segment 2 start) ----
    elf_pad_to(out, dynamic_off as i64);
    elf_dyn(out, 1, str_libc);                  // DT_NEEDED libc.so.6
    if need_libm { elf_dyn(out, 1, str_libm); } // DT_NEEDED libm.so.6
    elf_dyn(out, 4, hash_off);                         // DT_HASH
    elf_dyn(out, 5, dynstr_off);                       // DT_STRTAB
    elf_dyn(out, 6, dynsym_off);                       // DT_SYMTAB
    elf_dyn(out, 10, dynstr_sz);                       // DT_STRSZ
    elf_dyn(out, 11, 24);                              // DT_SYMENT
    if n_imports > 0 {
        elf_dyn(out, 7, rela_off);                     // DT_RELA
        elf_dyn(out, 8, rela_sz);                      // DT_RELASZ
        elf_dyn(out, 9, 24);                           // DT_RELAENT
    }
    elf_dyn(out, 30, 8);                               // DT_FLAGS = DF_BIND_NOW
    elf_dyn(out, 0x6FFFFFFB, 0x08000001);              // DT_FLAGS_1 = DF_1_PIE | DF_1_NOW
    elf_dyn(out, 0, 0);                                // DT_NULL

    // ---- 12. .got (zero-initialized; populated by ld-linux via R_X86_64_GLOB_DAT) ----
    elf_pad_to(out, got_off as i64);
    for _ in 0..n_imports { elf_u64(out, 0); }

    // ---- 13. .data ----
    elf_pad_to(out, data_off as i64);
    out.append(g_mc_data[..]);

    // ---- 14. .shstrtab & Section Header Table ----
    elf_pad_to(out, shstr_off as i64);
    out.append(shstr[..]);
    elf_pad_to(out, shoff as i64);

    // 0: SHT_NULL
    elf_shdr(out, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    // 1: .interp
    elf_shdr(out, sh_n_interp, 1, 2, interp_off, interp_off, interp_sz, 0, 0, 1, 0);
    // 2: .hash
    elf_shdr(out, sh_n_hash, 5, 2, hash_off, hash_off, hash_sz, 3, 0, 8, 4);
    // 3: .dynsym
    elf_shdr(out, sh_n_dynsym, 11, 2, dynsym_off, dynsym_off, dynsym_sz, 4, 1, 8, 24);
    // 4: .dynstr
    elf_shdr(out, sh_n_dynstr, 3, 2, dynstr_off, dynstr_off, dynstr_sz, 0, 0, 1, 0);
    // 5: .rela.dyn
    elf_shdr(out, sh_n_rela, 4, 2, rela_off, rela_off, rela_sz, 3, 0, 8, 24);
    // 6: .text
    elf_shdr(out, sh_n_text, 1, 6, text_off, text_off, text_sz, 0, 0, 16, 0);
    // 7: .plt
    elf_shdr(out, sh_n_plt, 1, 6, plt_off, plt_off, plt_sz, 0, 0, 16, 6);
    // 8: .rodata
    elf_shdr(out, sh_n_rodata, 1, 2, rodata_off, rodata_off, rodata_sz, 0, 0, 16, 0);
    // 9: .dynamic
    elf_shdr(out, sh_n_dynamic, 6, 3, dynamic_off, dynamic_off, dynamic_sz, 4, 0, 8, 16);
    // 10: .got
    elf_shdr(out, sh_n_got, 1, 3, got_off, got_off, got_sz, 0, 0, 8, 8);
    // 11: .data
    elf_shdr(out, sh_n_data, 1, 3, data_off, data_off, data_sz, 0, 0, 16, 0);
    // 12: .bss
    elf_shdr(out, sh_n_bss, 8, 3, bss_vaddr, data_off + data_sz, bss_sz, 0, 0, 16, 0);
    // 13: .shstrtab
    elf_shdr(out, sh_n_shstr, 3, 0, 0, shstr_off, shstr_sz, 0, 0, 1, 0);

    true
}

// Assemble final Linux AArch64 (aarch64-unknown-linux-gnu) ELF64 PIE executable
// from g_mc_code / g_mc_rodata / g_mc_data / g_mc_bss_size buffers.
fn mc_emit_elf_arm64(out: u8[>..]&) -> bool {
    out.clear();
    if !mc_resolve_local_fixups() { return false; }

    let n_imports = g_mc_imp_spans.len;
    var need_libm = false;
    var dynstr: u8[>..] = [];
    dynstr.push(0);
    let str_libc = elf_strtab_add(dynstr, "libc.so.6");
    for i in 0..n_imports {
        let sp = g_mc_imp_spans[i];
        let s = g_mc_imp_names[(sp.off as i64)..((sp.off + sp.len) as i64)];
        if elf_is_libm_sym(s) { need_libm = true; }
    }
    let str_libm = if need_libm { elf_strtab_add(dynstr, "libm.so.6") } else { 0 };
    var sym_name_offs: u32[>..] = [];
    for i in 0..n_imports {
        let sp = g_mc_imp_spans[i];
        let s = g_mc_imp_names[(sp.off as i64)..((sp.off + sp.len) as i64)];
        sym_name_offs.push(elf_strtab_add(dynstr, s));
    }

    var shstr: u8[>..] = [];
    shstr.push(0);
    let sh_n_interp = elf_strtab_add(shstr, ".interp");
    let sh_n_hash = elf_strtab_add(shstr, ".hash");
    let sh_n_dynsym = elf_strtab_add(shstr, ".dynsym");
    let sh_n_dynstr = elf_strtab_add(shstr, ".dynstr");
    let sh_n_rela = elf_strtab_add(shstr, ".rela.dyn");
    let sh_n_text = elf_strtab_add(shstr, ".text");
    let sh_n_plt = elf_strtab_add(shstr, ".plt");
    let sh_n_rodata = elf_strtab_add(shstr, ".rodata");
    let sh_n_dynamic = elf_strtab_add(shstr, ".dynamic");
    let sh_n_got = elf_strtab_add(shstr, ".got");
    let sh_n_data = elf_strtab_add(shstr, ".data");
    let sh_n_bss = elf_strtab_add(shstr, ".bss");
    let sh_n_shstr = elf_strtab_add(shstr, ".shstrtab");

    let interp_str: const u8[:] = "/lib/ld-linux-aarch64.so.1";
    let interp_sz = (interp_str.len + 1) as u64; // 27 bytes

    let phnum: u64 = 6;
    let phoff: u64 = 64;
    let phsz:  u64 = phnum * 56;

    let interp_off = phoff + phsz;
    let hash_off = elf_align_u64(interp_off + interp_sz, 8);
    let hash_sz = ((2 + 1 + (n_imports + 1)) * 4) as u64;

    let dynsym_off = elf_align_u64(hash_off + hash_sz, 8);
    let dynsym_sz = ((n_imports + 1) * 24) as u64;

    let dynstr_off = dynsym_off + dynsym_sz;
    let dynstr_sz = dynstr.len as u64;

    let rela_off = elf_align_u64(dynstr_off + dynstr_sz, 8);
    let rela_sz = (n_imports * 24) as u64;

    let text_off = elf_align_u64(rela_off + rela_sz, 16);
    let text_sz = (g_mc_code.len as u64) * 4;

    let plt_off = elf_align_u64(text_off + text_sz, 16);
    let plt_sz = (n_imports as u64) * 12; // 3 ARM64 insns (ADRP + LDR + BR) per import

    let rodata_off = elf_align_u64(plt_off + plt_sz, 16);
    let rodata_sz = g_mc_rodata.len as u64;

    let rx_filesz = rodata_off + rodata_sz;

    // 64KB-aligned R+W segment so the binary runs on 4KB, 16KB, and 64KB Linux ARM64 kernels
    let rw_off = elf_align_u64(rx_filesz, ELF_PAGE_A64);
    let rw_vaddr = rw_off;

    var n_dyn: u64 = 9;
    if need_libm { n_dyn += 1; }
    if n_imports > 0 { n_dyn += 3; }
    let dynamic_off = rw_off;
    let dynamic_sz = n_dyn * 16;

    let got_off = elf_align_u64(dynamic_off + dynamic_sz, 8);
    let got_sz = (n_imports * 8) as u64;

    let data_off = elf_align_u64(got_off + got_sz, 16);
    let data_sz = g_mc_data.len as u64;

    let bss_vaddr = elf_align_u64(data_off + data_sz, 16);
    let bss_sz = g_mc_bss_size as u64;

    let rw_filesz = (data_off + data_sz) - rw_off;
    let rw_memsz = (bss_vaddr + bss_sz) - rw_vaddr;

    let shstr_off = data_off + data_sz;
    let shstr_sz = shstr.len as u64;
    let shoff = elf_align_u64(shstr_off + shstr_sz, 8);
    let shnum:    u16 = 14;
    let shstrndx: u16 = 13;

    // Patch all ARM64 section-level relocations (BL to .plt, ADRP+ADD to rodata/data/bss/text)
    for i in 0..g_mc_relocs.len {
        let r = g_mc_relocs[i];
        let idx = r.insn_idx as i64;
        let pc_vm = text_off + ((r.insn_idx as u64) * 4);
        if r.kind == REL_STUB_BL {
            let tgt_vm = plt_off + ((r.sym_idx as u64) * 12);
            let disp = ((tgt_vm as i64) - (pc_vm as i64)) / 4;
            g_mc_code[idx] = 0x94000000 | ((disp as u32) & 0x03FFFFFF);
        } else {
            var tgt_vm: u64 = rodata_off;
            if r.kind == REL_DATA { tgt_vm = data_off; }
            else if r.kind == REL_BSS { tgt_vm = bss_vaddr; }
            else if r.kind == REL_TEXT_ADDR { tgt_vm = text_off; }
            tgt_vm = ((tgt_vm as i64) + r.addend) as u64;
            let rd = r.rd as u32;
            g_mc_code[idx] = a64_encode_adrp(rd, pc_vm, tgt_vm);
            let pageoff = (tgt_vm & 4095) as u32;
            g_mc_code[idx + 1] = 0x91000000 | (pageoff << 10) | ((rd & 31) << 5) | (rd & 31);
        }
    }

    // ---- 1. ELF64 Header (64 bytes, EM_AARCH64 = 183) ----
    out.push(0x7F); out.push('E'); out.push('L'); out.push('F');
    out.push(2); // ELFCLASS64
    out.push(1); // ELFDATA2LSB
    out.push(1); // EV_CURRENT
    out.push(0); // ELFOSABI_NONE
    for _ in 0..8 { out.push(0); }
    elf_u16(out, 3);   // ET_DYN (PIE executable)
    elf_u16(out, 183); // EM_AARCH64
    elf_u32(out, 1);   // EV_CURRENT
    elf_u64(out, text_off + ((g_mc_entry_insn as u64) * 4)); // e_entry
    elf_u64(out, phoff);
    elf_u64(out, shoff);
    elf_u32(out, 0);
    elf_u16(out, 64);
    elf_u16(out, 56);
    elf_u16(out, phnum as u16);
    elf_u16(out, 64);
    elf_u16(out, shnum);
    elf_u16(out, shstrndx);

    // ---- 2. Program Headers ----
    elf_phdr(out, 6, 4, phoff, phoff, phsz, phsz, 8);
    elf_phdr(out, 3, 4, interp_off, interp_off, interp_sz, interp_sz, 1);
    elf_phdr(out, 1, 5, 0, 0, rx_filesz, rx_filesz, ELF_PAGE_A64);
    elf_phdr(out, 1, 6, rw_off, rw_vaddr, rw_filesz, rw_memsz, ELF_PAGE_A64);
    elf_phdr(out, 2, 6, dynamic_off, dynamic_off, dynamic_sz, dynamic_sz, 8);
    elf_phdr(out, 0x6474E551, 6, 0, 0, 0, 0, 16);

    // ---- 3. .interp ----
    elf_pad_to(out, interp_off as i64);
    out.append(interp_str);
    out.push(0);

    // ---- 4. .hash ----
    elf_pad_to(out, hash_off as i64);
    elf_u32(out, 1);
    elf_u32(out, (n_imports + 1) as u32);
    elf_u32(out, 0);
    for _ in 0..(n_imports + 1) { elf_u32(out, 0); }

    // ---- 5. .dynsym ----
    elf_pad_to(out, dynsym_off as i64);
    for _ in 0..24 { out.push(0); }
    for i in 0..n_imports {
        elf_u32(out, sym_name_offs[i]);
        out.push(0x12); // STB_GLOBAL | STT_FUNC
        out.push(0);
        elf_u16(out, 0);
        elf_u64(out, 0);
        elf_u64(out, 0);
    }

    // ---- 6. .dynstr ----
    elf_pad_to(out, dynstr_off as i64);
    out.append(dynstr[..]);

    // ---- 7. .rela.dyn (R_AARCH64_GLOB_DAT = 1025) ----
    elf_pad_to(out, rela_off as i64);
    for i in 0..n_imports {
        elf_u64(out, got_off + ((i as u64) * 8));
        let r_info: u64 = (((i + 1) as u64) << 32) | 1025;
        elf_u64(out, r_info);
        elf_u64(out, 0);
    }

    // ---- 8. .text ----
    elf_pad_to(out, text_off as i64);
    for i in 0..g_mc_code.len { elf_u32(out, g_mc_code[i]); }

    // ---- 9. .plt (12-byte ARM64 ADRP+LDR+BR GOT stubs) ----
    elf_pad_to(out, plt_off as i64);
    for i in 0..n_imports {
        let stub_pc = plt_off + ((i as u64) * 12);
        let got_vm = got_off + ((i as u64) * 8);
        let adrp_w = a64_encode_adrp(R_X16, stub_pc, got_vm);
        let imm12 = (((got_vm & 4095) / 8) & 0xFFF) as u32;
        let ldr_w: u32 = 0xF9400000 | (imm12 << 10) | (R_X16 << 5) | R_X16;
        let br_w:  u32 = 0xD61F0000 | (R_X16 << 5);
        elf_u32(out, adrp_w);
        elf_u32(out, ldr_w);
        elf_u32(out, br_w);
    }

    // ---- 10. .rodata ----
    elf_pad_to(out, rodata_off as i64);
    out.append(g_mc_rodata[..]);

    // ---- 11. .dynamic ----
    elf_pad_to(out, dynamic_off as i64);
    elf_dyn(out, 1, str_libc);
    if need_libm { elf_dyn(out, 1, str_libm); }
    elf_dyn(out, 4, hash_off);
    elf_dyn(out, 5, dynstr_off);
    elf_dyn(out, 6, dynsym_off);
    elf_dyn(out, 10, dynstr_sz);
    elf_dyn(out, 11, 24);
    if n_imports > 0 {
        elf_dyn(out, 7, rela_off);
        elf_dyn(out, 8, rela_sz);
        elf_dyn(out, 9, 24);
    }
    elf_dyn(out, 30, 8);
    elf_dyn(out, 0x6FFFFFFB, 0x08000001);
    elf_dyn(out, 0, 0);

    // ---- 12. .got ----
    elf_pad_to(out, got_off as i64);
    for _ in 0..n_imports { elf_u64(out, 0); }

    // ---- 13. .data ----
    elf_pad_to(out, data_off as i64);
    out.append(g_mc_data[..]);

    // ---- 14. .shstrtab & Section Header Table ----
    elf_pad_to(out, shstr_off as i64);
    out.append(shstr[..]);
    elf_pad_to(out, shoff as i64);

    elf_shdr(out, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    elf_shdr(out, sh_n_interp, 1, 2, interp_off, interp_off, interp_sz, 0, 0, 1, 0);
    elf_shdr(out, sh_n_hash, 5, 2, hash_off, hash_off, hash_sz, 3, 0, 8, 4);
    elf_shdr(out, sh_n_dynsym, 11, 2, dynsym_off, dynsym_off, dynsym_sz, 4, 1, 8, 24);
    elf_shdr(out, sh_n_dynstr, 3, 2, dynstr_off, dynstr_off, dynstr_sz, 0, 0, 1, 0);
    elf_shdr(out, sh_n_rela, 4, 2, rela_off, rela_off, rela_sz, 3, 0, 8, 24);
    elf_shdr(out, sh_n_text, 1, 6, text_off, text_off, text_sz, 0, 0, 16, 0);
    elf_shdr(out, sh_n_plt, 1, 6, plt_off, plt_off, plt_sz, 0, 0, 16, 12);
    elf_shdr(out, sh_n_rodata, 1, 2, rodata_off, rodata_off, rodata_sz, 0, 0, 16, 0);
    elf_shdr(out, sh_n_dynamic, 6, 3, dynamic_off, dynamic_off, dynamic_sz, 4, 0, 8, 16);
    elf_shdr(out, sh_n_got, 1, 3, got_off, got_off, got_sz, 0, 0, 8, 8);
    elf_shdr(out, sh_n_data, 1, 3, data_off, data_off, data_sz, 0, 0, 16, 0);
    elf_shdr(out, sh_n_bss, 8, 3, bss_vaddr, data_off + data_sz, bss_sz, 0, 0, 16, 0);
    elf_shdr(out, sh_n_shstr, 3, 0, 0, shstr_off, shstr_sz, 0, 0, 1, 0);

    true
}
