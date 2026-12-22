// Pure-K Windows x86_64 (x86_64-pc-windows-msvc) PE32+ executable emitter.
// Produces a directly executable 64-bit Windows console PE (.exe) importing
// kernel32.dll and msvcrt.dll with ZERO external cl/link/Windows SDK calls.

import strutil;
import .mc_arm64;
import .mc_x64;

const PE_SECT_ALIGN: u64 = 4096;        // 0x1000
const PE_FILE_ALIGN: u64 = 512;         // 0x200
const PE_IMAGE_BASE: u64 = 0x140000000; // Standard 64-bit PE image base

fn pe_align_u64(v: u64, al: u64) -> u64 {
    let rem = v % al;
    if rem == 0 { v } else { v + (al - rem) }
}

fn pe_u16(out: u8[>..]&, v: u16) {
    out.push((v & 0xFF) as u8);
    out.push(((v >> 8) & 0xFF) as u8);
}

fn pe_u32(out: u8[>..]&, v: u32) {
    out.push((v & 0xFF) as u8);
    out.push(((v >> 8) & 0xFF) as u8);
    out.push(((v >> 16) & 0xFF) as u8);
    out.push(((v >> 24) & 0xFF) as u8);
}

fn pe_u64(out: u8[>..]&, v: u64) {
    pe_u32(out, (v & 0xFFFFFFFF) as u32);
    pe_u32(out, ((v >> 32) & 0xFFFFFFFF) as u32);
}

fn pe_pad_to(out: u8[>..]&, target_len: i64) {
    while out.len < target_len { out.push(0); }
}

fn pe_write_name8(out: u8[>..]&, name: const u8[:]) {
    var i: i64 = 0;
    while i < 8 {
        out.push(if i < name.len { name[i] } else { 0 });
        i += 1;
    }
}

fn pe_write_sect_hdr(out: u8[>..]&, name: const u8[:], vsize: u32, rva: u32,
                     raw_sz: u32, raw_ptr: u32, chars: u32) {
    pe_write_name8(out, name);
    pe_u32(out, vsize);
    pe_u32(out, rva);
    pe_u32(out, raw_sz);
    pe_u32(out, raw_ptr);
    pe_u32(out, 0); // PointerToRelocations
    pe_u32(out, 0); // PointerToLinenumbers
    pe_u16(out, 0); // NumberOfRelocations
    pe_u16(out, 0); // NumberOfLinenumbers
    pe_u32(out, chars);
}

// Assemble final Windows x86_64 PE32+ console executable from g_x64_* / g_mc_* buffers.
fn mc_emit_pe_x64(out: u8[>..]&) -> bool {
    out.clear();
    if !x64_resolve_local_fixups() { return false; }

    let n_imports = g_mc_imp_spans.len;

    // Group imported symbols by DLL: 0 = kernel32.dll, 1 = msvcrt.dll, 2 = ucrtbase.dll (C99 math)
    var k32_syms:  u32[>..] = [];
    var crt_syms:  u32[>..] = [];
    var ucrt_syms: u32[>..] = [];
    for i in 0..n_imports {
        let dll = if i < g_x64_imp_dll.len { g_x64_imp_dll[i] } else { X64_DLL_LIBC };
        if dll == X64_DLL_KERNEL32 { k32_syms.push(i as u32); }
        else if dll == X64_DLL_LIBM { ucrt_syms.push(i as u32); }
        else { crt_syms.push(i as u32); }
    }

    var n_dlls: i64 = 0;
    if k32_syms.len > 0 { n_dlls += 1; }
    if crt_syms.len > 0 { n_dlls += 1; }
    if ucrt_syms.len > 0 { n_dlls += 1; }

    // Map each global sym_idx -> byte offset of its IAT slot relative to iat_base
    var sym_iat_off: i64[>..] = [];
    for _ in 0..n_imports { sym_iat_off.push(0); }
    var iat_cursor: i64 = 0;
    let k32_iat_off = iat_cursor;
    if k32_syms.len > 0 {
        for i in 0..k32_syms.len {
            sym_iat_off[k32_syms[i] as i64] = iat_cursor;
            iat_cursor += 8;
        }
        iat_cursor += 8; // NULL terminator
    }
    let crt_iat_off = iat_cursor;
    if crt_syms.len > 0 {
        for i in 0..crt_syms.len {
            sym_iat_off[crt_syms[i] as i64] = iat_cursor;
            iat_cursor += 8;
        }
        iat_cursor += 8; // NULL terminator
    }
    let ucrt_iat_off = iat_cursor;
    if ucrt_syms.len > 0 {
        for i in 0..ucrt_syms.len {
            sym_iat_off[ucrt_syms[i] as i64] = iat_cursor;
            iat_cursor += 8;
        }
        iat_cursor += 8; // NULL terminator
    }
    let iat_total_sz = iat_cursor as u64;

    // ---- Section 1: .text (code + 6-byte `FF 25 <rip_rel32>` IAT jump stubs) ----
    let headers_raw_sz: u64 = PE_FILE_ALIGN; // 512 bytes (128 DOS + 24 COFF + 240 Opt + 120 SectHdrs)
    let text_rva: u64       = PE_SECT_ALIGN; // 0x1000
    let text_raw_ptr: u64   = headers_raw_sz;
    let code_sz: u64        = g_x64_code.len as u64;
    let stubs_off_in_text   = pe_align_u64(code_sz, 16);
    let stubs_sz: u64       = (n_imports * 6) as u64;
    let text_vsize: u64     = if stubs_off_in_text + stubs_sz > 0 { stubs_off_in_text + stubs_sz } else { 1 };
    let text_raw_sz: u64    = pe_align_u64(text_vsize, PE_FILE_ALIGN);

    // ---- Section 2: .rdata (rodata + IAT + Import Directory + ILT + DLL names + Hint/Names) ----
    let rdata_rva: u64      = pe_align_u64(text_rva + text_vsize, PE_SECT_ALIGN);
    let rdata_raw_ptr: u64  = text_raw_ptr + text_raw_sz;

    var rdata: u8[>..] = [];
    rdata.append(g_mc_rodata[..]);
    while (rdata.len % 8) != 0 { rdata.push(0); }

    let iat_off_in_rdata = rdata.len as u64;
    let iat_rva          = rdata_rva + iat_off_in_rdata;
    for _ in 0..(iat_total_sz as i64) { rdata.push(0); } // IAT placeholder

    let idata_off_in_rdata = rdata.len as u64;
    let idata_rva          = rdata_rva + idata_off_in_rdata;
    let idata_sz: u64      = if n_dlls > 0 { ((n_dlls + 1) * 20) as u64 } else { 0 };
    for _ in 0..(idata_sz as i64) { rdata.push(0); } // Import descriptors placeholder

    while (rdata.len % 8) != 0 { rdata.push(0); }
    let ilt_off_in_rdata = rdata.len as u64;
    let ilt_rva          = rdata_rva + ilt_off_in_rdata;
    for _ in 0..(iat_total_sz as i64) { rdata.push(0); } // ILT placeholder

    // Emit DLL names
    let k32_name_rva = rdata_rva + (rdata.len as u64);
    if k32_syms.len > 0 { rdata.append("kernel32.dll"); rdata.push(0); }
    let crt_name_rva = rdata_rva + (rdata.len as u64);
    if crt_syms.len > 0 { rdata.append("msvcrt.dll"); rdata.push(0); }
    let ucrt_name_rva = rdata_rva + (rdata.len as u64);
    if ucrt_syms.len > 0 { rdata.append("ucrtbase.dll"); rdata.push(0); }

    // Emit 2-byte-aligned Hint/Name entries and record RVAs per global sym_idx
    var sym_hn_rva: u64[>..] = [];
    for _ in 0..n_imports { sym_hn_rva.push(0); }
    for i in 0..n_imports {
        if (rdata.len % 2) != 0 { rdata.push(0); }
        sym_hn_rva[i] = rdata_rva + (rdata.len as u64);
        rdata.push(0); rdata.push(0); // Hint = 0
        let sp = g_mc_imp_spans[i];
        rdata.append(g_mc_imp_names[(sp.off as i64)..((sp.off + sp.len) as i64)]);
        rdata.push(0);
    }

    // Fill IAT & ILT entries with Hint/Name RVAs
    for i in 0..n_imports {
        let rva = sym_hn_rva[i];
        let o_iat = (iat_off_in_rdata as i64) + sym_iat_off[i];
        let o_ilt = (ilt_off_in_rdata as i64) + sym_iat_off[i];
        for b in 0..8 {
            let bv = ((rva >> ((b * 8) as u64)) & 0xFF) as u8;
            rdata[o_iat + b] = bv;
            rdata[o_ilt + b] = bv;
        }
    }

    // Fill Import Directory Descriptors (20 bytes each)
    var d_off = idata_off_in_rdata as i64;
    if k32_syms.len > 0 {
        let oft = (ilt_rva + (k32_iat_off as u64)) as u32;
        let ft  = (iat_rva + (k32_iat_off as u64)) as u32;
        let nm  = k32_name_rva as u32;
        for b in 0..4 { rdata[d_off + b]      = ((oft >> ((b * 8) as u32)) & 0xFF) as u8; }
        for b in 0..4 { rdata[d_off + 12 + b] = ((nm  >> ((b * 8) as u32)) & 0xFF) as u8; }
        for b in 0..4 { rdata[d_off + 16 + b] = ((ft  >> ((b * 8) as u32)) & 0xFF) as u8; }
        d_off += 20;
    }
    if crt_syms.len > 0 {
        let oft = (ilt_rva + (crt_iat_off as u64)) as u32;
        let ft  = (iat_rva + (crt_iat_off as u64)) as u32;
        let nm  = crt_name_rva as u32;
        for b in 0..4 { rdata[d_off + b]      = ((oft >> ((b * 8) as u32)) & 0xFF) as u8; }
        for b in 0..4 { rdata[d_off + 12 + b] = ((nm  >> ((b * 8) as u32)) & 0xFF) as u8; }
        for b in 0..4 { rdata[d_off + 16 + b] = ((ft  >> ((b * 8) as u32)) & 0xFF) as u8; }
        d_off += 20;
    }
    if ucrt_syms.len > 0 {
        let oft = (ilt_rva + (ucrt_iat_off as u64)) as u32;
        let ft  = (iat_rva + (ucrt_iat_off as u64)) as u32;
        let nm  = ucrt_name_rva as u32;
        for b in 0..4 { rdata[d_off + b]      = ((oft >> ((b * 8) as u32)) & 0xFF) as u8; }
        for b in 0..4 { rdata[d_off + 12 + b] = ((nm  >> ((b * 8) as u32)) & 0xFF) as u8; }
        for b in 0..4 { rdata[d_off + 16 + b] = ((ft  >> ((b * 8) as u32)) & 0xFF) as u8; }
    }

    let rdata_vsize: u64  = if rdata.len > 0 { rdata.len as u64 } else { 1 };
    let rdata_raw_sz: u64 = pe_align_u64(rdata_vsize, PE_FILE_ALIGN);

    // ---- Section 3: .data (.data + zero-filled .bss) ----
    let data_rva: u64     = pe_align_u64(rdata_rva + rdata_vsize, PE_SECT_ALIGN);
    let data_raw_ptr: u64 = rdata_raw_ptr + rdata_raw_sz;
    let data_bytes: u64   = g_mc_data.len as u64;
    let bss_off_in_data   = pe_align_u64(data_bytes, 16);
    let bss_bytes: u64    = g_mc_bss_size as u64;
    let data_vsize: u64   = if bss_off_in_data + bss_bytes > 0 { bss_off_in_data + bss_bytes } else { 16 };
    let data_raw_sz: u64  = pe_align_u64(if data_bytes > 0 { data_bytes } else { 1 }, PE_FILE_ALIGN);

    let size_of_image: u64 = pe_align_u64(data_rva + data_vsize, PE_SECT_ALIGN);

    // ---- Patch all x86_64 RIP-relative relocations ----
    let stubs_rva = text_rva + stubs_off_in_text;
    for i in 0..g_x64_relocs.len {
        let r = g_x64_relocs[i];
        let next_rva = text_rva + r.next_off;
        var tgt_rva: u64 = rdata_rva;
        if r.kind == REL_STUB_BL {
            tgt_rva = stubs_rva + ((r.sym_idx as u64) * 6);
        } else {
            if r.kind == REL_DATA { tgt_rva = data_rva; }
            else if r.kind == REL_BSS { tgt_rva = data_rva + bss_off_in_data; }
            else if r.kind == REL_TEXT_ADDR { tgt_rva = text_rva; }
            tgt_rva = ((tgt_rva as i64) + r.addend) as u64;
        }
        let disp = (tgt_rva as i64) - (next_rva as i64);
        if disp < -2147483648 || disp > 2147483647 { return false; }
        x64_patch_i32(r.disp_off, disp as i32);
    }

    // ---- 1. DOS Header + Stub (128 bytes) ----
    out.push('M'); out.push('Z');
    for _ in 2..60 { out.push(0); }
    pe_u32(out, 0x80); // e_lfanew = 128
    pe_pad_to(out, 128);

    // ---- 2. PE Signature + COFF File Header (24 bytes) ----
    out.push('P'); out.push('E'); out.push(0); out.push(0);
    pe_u16(out, 0x8664); // IMAGE_FILE_MACHINE_AMD64
    pe_u16(out, 3);      // NumberOfSections (.text, .rdata, .data)
    pe_u32(out, 0);      // TimeDateStamp
    pe_u32(out, 0);      // PointerToSymbolTable
    pe_u32(out, 0);      // NumberOfSymbols
    pe_u16(out, 240);    // SizeOfOptionalHeader
    pe_u16(out, 0x0022); // EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE

    // ---- 3. PE32+ Optional Header (240 bytes) ----
    pe_u16(out, 0x020B); // PE32+
    out.push(14); out.push(0); // Linker version
    pe_u32(out, text_raw_sz as u32);
    pe_u32(out, (rdata_raw_sz + data_raw_sz) as u32);
    pe_u32(out, 0);
    pe_u32(out, (text_rva + g_x64_entry_off) as u32); // AddressOfEntryPoint
    pe_u32(out, text_rva as u32);                              // BaseOfCode
    pe_u64(out, PE_IMAGE_BASE);
    pe_u32(out, PE_SECT_ALIGN as u32);
    pe_u32(out, PE_FILE_ALIGN as u32);
    pe_u16(out, 6); pe_u16(out, 0); // OS version 6.0
    pe_u16(out, 0); pe_u16(out, 0); // Image version
    pe_u16(out, 6); pe_u16(out, 0); // Subsystem version 6.0
    pe_u32(out, 0);                 // Win32VersionValue
    pe_u32(out, size_of_image as u32);
    pe_u32(out, headers_raw_sz as u32);
    pe_u32(out, 0);                 // CheckSum
    pe_u16(out, 3);                 // IMAGE_SUBSYSTEM_WINDOWS_CUI (Console)
    pe_u16(out, 0x8160);            // HIGH_ENTROPY_VA | DYNAMIC_BASE | NX_COMPAT | TERMINAL_SERVER_AWARE
    pe_u64(out, 0x4000000);         // SizeOfStackReserve (64 MiB, matches k CMakeLists)
    pe_u64(out, 0x400000);          // SizeOfStackCommit (4 MiB, avoids Windows guard-page fault on large frames)
    pe_u64(out, 0x100000);          // SizeOfHeapReserve (1 MiB)
    pe_u64(out, 0x1000);            // SizeOfHeapCommit (4 KiB)
    pe_u32(out, 0);                 // LoaderFlags
    pe_u32(out, 16);                // NumberOfRvaAndSizes

    // Data Directories (16 * 8 = 128 bytes)
    pe_u32(out, 0); pe_u32(out, 0);                                       // 0: Export
    pe_u32(out, if n_dlls > 0 { idata_rva as u32 } else { 0 });
    pe_u32(out, idata_sz as u32);                                         // 1: Import
    for _ in 2..12 { pe_u32(out, 0); pe_u32(out, 0); }                    // 2..11
    pe_u32(out, if n_imports > 0 { iat_rva as u32 } else { 0 });
    pe_u32(out, iat_total_sz as u32);                                     // 12: IAT
    for _ in 13..16 { pe_u32(out, 0); pe_u32(out, 0); }                   // 13..15

    // ---- 4. Section Headers (3 * 40 = 120 bytes; total headers = 512 bytes) ----
    pe_write_sect_hdr(out, ".text",  text_vsize as u32,  text_rva as u32,  text_raw_sz as u32,  text_raw_ptr as u32,  0x60000020);
    pe_write_sect_hdr(out, ".rdata", rdata_vsize as u32, rdata_rva as u32, rdata_raw_sz as u32, rdata_raw_ptr as u32, 0x40000040);
    pe_write_sect_hdr(out, ".data",  data_vsize as u32,  data_rva as u32,  data_raw_sz as u32,  data_raw_ptr as u32,  0xC0000040);

    // ---- 5. .text Section ----
    pe_pad_to(out, text_raw_ptr as i64);
    out.append(g_x64_code[..]);
    pe_pad_to(out, (text_raw_ptr + stubs_off_in_text) as i64);
    for i in 0..n_imports {
        let stub_next = stubs_rva + ((i as u64) * 6) + 6;
        let slot_rva  = iat_rva + (sym_iat_off[i] as u64);
        let disp      = ((slot_rva as i64) - (stub_next as i64)) as i32;
        out.push(0xFF);
        out.push(0x25);
        pe_u32(out, disp as u32);
    }
    pe_pad_to(out, (text_raw_ptr + text_raw_sz) as i64);

    // ---- 6. .rdata Section ----
    out.append(rdata[..]);
    pe_pad_to(out, (rdata_raw_ptr + rdata_raw_sz) as i64);

    // ---- 7. .data Section ----
    out.append(g_mc_data[..]);
    pe_pad_to(out, (data_raw_ptr + data_raw_sz) as i64);

    true
}
