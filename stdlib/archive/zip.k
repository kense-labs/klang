// The K standard library: `archive.zip`: PKZIP Store (method 0) archive writer
// and CRC-32-verified reader with anti-Zip-Slip path traversal protection.

namespace zip;

import std;
import hash;

const SIG_LOCAL: u32 = 0x04034b50;
const SIG_CD:    u32 = 0x02014b50;
const SIG_EOCD:  u32 = 0x06054b50;

struct WriterEntry {
    name_off:  i64 = 0,
    name_len:  i64 = 0,
    local_off: i64 = 0,
    crc:       u32 = 0,
    size:      u32 = 0,
}

root struct Writer {
    buf:     u8[>..]          = [],
    entries: WriterEntry[>..] = [],
    names:   u8[>..]          = [],
}

struct Entry {
    name_off: i64 = 0,
    name_len: i64 = 0,
    data_off: i64 = 0,
    size:     i64 = 0,
    crc:      u32 = 0,
}

root struct Archive {
    entries: Entry[>..] = [],
    names:   u8[>..]    = [],
}

fn put_u16_le(out: u8[>..]&, v: u16) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
}

fn put_u32_le(out: u8[>..]&, v: u32) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 24) & 0xff) as! u8);
}

fn read_u16_le(s: const u8[:], off: i64) -> u16 {
    let b0: u16 = s[off];
    let b1: u16 = s[off + 1];
    return b0 | (b1 << 8);
}

fn read_u32_le(s: const u8[:], off: i64) -> u32 {
    let b0: u32 = s[off];
    let b1: u32 = s[off + 1];
    let b2: u32 = s[off + 2];
    let b3: u32 = s[off + 3];
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

// Reject empty names, absolute paths, Windows drive letters, backslashes, NUL, and `..` segments.
fn is_safe_path(name: const u8[:]) -> bool {
    if name.len == 0 || name.len > 65535 { return false; }
    if name[0] == '/' || name[0] == '\\' { return false; }
    var seg_start: i64 = 0;
    for i in name.len {
        let c = name[i];
        if c == 0 || c == '\\' || c == ':' { return false; }
        if c == '/' {
            let slen = i - seg_start;
            if slen == 2 && name[seg_start] == '.' && name[seg_start + 1] == '.' { return false; }
            seg_start = i + 1;
        }
    }
    let tail_len = name.len - seg_start;
    if tail_len == 2 && name[seg_start] == '.' && name[seg_start + 1] == '.' { return false; }
    return true;
}

// Append a stored (uncompressed, method 0) entry to `w`.
fn writer_add_stored(w: Writer&, name: const u8[:], data: const u8[:]) -> bool {
    if !is_safe_path(name) { return false; }
    let local_off = w.buf.len;
    let crc = hash::crc32(data);
    let sz = data.len as! u32;
    let nlen = name.len as! u16;

    // 30-byte Local File Header.
    put_u32_le(w.buf, SIG_LOCAL);
    put_u16_le(w.buf, 20);      // version needed
    put_u16_le(w.buf, 0x0800);  // UTF-8 filename flag
    put_u16_le(w.buf, 0);       // compression method: stored
    put_u16_le(w.buf, 0);       // mod time
    put_u16_le(w.buf, 0);       // mod date
    put_u32_le(w.buf, crc);
    put_u32_le(w.buf, sz);
    put_u32_le(w.buf, sz);
    put_u16_le(w.buf, nlen);
    put_u16_le(w.buf, 0);       // extra len
    w.buf.append(name);
    if data.len > 0 { w.buf.append(data); }

    let noff = w.names.len;
    w.names.append(name);
    w.entries.push(WriterEntry {
        name_off:  noff,
        name_len:  name.len,
        local_off: local_off,
        crc:       crc,
        size:      sz,
    });
    return true;
}

// Finalize the ZIP archive by appending local data, Central Directory, and EOCD to `out`.
fn writer_finish(w: const Writer&, out: u8[>..]&) {
    let base = out.len;
    if w.buf.len > 0 { out.append(w.buf[..]); }
    let cd_start = out.len - base;

    for i in w.entries.len {
        let e = w.entries[i];
        put_u32_le(out, SIG_CD);
        put_u16_le(out, 20);      // version made by
        put_u16_le(out, 20);      // version needed
        put_u16_le(out, 0x0800);  // UTF-8 flag
        put_u16_le(out, 0);       // method: stored
        put_u16_le(out, 0);       // mod time
        put_u16_le(out, 0);       // mod date
        put_u32_le(out, e.crc);
        put_u32_le(out, e.size);
        put_u32_le(out, e.size);
        put_u16_le(out, e.name_len as! u16);
        put_u16_le(out, 0);       // extra len
        put_u16_le(out, 0);       // comment len
        put_u16_le(out, 0);       // disk start
        put_u16_le(out, 0);       // internal attrs
        put_u32_le(out, 0);       // external attrs
        put_u32_le(out, e.local_off as! u32);
        out.append(w.names[e.name_off..e.name_off + e.name_len]);
    }

    let cd_size = (out.len - base) - cd_start;
    let count = w.entries.len as! u16;
    put_u32_le(out, SIG_EOCD);
    put_u16_le(out, 0);
    put_u16_le(out, 0);
    put_u16_le(out, count);
    put_u16_le(out, count);
    put_u32_le(out, cd_size as! u32);
    put_u32_le(out, cd_start as! u32);
    put_u16_le(out, 0);
}

// Parse a stored PKZIP archive from `raw`, validating structure, path safety, and CRC-32.
fn parse(raw: const u8[:], arch: Archive&) -> bool {
    arch.entries.resize(0);
    arch.names.resize(0);
    if raw.len < 22 { return false; }

    // Locate EOCD record within the trailing 65557 bytes.
    let min_pos: i64 = if raw.len > 65557 { raw.len - 65557 } else { 0 };
    var eocd_pos: i64 = -1;
    var p = raw.len - 22;
    while p >= min_pos {
        if read_u32_le(raw, p) == SIG_EOCD {
            let clen: i64 = read_u16_le(raw, p + 20);
            if p + 22 + clen == raw.len {
                eocd_pos = p;
                break;
            }
        }
        p -= 1;
    }
    if eocd_pos < 0 { return false; }

    let total_entries: i64 = read_u16_le(raw, eocd_pos + 10);
    let cd_size:       i64 = read_u32_le(raw, eocd_pos + 12);
    let cd_off:        i64 = read_u32_le(raw, eocd_pos + 16);
    if cd_off + cd_size > eocd_pos { return false; }

    var cur = cd_off;
    for i in total_entries {
        if cur + 46 > cd_off + cd_size { return false; }
        if read_u32_le(raw, cur) != SIG_CD { return false; }
        let method = read_u16_le(raw, cur + 10);
        if method != 0 { return false; }
        let crc = read_u32_le(raw, cur + 16);
        let comp_sz:   i64 = read_u32_le(raw, cur + 20);
        let uncomp_sz: i64 = read_u32_le(raw, cur + 24);
        if comp_sz != uncomp_sz { return false; }
        let nlen:      i64 = read_u16_le(raw, cur + 28);
        let elen:      i64 = read_u16_le(raw, cur + 30);
        let clen:      i64 = read_u16_le(raw, cur + 32);
        let local_off: i64 = read_u32_le(raw, cur + 42);
        if cur + 46 + nlen + elen + clen > cd_off + cd_size { return false; }

        let name = raw[cur + 46..cur + 46 + nlen];
        if !is_safe_path(name) { return false; }

        // Verify matching Local File Header and payload CRC-32.
        if local_off + 30 > cd_off { return false; }
        if read_u32_le(raw, local_off) != SIG_LOCAL { return false; }
        let l_nlen: i64 = read_u16_le(raw, local_off + 26);
        let l_elen: i64 = read_u16_le(raw, local_off + 28);
        let data_off = local_off + 30 + l_nlen + l_elen;
        if data_off + uncomp_sz > cd_off { return false; }
        if hash::crc32(raw[data_off..data_off + uncomp_sz]) != crc { return false; }

        let noff = arch.names.len;
        arch.names.append(name);
        arch.entries.push(Entry {
            name_off: noff,
            name_len: nlen,
            data_off: data_off,
            size:     uncomp_sz,
            crc:      crc,
        });
        cur += 46 + nlen + elen + clen;
    }
    return true;
}

fn entry_count(arch: const Archive&) -> i64 { return arch.entries.len; }

fn entry_name(arch: const Archive&, idx: i64) -> const u8[:] {
    let e = arch.entries[idx];
    return arch.names[e.name_off..e.name_off + e.name_len];
}

fn entry_data(raw: const u8[:], arch: const Archive&, idx: i64) -> const u8[:] {
    let e = arch.entries[idx];
    return raw[e.data_off..e.data_off + e.size];
}
