// Pure-K Apple Silicon (arm64-apple-darwin) Mach-O 64-bit executable emitter.
// Produces a directly executable, dyld-linked (LC_DYLD_CHAINED_FIXUPS), and
// ad-hoc SHA-256 code-signed (LC_CODE_SIGNATURE via pure-K src/k/sha256.k)
// ARM64 Mach-O binary with ZERO external C compiler, linker, or codesign calls.

import strutil;
import sha256;
import .mc_arm64;

const MACHO_PAGE:      u64 = 16384; // 0x4000 (Apple Silicon 16 KB page)
const MACHO_TEXT_BASE: u64 = 0x100000000;

fn macho_align_u64(v: u64, al: u64) -> u64 {
    let rem = v % al;
    if rem == 0 { v } else { v + (al - rem) }
}

fn macho_push_u16_le(out: u8[>..]&, v: u16) {
    out.push((v & 0xFF) as u8);
    out.push(((v >> 8) & 0xFF) as u8);
}

fn macho_push_u32_le(out: u8[>..]&, v: u32) {
    out.push((v & 0xFF) as u8);
    out.push(((v >> 8) & 0xFF) as u8);
    out.push(((v >> 16) & 0xFF) as u8);
    out.push(((v >> 24) & 0xFF) as u8);
}

fn macho_push_u64_le(out: u8[>..]&, v: u64) {
    macho_push_u32_le(out, (v & 0xFFFFFFFF) as u32);
    macho_push_u32_le(out, ((v >> 32) & 0xFFFFFFFF) as u32);
}

fn macho_push_u32_be(out: u8[>..]&, v: u32) {
    out.push(((v >> 24) & 0xFF) as u8);
    out.push(((v >> 16) & 0xFF) as u8);
    out.push(((v >> 8) & 0xFF) as u8);
    out.push((v & 0xFF) as u8);
}

fn macho_push_u64_be(out: u8[>..]&, v: u64) {
    macho_push_u32_be(out, ((v >> 32) & 0xFFFFFFFF) as u32);
    macho_push_u32_be(out, (v & 0xFFFFFFFF) as u32);
}

fn macho_push_fixed16(out: u8[>..]&, s: const u8[:]) {
    var i: i64 = 0;
    while i < 16 {
        out.push(if i < s.len { s[i] } else { 0 });
        i += 1;
    }
}

fn macho_pad_to(out: u8[>..]&, target_len: i64) {
    while out.len < target_len { out.push(0); }
}

fn macho_write_seg_cmd(out: u8[>..]&, name: const u8[:], vmaddr: u64, vmsize: u64,
                       fileoff: u64, filesize: u64, maxprot: u32, initprot: u32,
                       nsects: u32, flags: u32) {
    let cmdsize: u32 = 72 + nsects * 80;
    macho_push_u32_le(out, 0x19); // LC_SEGMENT_64
    macho_push_u32_le(out, cmdsize);
    macho_push_fixed16(out, name);
    macho_push_u64_le(out, vmaddr);
    macho_push_u64_le(out, vmsize);
    macho_push_u64_le(out, fileoff);
    macho_push_u64_le(out, filesize);
    macho_push_u32_le(out, maxprot);
    macho_push_u32_le(out, initprot);
    macho_push_u32_le(out, nsects);
    macho_push_u32_le(out, flags);
}

fn macho_write_sect64(out: u8[>..]&, sectname: const u8[:], segname: const u8[:],
                      addr: u64, size: u64, offset: u32, align_log2: u32,
                      flags: u32, res1: u32, res2: u32) {
    macho_push_fixed16(out, sectname);
    macho_push_fixed16(out, segname);
    macho_push_u64_le(out, addr);
    macho_push_u64_le(out, size);
    macho_push_u32_le(out, offset);
    macho_push_u32_le(out, align_log2);
    macho_push_u32_le(out, 0); // reloff
    macho_push_u32_le(out, 0); // nreloc
    macho_push_u32_le(out, flags);
    macho_push_u32_le(out, res1);
    macho_push_u32_le(out, res2);
    macho_push_u32_le(out, 0); // reserved3
}

fn macho_write_linkedit_cmd(out: u8[>..]&, cmd: u32, dataoff: u32, datasize: u32) {
    macho_push_u32_le(out, cmd);
    macho_push_u32_le(out, 16);
    macho_push_u32_le(out, dataoff);
    macho_push_u32_le(out, datasize);
}

// Build LC_DYLD_CHAINED_FIXUPS payload for N imported symbols in __DATA_CONST,__got (segment index 2).
fn macho_build_chained_fixups(n_imports: i64, data_const_seg_off: u64, out: u8[>..]&) {
    out.clear();
    // Symbol string pool: leading NUL byte + each NUL-terminated import name
    var sym_pool: u8[>..]  = [];
    var sym_offs: u32[>..] = [];
    sym_pool.push(0);
    for i in 0..n_imports {
        let sp = g_mc_imp_spans[i];
        sym_offs.push(sym_pool.len as u32);
        sym_pool.append(g_mc_imp_names[(sp.off as i64)..((sp.off + sp.len) as i64)]);
        sym_pool.push(0);
    }

    let got_bytes = (n_imports * 8) as u64;
    let n_pages = if got_bytes == 0 { 0 } else { ((got_bytes + MACHO_PAGE - 1) / MACHO_PAGE) as i64 };

    // Build dyld_chained_starts_in_image (aligned to 4 bytes)
    var starts: u8[>..] = [];
    macho_push_u32_le(starts, 5); // seg_count: PAGEZERO, TEXT, DATA_CONST, DATA, LINKEDIT
    macho_push_u32_le(starts, 0); // seg 0 (__PAGEZERO)
    macho_push_u32_le(starts, 0); // seg 1 (__TEXT)
    if n_imports > 0 {
        macho_push_u32_le(starts, 24); // seg 2 (__DATA_CONST) starts right after seg_info_offset[5]
    } else {
        macho_push_u32_le(starts, 0);
    }
    macho_push_u32_le(starts, 0); // seg 3 (__DATA)
    macho_push_u32_le(starts, 0); // seg 4 (__LINKEDIT)

    if n_imports > 0 {
        let seg_struct_sz = macho_align_u64((22 + n_pages * 2) as u64, 4) as u32;
        macho_push_u32_le(starts, seg_struct_sz);      // size
        macho_push_u16_le(starts, MACHO_PAGE as u16);  // page_size = 0x4000
        macho_push_u16_le(starts, 6);                  // DYLD_CHAINED_PTR_64_OFFSET
        macho_push_u64_le(starts, data_const_seg_off); // segment_offset from __TEXT
        macho_push_u32_le(starts, 0);                  // max_valid_pointer
        macho_push_u16_le(starts, n_pages as u16);     // page_count
        for _ in 0..n_pages {
            macho_push_u16_le(starts, 0);              // first bind slot is at offset 0 of page
        }
        while (starts.len % 4) != 0 { starts.push(0); }
    }

    let hdr_sz:      u32 = 28; // sizeof(dyld_chained_fixups_header)
    let starts_off:  u32 = macho_align_u64(hdr_sz, 8) as u32; // 32
    let imports_off: u32 = macho_align_u64(starts_off + (starts.len as u64), 4) as u32;
    let symbols_off: u32 = imports_off + ((n_imports * 4) as u32);

    macho_push_u32_le(out, 0);              // fixups_version
    macho_push_u32_le(out, starts_off);
    macho_push_u32_le(out, imports_off);
    macho_push_u32_le(out, symbols_off);
    macho_push_u32_le(out, n_imports as u32);
    macho_push_u32_le(out, 1);              // DYLD_CHAINED_IMPORT
    macho_push_u32_le(out, 0);              // symbols_format = uncompressed
    macho_pad_to(out, starts_off);
    out.append(starts[..]);
    macho_pad_to(out, imports_off);
    for i in 0..n_imports {
        // lib_ordinal = 1 (/usr/lib/libSystem.B.dylib), weak_import = 0, name_offset
        let entry: u32 = 1 | ((sym_offs[i] & 0x7FFFFF) << 9);
        macho_push_u32_le(out, entry);
    }
    out.append(sym_pool[..]);
    while (out.len % 8) != 0 { out.push(0); }
}

// Compute exact byte size of LC_CODE_SIGNATURE ad-hoc SHA-256 SuperBlob for a binary of code_limit bytes.
fn macho_codesig_size(code_limit: u64, ident_len: i64) -> u64 {
    let n_slots = (code_limit + 4095) / 4096;
    let cd_len = (88 + ident_len + 1) as u64 + n_slots * 32;
    macho_align_u64(20 + cd_len, 16)
}

// Emit pure-K ad-hoc SHA-256 LC_CODE_SIGNATURE SuperBlob over bin[0..code_limit].
fn macho_append_codesig(bin: u8[>..]&, code_limit: u64, text_filesize: u64, ident: const u8[:]) {
    let n_slots = ((code_limit + 4095) / 4096) as i64;
    let hash_off = (88 + ident.len + 1) as u32;
    let cd_len = hash_off + ((n_slots * 32) as u32);
    let sb_len: u32 = 20 + cd_len;

    // CS_SuperBlob (all fields big-endian)
    macho_push_u32_be(bin, 0xFADE0CC0); // CSMAGIC_EMBEDDED_SIGNATURE
    macho_push_u32_be(bin, sb_len);
    macho_push_u32_be(bin, 1);          // count = 1
    macho_push_u32_be(bin, 0);          // CSSLOT_CODEDIRECTORY
    macho_push_u32_be(bin, 20);         // offset to CodeDirectory

    // CS_CodeDirectory v0x20400 (88-byte header, big-endian)
    macho_push_u32_be(bin, 0xFADE0C02); // CSMAGIC_CODEDIRECTORY
    macho_push_u32_be(bin, cd_len);
    macho_push_u32_be(bin, 0x00020400); // version 2.4.0 (execSeg)
    macho_push_u32_be(bin, 0x00020002); // CS_ADHOC | CS_LINKER_SIGNED
    macho_push_u32_be(bin, hash_off);
    macho_push_u32_be(bin, 88);         // identOffset
    macho_push_u32_be(bin, 0);          // nSpecialSlots
    macho_push_u32_be(bin, n_slots as u32);
    macho_push_u32_be(bin, code_limit as u32);
    bin.push(32);                       // hashSize = 32 (SHA-256)
    bin.push(2);                        // hashType = 2 (CS_HASHTYPE_SHA256)
    bin.push(0);                        // platform
    bin.push(12);                       // pageSize = log2(4096)
    macho_push_u32_be(bin, 0);          // spare2
    macho_push_u32_be(bin, 0);          // scatterOffset
    macho_push_u32_be(bin, 0);          // teamOffset
    macho_push_u32_be(bin, 0);          // spare3
    macho_push_u64_be(bin, 0);          // codeLimit64
    macho_push_u64_be(bin, 0);          // execSegBase (__TEXT fileoff)
    macho_push_u64_be(bin, text_filesize);
    macho_push_u64_be(bin, 1);          // CS_EXECSEG_MAIN_BINARY

    bin.append(ident);
    bin.push(0);

    var digest: u8[32] = [0; 32];
    for s in 0..n_slots {
        let off = s * 4096;
        var end = off + 4096;
        if end > (code_limit as i64) { end = code_limit as i64; }
        sh_sha256_raw(bin[off..end], digest);
        bin.append(digest[..]);
    }
    while (bin.len % 16) != 0 { bin.push(0); }
}

// Assemble final ARM64 Mach-O executable from g_mc_* buffers.
fn mc_emit_macho_arm64(ident: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if !mc_resolve_local_fixups() { return false; }

    let n_imports = g_mc_imp_spans.len;
    let code_bytes = (g_mc_code.len * 4) as u64;
    let stubs_bytes = (n_imports * 12) as u64; // 3 instructions per GOT stub
    let rodata_bytes = g_mc_rodata.len as u64;

    // Calculate load commands size (15 load commands total):
    //   1. LC_SEGMENT_64 __PAGEZERO     (72)
    //   2. LC_SEGMENT_64 __TEXT         (72 + 3*80 = 312) [__text, __stubs, __const]
    //   3. LC_SEGMENT_64 __DATA_CONST   (72 + 1*80 = 152) [__got]
    //   4. LC_SEGMENT_64 __DATA         (72 + 2*80 = 232) [__data, __bss]
    //   5. LC_SEGMENT_64 __LINKEDIT     (72)
    //   6. LC_DYLD_CHAINED_FIXUPS       (16)
    //   7. LC_DYLD_EXPORTS_TRIE         (16)
    //   8. LC_SYMTAB                    (24)
    //   9. LC_DYSYMTAB                  (80)
    //  10. LC_LOAD_DYLINKER             (32) "/usr/lib/dyld\0" + pad
    //  11. LC_UUID                      (24)
    //  12. LC_BUILD_VERSION             (24)
    //  13. LC_MAIN                      (24)
    //  14. LC_LOAD_DYLIB                (56) "/usr/lib/libSystem.B.dylib\0" + pad
    //  15. LC_CODE_SIGNATURE            (16)
    let ncmds:      u32 = 15;
    let sizeofcmds: u32 = 72 + 312 + 152 + 232 + 72 + 16 + 16 + 24 + 80 + 32 + 24 + 24 + 24 + 56 + 16;
    let header_end: u64 = 32 + sizeofcmds;

    // Layout inside __TEXT (fileoff = 0, vmaddr = 0x100000000)
    let text_sec_off = macho_align_u64(header_end, 16);
    let stubs_sec_off = macho_align_u64(text_sec_off + code_bytes, 4);
    let rodata_sec_off = macho_align_u64(stubs_sec_off + stubs_bytes, 16);
    let text_end = rodata_sec_off + rodata_bytes;
    let text_seg_size = macho_align_u64(if text_end > 0 { text_end } else { MACHO_PAGE }, MACHO_PAGE);

    // Layout __DATA_CONST (always 1 page so segment layout stays uniform)
    let dc_fileoff = text_seg_size;
    let dc_vmaddr = MACHO_TEXT_BASE + dc_fileoff;
    let got_bytes = (n_imports * 8) as u64;
    let dc_seg_size = macho_align_u64(if got_bytes > 0 { got_bytes } else { MACHO_PAGE }, MACHO_PAGE);

    // Layout __DATA (__data + __bss)
    let data_fileoff = dc_fileoff + dc_seg_size;
    let data_vmaddr = MACHO_TEXT_BASE + data_fileoff;
    let data_bytes = g_mc_data.len as u64;
    let bss_off_in_data = macho_align_u64(data_bytes, 16);
    let bss_bytes = g_mc_bss_size as u64;
    let data_filesize = macho_align_u64(if data_bytes > 0 { data_bytes } else { 1 }, MACHO_PAGE);
    let data_vmsize = macho_align_u64(if bss_off_in_data + bss_bytes > 0 { bss_off_in_data + bss_bytes } else { MACHO_PAGE }, MACHO_PAGE);

    // Build chained fixups payload & minimal exports trie
    var fixups: u8[>..] = [];
    macho_build_chained_fixups(n_imports, dc_vmaddr - MACHO_TEXT_BASE, fixups);

    let le_fileoff = data_fileoff + data_filesize;
    let le_vmaddr = data_vmaddr + data_vmsize;
    let fixups_off = le_fileoff;
    let fixups_sz = fixups.len as u64;
    let exports_off = macho_align_u64(fixups_off + fixups_sz, 8);
    let exports_sz: u64 = 8; // minimal empty trie (padded to 8)
    let symtab_off = exports_off + exports_sz;
    let strtab_off = symtab_off;
    let strtab_sz: u64 = 8;  // leading NUL padded to 8
    let cs_off = macho_align_u64(strtab_off + strtab_sz, 16);
    let cs_sz = macho_codesig_size(cs_off, ident.len);
    let le_filesize = (cs_off + cs_sz) - le_fileoff;
    let le_vmsize = macho_align_u64(le_filesize, MACHO_PAGE);

    // Patch section-level relocations in g_mc_code now that all VM addresses are final!
    let text_vmaddr = MACHO_TEXT_BASE + text_sec_off;
    let stubs_vmaddr = MACHO_TEXT_BASE + stubs_sec_off;
    let rodata_vmaddr = MACHO_TEXT_BASE + rodata_sec_off;
    for i in 0..g_mc_relocs.len {
        let r = g_mc_relocs[i];
        let idx = r.insn_idx as i64;
        let pc_vm = text_vmaddr + ((r.insn_idx as u64) * 4);
        if r.kind == REL_STUB_BL {
            let tgt_vm = stubs_vmaddr + ((r.sym_idx as u64) * 12);
            let disp = ((tgt_vm as i64) - (pc_vm as i64)) / 4;
            g_mc_code[idx] = 0x94000000 | ((disp as u32) & 0x03FFFFFF);
        } else {
            var tgt_vm: u64 = rodata_vmaddr;
            if r.kind == REL_DATA { tgt_vm = data_vmaddr; }
            else if r.kind == REL_BSS { tgt_vm = data_vmaddr + bss_off_in_data; }
            else if r.kind == REL_TEXT_ADDR { tgt_vm = text_vmaddr; }
            tgt_vm = ((tgt_vm as i64) + r.addend) as u64;
            let rd = r.rd as u32;
            g_mc_code[idx] = a64_encode_adrp(rd, pc_vm, tgt_vm);
            let pageoff = (tgt_vm & 4095) as u32;
            g_mc_code[idx + 1] = 0x91000000 | (pageoff << 10) | ((rd & 31) << 5) | (rd & 31);
        }
    }

    // Build deterministic UUID from code+rodata hash
    var uuid_bytes: u8[32] = [0; 32];
    sh_sha256_raw(g_mc_rodata[..], uuid_bytes);
    uuid_bytes[6] = (uuid_bytes[6] & 0x0F) | 0x40;
    uuid_bytes[8] = (uuid_bytes[8] & 0x3F) | 0x80;

    // ---- 1. Mach-O 64-bit Header (32 bytes) ----
    macho_push_u32_le(out, 0xFEEDFACF); // MH_MAGIC_64
    macho_push_u32_le(out, 0x0100000C); // CPU_TYPE_ARM64
    macho_push_u32_le(out, 0);          // CPU_SUBTYPE_ARM64_ALL
    macho_push_u32_le(out, 2);          // MH_EXECUTE
    macho_push_u32_le(out, ncmds);
    macho_push_u32_le(out, sizeofcmds);
    macho_push_u32_le(out, 0x00200085); // MH_NOUNDEFS | MH_DYLDLINK | MH_TWOLEVEL | MH_PIE
    macho_push_u32_le(out, 0);          // reserved

    // ---- 2. Load Commands ----
    // 1. __PAGEZERO
    macho_write_seg_cmd(out, "__PAGEZERO", 0, MACHO_TEXT_BASE, 0, 0, 0, 0, 0, 0);

    // 2. __TEXT (__text, __stubs, __const)
    macho_write_seg_cmd(out, "__TEXT", MACHO_TEXT_BASE, text_seg_size, 0, text_seg_size, 5, 5, 3, 0);
    macho_write_sect64(out, "__text", "__TEXT", text_vmaddr, code_bytes, text_sec_off as u32,
                       2, 0x80000400, 0, 0); // S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
    macho_write_sect64(out, "__stubs", "__TEXT", stubs_vmaddr, stubs_bytes, stubs_sec_off as u32,
                       2, 0x80000408, 0, 12); // S_SYMBOL_STUBS | pure+some instructions, stub size 12
    macho_write_sect64(out, "__const", "__TEXT", rodata_vmaddr, rodata_bytes, rodata_sec_off as u32,
                       4, 0, 0, 0);

    // 3. __DATA_CONST (__got)
    macho_write_seg_cmd(out, "__DATA_CONST", dc_vmaddr, dc_seg_size, dc_fileoff, dc_seg_size, 3, 3, 1, 0x10); // SG_READ_ONLY
    macho_write_sect64(out, "__got", "__DATA_CONST", dc_vmaddr, got_bytes, dc_fileoff as u32,
                       3, 0x6, 0, 0); // S_NON_LAZY_SYMBOL_POINTERS

    // 4. __DATA (__data, __bss)
    macho_write_seg_cmd(out, "__DATA", data_vmaddr, data_vmsize, data_fileoff, data_filesize, 3, 3, 2, 0);
    macho_write_sect64(out, "__data", "__DATA", data_vmaddr, data_bytes, data_fileoff as u32, 4, 0, 0, 0);
    macho_write_sect64(out, "__bss", "__DATA", data_vmaddr + bss_off_in_data, bss_bytes, 0, 4, 0x1, 0, 0); // S_ZEROFILL

    // 5. __LINKEDIT
    macho_write_seg_cmd(out, "__LINKEDIT", le_vmaddr, le_vmsize, le_fileoff, le_filesize, 1, 1, 0, 0);

    // 6. LC_DYLD_CHAINED_FIXUPS
    macho_write_linkedit_cmd(out, 0x80000034, fixups_off as u32, fixups_sz as u32);
    // 7. LC_DYLD_EXPORTS_TRIE
    macho_write_linkedit_cmd(out, 0x80000033, exports_off as u32, exports_sz as u32);

    // 8. LC_SYMTAB (24 bytes)
    macho_push_u32_le(out, 0x02);
    macho_push_u32_le(out, 24);
    macho_push_u32_le(out, symtab_off as u32);
    macho_push_u32_le(out, 0);
    macho_push_u32_le(out, strtab_off as u32);
    macho_push_u32_le(out, strtab_sz as u32);

    // 9. LC_DYSYMTAB (80 bytes)
    macho_push_u32_le(out, 0x0B);
    macho_push_u32_le(out, 80);
    for _ in 0..18 { macho_push_u32_le(out, 0); }

    // 10. LC_LOAD_DYLINKER (32 bytes): "/usr/lib/dyld"
    macho_push_u32_le(out, 0x0E);
    macho_push_u32_le(out, 32);
    macho_push_u32_le(out, 12); // name offset
    out.append("/usr/lib/dyld");
    for _ in 0..7 { out.push(0); } // 12 + 13 + 7 = 32

    // 11. LC_UUID (24 bytes)
    macho_push_u32_le(out, 0x1B);
    macho_push_u32_le(out, 24);
    for i in 0..16 { out.push(uuid_bytes[i]); }

    // 12. LC_BUILD_VERSION (24 bytes): PLATFORM_MACOS, minos 14.0.0, sdk 14.0.0
    macho_push_u32_le(out, 0x32);
    macho_push_u32_le(out, 24);
    macho_push_u32_le(out, 1);          // PLATFORM_MACOS
    macho_push_u32_le(out, 0x000E0000); // 14.0.0
    macho_push_u32_le(out, 0x000E0000); // 14.0.0
    macho_push_u32_le(out, 0);          // ntools = 0

    // 13. LC_MAIN (24 bytes)
    let entry_off = text_sec_off + ((g_mc_entry_insn as u64) * 4);
    macho_push_u32_le(out, 0x80000028);
    macho_push_u32_le(out, 24);
    macho_push_u64_le(out, entry_off);
    macho_push_u64_le(out, 0); // default stack size

    // 14. LC_LOAD_DYLIB (56 bytes): "/usr/lib/libSystem.B.dylib"
    macho_push_u32_le(out, 0x0C);
    macho_push_u32_le(out, 56);
    macho_push_u32_le(out, 24);         // name offset
    macho_push_u32_le(out, 2);          // timestamp
    macho_push_u32_le(out, 0x05280000); // current_version (1320.0.0)
    macho_push_u32_le(out, 0x00010000); // compatibility_version (1.0.0)
    out.append("/usr/lib/libSystem.B.dylib");
    for _ in 0..6 { out.push(0); }      // 24 + 26 + 6 = 56

    // 15. LC_CODE_SIGNATURE (16 bytes)
    macho_write_linkedit_cmd(out, 0x1D, cs_off as u32, cs_sz as u32);

    // ---- 3. __TEXT Sections ----
    macho_pad_to(out, text_sec_off as i64);
    for i in 0..g_mc_code.len { macho_push_u32_le(out, g_mc_code[i]); }

    // __stubs: 3 instructions per imported symbol (ADRP x16, got@PAGE; LDR x16, [x16, got@PAGEOFF]; BR x16)
    macho_pad_to(out, stubs_sec_off as i64);
    for i in 0..n_imports {
        let stub_pc = stubs_vmaddr + ((i as u64) * 12);
        let got_vm = dc_vmaddr + ((i as u64) * 8);
        let adrp_w = a64_encode_adrp(R_X16, stub_pc, got_vm);
        let imm12 = (((got_vm & 4095) / 8) & 0xFFF) as u32;
        let ldr_w: u32 = 0xF9400000 | (imm12 << 10) | (R_X16 << 5) | R_X16;
        let br_w:  u32 = 0xD61F0000 | (R_X16 << 5);
        macho_push_u32_le(out, adrp_w);
        macho_push_u32_le(out, ldr_w);
        macho_push_u32_le(out, br_w);
    }

    macho_pad_to(out, rodata_sec_off as i64);
    out.append(g_mc_rodata[..]);

    // ---- 4. __DATA_CONST (__got with dyld_chained_ptr_64_bind slots) ----
    macho_pad_to(out, dc_fileoff as i64);
    let slots_per_page = (MACHO_PAGE / 8) as i64;
    for i in 0..n_imports {
        let is_last_on_page = ((i + 1) % slots_per_page) == 0 || (i + 1) == n_imports;
        let next_stride: u64 = if is_last_on_page { 0 } else { 2 }; // 2 * 4B = 8B to next GOT entry
        let bind_word:   u64 = ((1 as u64) << 63) | (next_stride << 51) | ((i as u64) & 0xFFFFFF);
        macho_push_u64_le(out, bind_word);
    }

    // ---- 5. __DATA (__data) ----
    macho_pad_to(out, data_fileoff as i64);
    out.append(g_mc_data[..]);

    // ---- 6. __LINKEDIT (fixups, exports, strtab, ad-hoc SHA-256 code signature) ----
    macho_pad_to(out, fixups_off as i64);
    out.append(fixups[..]);
    macho_pad_to(out, exports_off as i64);
    for _ in 0..8 { out.push(0); }
    macho_pad_to(out, strtab_off as i64);
    for _ in 0..8 { out.push(0); }
    macho_pad_to(out, cs_off as i64);
    macho_append_codesig(out, cs_off, text_seg_size, ident);
    true
}
