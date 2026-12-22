// The K standard library: `compress.lz4`: LZ4 block format compressor and
// zip-bomb-safe decompressor (standard LZ4 block specification).

namespace lz4;

import std;

const HASH_BITS: i64 = 12;
const HASH_SIZE: i64 = 4096;
const MIN_MATCH: i64 = 4;
const MAX_DIST:  i64 = 65535;
const MFLIMIT:   i64 = 12;
const LAST_LITS: i64 = 5;

fn lz4_nibble(n: i64) -> u8
    requires 0 <= n && n <= 100000000
    ensures bounded: result <= 15 && ((n >= 15 && result == 15) || (n < 15 && result == n))
{
    return if n >= 15 { 15 } else { n as! u8 };
}

fn lz4_valid_offset(off: i64, produced: i64) -> bool
    requires 0 <= produced && produced <= 100000000
    ensures valid: result == (1 <= off && off <= produced)
{
    return 1 <= off && off <= produced;
}

proof fn lz4_min_match_ge4(m_extra: nat)
    ensures ge4: m_extra + 4 >= 4
{}

fn read_u32_le(s: const u8[:], pos: i64) -> u32 {
    let b0: u32 = s[pos];
    let b1: u32 = s[pos + 1];
    let b2: u32 = s[pos + 2];
    let b3: u32 = s[pos + 3];
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn hash4(v: u32) -> i64 {
    return ((v * 2654435761) >> (32 - HASH_BITS)) as! i64;
}

fn append_ext_len(n: i64, out: u8[>..]&) {
    var rem = n;
    while rem >= 255 {
        out.push(255);
        rem -= 255;
    }
    out.push(rem as! u8);
}

fn emit_literals(src: const u8[:], start: i64, count: i64, out: u8[>..]&) {
    let tok: u8 = if count >= 15 { 0xf0 } else { (count << 4) as! u8 };
    out.push(tok);
    if count >= 15 { append_ext_len(count - 15, out); }
    if count > 0 { out.append(src[start..start + count]); }
}

// Compress `src` into an LZ4 raw block appended to `out`.
fn compress_block(src: const u8[:], out: u8[>..]&) {
    if src.len == 0 { return; }
    if src.len < MFLIMIT {
        emit_literals(src, 0, src.len, out);
        return;
    }

    var table: i32[4096] = [-1; 4096];
    let mf_limit = src.len - MFLIMIT;
    let match_limit = src.len - LAST_LITS;
    var anchor: i64 = 0;
    var ip:     i64 = 0;

    while ip <= mf_limit {
        let seq = read_u32_le(src, ip);
        let h = hash4(seq);
        let ref_pos: i64 = table[h];
        table[h] = ip as! i32;

        if ref_pos >= 0 && (ip - ref_pos) <= MAX_DIST && read_u32_le(src, ref_pos) == seq {
            let offset = ip - ref_pos;
            var mlen: i64 = MIN_MATCH;
            while ip + mlen < match_limit && src[ref_pos + mlen] == src[ip + mlen] {
                mlen += 1;
            }
            let lit_len = ip - anchor;
            let lit_nib: u8 = lz4_nibble(lit_len);
            let m_extra = mlen - MIN_MATCH;
            let m_nib: u8 = lz4_nibble(m_extra);
            out.push((lit_nib << 4) | m_nib);
            if lit_len >= 15 { append_ext_len(lit_len - 15, out); }
            if lit_len > 0 { out.append(src[anchor..ip]); }
            out.push((offset & 0xff) as! u8);
            out.push(((offset >> 8) & 0xff) as! u8);
            if m_extra >= 15 { append_ext_len(m_extra - 15, out); }

            ip += mlen;
            anchor = ip;
            if ip <= mf_limit {
                table[hash4(read_u32_le(src, ip - 2))] = (ip - 2) as! i32;
            }
        } else {
            ip += 1;
        }
    }

    emit_literals(src, anchor, src.len - anchor, out);
}

// Decompress an LZ4 raw block from `src` into `out`, enforcing `max_output` bytes.
// Returns the number of bytes appended (>= 0) on success, or -1 on malformed input
// or output limit violation (leaving `out` unchanged on error).
fn decompress_block(src: const u8[:], max_output: i64, out: u8[>..]&) -> i64 {
    if max_output < 0 { return -1; }
    if src.len == 0 { return 0; }
    let start_len = out.len;
    var ip: i64 = 0;

    while ip < src.len {
        let token = src[ip];
        ip += 1;

        var lit_len: i64 = token >> 4;
        if lit_len == 15 {
            var b: u8 = 255;
            while b == 255 {
                if ip >= src.len {
                    out.resize(start_len);
                    return -1;
                }
                b = src[ip];
                ip += 1;
                lit_len += b;
                if lit_len > max_output {
                    out.resize(start_len);
                    return -1;
                }
            }
        }
        if ip + lit_len > src.len || (out.len - start_len) + lit_len > max_output {
            out.resize(start_len);
            return -1;
        }
        if lit_len > 0 {
            out.append(src[ip..ip + lit_len]);
            ip += lit_len;
        }
        if ip == src.len { break; }

        if ip + 2 > src.len {
            out.resize(start_len);
            return -1;
        }
        let lo: i64 = src[ip];
        let hi: i64 = src[ip + 1];
        let offset = lo | (hi << 8);
        ip += 2;
        let produced = out.len - start_len;
        if !lz4_valid_offset(offset, produced) {
            out.resize(start_len);
            return -1;
        }

        var match_len: i64 = (token & 0x0f) + MIN_MATCH;
        if (token & 0x0f) == 15 {
            var b: u8 = 255;
            while b == 255 {
                if ip >= src.len {
                    out.resize(start_len);
                    return -1;
                }
                b = src[ip];
                ip += 1;
                match_len += b;
                if produced + match_len > max_output {
                    out.resize(start_len);
                    return -1;
                }
            }
        }
        if produced + match_len > max_output {
            out.resize(start_len);
            return -1;
        }
        let dst_off = out.len;
        out.resize(dst_off + match_len, 0);
        // Byte-by-byte copy handles overlapping RLE matches (offset < match_len).
        for k in match_len {
            out[dst_off + k] = out[dst_off + k - offset];
        }
    }

    return out.len - start_len;
}
