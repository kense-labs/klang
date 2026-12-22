// The K standard library: `archive.tar`: POSIX USTAR tar reader and writer.
// Pairs directly with `compress.gzip` for zero-dependency `.tar.gz` archives.
// Enforces header checksum validation and bounds checks on every entry.

namespace tar;

import std;

const TYPE_FILE: u8 = '0';
const TYPE_DIR:  u8 = '5';

struct Entry {
    name_start: i64 = 0,
    name_len:   i64 = 0,
    data_off:   i64 = 0,
    size:       i64 = 0,
    mode:       i32 = 0,
    mtime:      i64 = 0,
    typeflag:   u8  = TYPE_FILE,
}

root struct Archive {
    entries:  Entry[>..] = [],
    name_buf: u8[>..]    = [],
}

// Formally verified POSIX USTAR 512-byte block alignment helper.
fn tar_padded_size(size: i64) -> i64
    requires 0 <= size && size <= 1073741824
    ensures aligned: result >= size && result < size + 512 && result % 512 == 0
{
    let rem = size % 512;
    return if rem == 0 { size } else { size + (512 - rem) };
}

fn write_octal(dst: u8[:], val: i64, digits: i64) {
    var v: u64 = if val > 0 { val as! u64 } else { 0 };
    var i = digits - 1;
    while i >= 0 {
        dst[i] = ('0' + ((v & 7) as! u8));
        v >>= 3;
        i -= 1;
    }
    if digits < dst.len { dst[digits] = 0; }
}

fn parse_octal(s: const u8[:]) -> i64, bool {
    var i: i64 = 0;
    while i < s.len && (s[i] == ' ' || s[i] == 0) { i += 1; }
    var v: i64 = 0;
    var any = false;
    while i < s.len && s[i] != 0 && s[i] != ' ' {
        if s[i] < '0' || s[i] > '7' { return 0, false; }
        v = (v << 3) | (s[i] - '0');
        any = true;
        i += 1;
    }
    return v, any;
}

fn write_header(out: u8[>..]&, name: const u8[:], size: i64, mode: i32, mtime: i64, typeflag: u8) -> bool {
    if name.len == 0 || size < 0 { return false; }
    var hdr: u8[512] = [0; 512];
    if name.len <= 100 {
        for i in name.len { hdr[i] = name[i]; }
    } else {
        // Split into USTAR prefix (<=155) + '/' + name (<=100)
        var split_at: i64 = -1;
        for i in name.len {
            if name[i] == '/' && i <= 155 && (name.len - i - 1) <= 100 && (name.len - i - 1) > 0 {
                split_at = i;
            }
        }
        if split_at <= 0 { return false; }
        let nlen = name.len - split_at - 1;
        for i in nlen { hdr[i] = name[split_at + 1 + i]; }
        for i in split_at { hdr[345 + i] = name[i]; }
    }
    write_octal(hdr[100..108], mode, 7);
    write_octal(hdr[108..116], 0, 7);
    write_octal(hdr[116..124], 0, 7);
    write_octal(hdr[124..136], size, 11);
    write_octal(hdr[136..148], mtime, 11);
    for i in 8 { hdr[148 + i] = ' '; }
    hdr[156] = typeflag;
    let magic = "ustar\000";
    for i in 6 { hdr[257 + i] = magic[i]; }
    hdr[263] = '0';
    hdr[264] = '0';

    var csum: i64 = 0;
    for i in 512 { csum += hdr[i]; }
    write_octal(hdr[148..155], csum, 6);
    hdr[155] = ' ';
    out.append(hdr[..]);
    return true;
}

// Append a regular file entry to a tar archive buffer `out`.
fn add_file(out: u8[>..]&, name: const u8[:], data: const u8[:], mode: i32 = 0644, mtime: i64 = 0) -> bool {
    if !write_header(out, name, data.len, mode, mtime, TYPE_FILE) { return false; }
    out.append(data);
    let rem = data.len & 511;
    if rem > 0 {
        let pad_n = 512 - rem;
        for i in pad_n { out.push(0); }
    }
    return true;
}

// Append a directory entry to a tar archive buffer `out`.
fn add_dir(out: u8[>..]&, name: const u8[:], mode: i32 = 0755, mtime: i64 = 0) -> bool {
    return write_header(out, name, 0, mode, mtime, TYPE_DIR);
}

// Terminate a tar archive with the standard two 512-byte zero blocks.
fn finish(out: u8[>..]&) {
    let start = out.len;
    out.resize(start + 1024, 0);
}

fn is_zero_block(blk: const u8[:]) -> bool {
    for i in 512 { if blk[i] != 0 { return false; } }
    return true;
}

fn cstr_len(s: const u8[:]) -> i64 {
    for i in s.len { if s[i] == 0 { return i; } }
    return s.len;
}

// Parse a POSIX/USTAR tar archive into `arch` (validates every header checksum & bounds).
fn parse(raw: const u8[:], arch: Archive&) -> bool {
    arch.entries.clear();
    arch.name_buf.clear();
    if raw.len < 512 || (raw.len & 511) != 0 { return false; }
    var off: i64 = 0;
    while off + 512 <= raw.len {
        let hdr = raw[off..off + 512];
        if is_zero_block(hdr) { return true; }

        let stored_csum, ok_cs = parse_octal(hdr[148..156]);
        if !ok_cs { return false; }
        var calc: i64 = 0;
        for i in 512 {
            calc += if i >= 148 && i < 156 { ' ' } else { hdr[i] };
        }
        if calc != stored_csum { return false; }

        let sz, ok_sz = parse_octal(hdr[124..136]);
        if !ok_sz || sz < 0 { return false; }
        let mode, _ = parse_octal(hdr[100..108]);
        let mtime, _ = parse_octal(hdr[136..148]);
        let tf = if hdr[156] == 0 { TYPE_FILE } else { hdr[156] };

        let data_off = off + 512;
        let blocks = (sz + 511) / 512;
        let next_off = data_off + blocks * 512;
        if next_off > raw.len || next_off < data_off { return false; }

        let n_start = arch.name_buf.len;
        let plen = cstr_len(hdr[345..500]);
        let nlen = cstr_len(hdr[0..100]);
        if plen > 0 {
            arch.name_buf.append(hdr[345..345 + plen]);
            arch.name_buf.push('/');
        }
        arch.name_buf.append(hdr[0..nlen]);
        let total_nlen = arch.name_buf.len - n_start;

        arch.entries.push(Entry {
            name_start: n_start,
            name_len:   total_nlen,
            data_off:   data_off,
            size:       sz,
            mode:       mode as! i32,
            mtime:      mtime,
            typeflag:   tf,
        });
        off = next_off;
    }
    return true;
}

fn entry_count(arch: Archive&) -> i64 { return arch.entries.len; }

fn entry_name(arch: Archive&, idx: i64) -> const u8[:] {
    let e = arch.entries[idx];
    return arch.name_buf[e.name_start..e.name_start + e.name_len];
}

fn entry_data(raw: const u8[:], arch: Archive&, idx: i64) -> const u8[:] {
    let e = arch.entries[idx];
    return raw[e.data_off..e.data_off + e.size];
}
