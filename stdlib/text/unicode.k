// Pure-K strict RFC 3629 UTF-8 validation, Unicode scalar value encoding/decoding,
// rune counting, boundary-safe truncation, and U+FFFD sanitization.
namespace unicode;

import std;

const MAX_RUNE:         u32 = 0x10ffff;
const REPLACEMENT_CHAR: u32 = 0xfffd;

fn is_valid_scalar(cp: u32) -> bool {
    return cp <= MAX_RUNE && (cp < 0xd800 || cp > 0xdfff);
}

fn is_cont(b: u8) -> bool { return (b & 0xc0) == 0x80; }

// Decode one UTF-8 scalar value at `s[pos..]`.
// Enforces RFC 3629 (rejects overlong sequences, UTF-16 surrogates, and > U+10FFFF).
fn decode_rune(s: const u8[:], pos: i64, cp_out: u32&, width_out: i64&) -> bool {
    if pos < 0 || pos >= s.len { return false; }
    let b0 = s[pos];
    if b0 < 0x80 {
        cp_out = b0;
        width_out = 1;
        return true;
    }
    if b0 >= 0xc2 && b0 <= 0xdf {
        if pos + 2 > s.len { return false; }
        let b1 = s[pos + 1];
        if !is_cont(b1) { return false; }
        cp_out = (((b0 & 0x1f) as u32) << 6) | (b1 & 0x3f);
        width_out = 2;
        return true;
    }
    if b0 >= 0xe0 && b0 <= 0xef {
        if pos + 3 > s.len { return false; }
        let b1 = s[pos + 1];
        let b2 = s[pos + 2];
        if !is_cont(b1) || !is_cont(b2) { return false; }
        // Reject overlong (< U+0800) and UTF-16 surrogates (U+D800..U+DFFF).
        if b0 == 0xe0 && b1 < 0xa0 { return false; }
        if b0 == 0xed && b1 >= 0xa0 { return false; }
        cp_out = (((b0 & 0x0f) as u32) << 12) | (((b1 & 0x3f) as u32) << 6) | (b2 & 0x3f);
        width_out = 3;
        return true;
    }
    if b0 >= 0xf0 && b0 <= 0xf4 {
        if pos + 4 > s.len { return false; }
        let b1 = s[pos + 1];
        let b2 = s[pos + 2];
        let b3 = s[pos + 3];
        if !is_cont(b1) || !is_cont(b2) || !is_cont(b3) { return false; }
        // Reject overlong (< U+10000) and > U+10FFFF.
        if b0 == 0xf0 && b1 < 0x90 { return false; }
        if b0 == 0xf4 && b1 >= 0x90 { return false; }
        cp_out = (((b0 & 0x07) as u32) << 18) | (((b1 & 0x3f) as u32) << 12) |
                 (((b2 & 0x3f) as u32) << 6) | (b3 & 0x3f);
        width_out = 4;
        return true;
    }
    return false;
}

// Encode a Unicode scalar value to UTF-8 (1..4 bytes). Returns false for surrogates or > U+10FFFF.
fn encode_rune(cp: u32, out: u8[>..]&) -> bool {
    if !is_valid_scalar(cp) { return false; }
    if cp <= 0x7f {
        out.push(cp as! u8);
    } else if cp <= 0x7ff {
        out.push((0xc0 | (cp >> 6)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else if cp <= 0xffff {
        out.push((0xe0 | (cp >> 12)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else {
        out.push((0xf0 | (cp >> 18)) as! u8);
        out.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    }
    return true;
}

fn valid_utf8(s: const u8[:]) -> bool {
    var i:  i64 = 0;
    var cp: u32 = 0;
    var w:  i64 = 0;
    while i < s.len {
        if !decode_rune(s, i, cp, w) { return false; }
        i += w;
    }
    return true;
}

// Count valid Unicode scalar values in `s`. Returns -1 if `s` contains invalid UTF-8.
fn rune_count(s: const u8[:]) -> i64 {
    var i:  i64 = 0;
    var n:  i64 = 0;
    var cp: u32 = 0;
    var w:  i64 = 0;
    while i < s.len {
        if !decode_rune(s, i, cp, w) { return -1; }
        i += w;
        n += 1;
    }
    return n;
}

// Return the longest prefix of `s` of length `<= max_bytes` that ends on a valid UTF-8 boundary.
fn truncate_utf8(s: const u8[:], max_bytes: i64) -> const u8[:] {
    if max_bytes <= 0 { return s[..0]; }
    if max_bytes >= s.len { return s; }
    var i:  i64 = 0;
    var cp: u32 = 0;
    var w:  i64 = 0;
    while i < s.len {
        if !decode_rune(s, i, cp, w) { break; }
        if i + w > max_bytes { break; }
        i += w;
    }
    return s[..i];
}

// Copy `s` to `out`, replacing each invalid UTF-8 byte with U+FFFD (`\xef\xbf\xbd`).
fn sanitize_utf8(s: const u8[:], out: u8[>..]&) {
    var i:  i64 = 0;
    var cp: u32 = 0;
    var w:  i64 = 0;
    while i < s.len {
        if decode_rune(s, i, cp, w) {
            out.append(s[i..i + w]);
            i += w;
        } else {
            let _ = encode_rune(REPLACEMENT_CHAR, out);
            i += 1;
        }
    }
}
