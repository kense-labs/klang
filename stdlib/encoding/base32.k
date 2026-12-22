// Pure-K RFC 4648 Base32 (§6 Standard) and Base32hex (§7 Extended Hex) codec.
// Enforces canonical zero trailing pad bits on decode to prevent malleability.
namespace base32;

import std;

let STD_ALPHA: const u8[:] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
let HEX_ALPHA: const u8[:] = "0123456789ABCDEFGHIJKLMNOPQRSTUV";

fn std_val(c: u8) -> i64
    ensures range: result == -1 || (0 <= result && result <= 31)
{
    if c >= 'A' && c <= 'Z' { return c - 'A'; }
    if c >= 'a' && c <= 'z' { return c - 'a'; }
    if c >= '2' && c <= '7' { return (c - '2') as i64 + 26; }
    return -1;
}

fn hex_val(c: u8) -> i64
    ensures range: result == -1 || (0 <= result && result <= 31)
{
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'A' && c <= 'V' { return (c - 'A') as i64 + 10; }
    if c >= 'a' && c <= 'v' { return (c - 'a') as i64 + 10; }
    return -1;
}

fn b32_chunk_chars(rem: i64) -> i64
    requires 1 <= rem && rem <= 100000000
    ensures valid: 2 <= result && result <= 8 && result != 3 && result != 6
{
    return if rem >= 5 { 8 }
        else if rem == 4 { 7 }
        else if rem == 3 { 5 }
        else if rem == 2 { 4 }
        else { 2 };
}

proof fn b32_bits_cover(nbytes: nat)
    requires 1 <= nbytes && nbytes <= 5
    ensures enough: nbytes * 8 <= 40
{}

fn encode_with(src: const u8[:], alpha: const u8[:], with_pad: bool, out: u8[>..]&) {
    var i: i64 = 0;
    while i < src.len {
        let rem = src.len - i;
        let b0 = src[i] as u64;
        let b1 = if rem > 1 { src[i + 1] as u64 } else { 0 };
        let b2 = if rem > 2 { src[i + 2] as u64 } else { 0 };
        let b3 = if rem > 3 { src[i + 3] as u64 } else { 0 };
        let b4 = if rem > 4 { src[i + 4] as u64 } else { 0 };
        let acc = (b0 << 32) | (b1 << 24) | (b2 << 16) | (b3 << 8) | b4;

        let nchars: i64 = b32_chunk_chars(rem);

        for k in nchars {
            let sh = ((7 - k) * 5) as! u64;
            let idx = ((acc >> sh) & 31) as i64;
            out.push(alpha[idx]);
        }
        if with_pad {
            for _ in 8 - nchars { out.push('='); }
        }
        i += if rem >= 5 { 5 } else { rem };
    }
}

fn decode_with(src: const u8[:], use_hex: bool, out: u8[>..]&) -> bool {
    let start = out.len;
    // Strip optional trailing '=' padding (must be canonical quantum if present).
    var end = src.len;
    var eq_count: i64 = 0;
    while end > 0 && src[end - 1] == '=' {
        end -= 1;
        eq_count += 1;
    }
    if eq_count > 0 && (src.len % 8 != 0 || eq_count > 6) { return false; }
    let tail = end % 8;
    if tail == 1 || tail == 3 || tail == 6 { return false; }

    var i: i64 = 0;
    while i < end {
        let chunk = if end - i >= 8 { 8 } else { end - i };
        var acc: u64 = 0;
        for k in chunk {
            let v = if use_hex { hex_val(src[i + k]) } else { std_val(src[i + k]) };
            if v < 0 {
                out.resize(start);
                return false;
            }
            acc = (acc << 5) | (v as u64);
        }
        let nbytes: i64 = if chunk == 8 { 5 }
            else if chunk == 7 { 4 }
            else if chunk == 5 { 3 }
            else if chunk == 4 { 2 }
            else { 1 };
        let unused_bits = (chunk * 5 - nbytes * 8) as! u64;
        if unused_bits > 0 && (acc & ((1 << unused_bits) - 1)) != 0 {
            out.resize(start);
            return false;
        }
        acc = acc >> unused_bits;
        for k in nbytes {
            let sh = ((nbytes - 1 - k) * 8) as! u64;
            out.push(((acc >> sh) & 0xff) as! u8);
        }
        i += chunk;
    }
    return true;
}

fn encode(src: const u8[:], out: u8[>..]&) { encode_with(src, STD_ALPHA, true, out); }
fn encode_nopad(src: const u8[:], out: u8[>..]&) { encode_with(src, STD_ALPHA, false, out); }
fn decode(src: const u8[:], out: u8[>..]&) -> bool { return decode_with(src, false, out); }

fn encode_hex(src: const u8[:], out: u8[>..]&) { encode_with(src, HEX_ALPHA, true, out); }
fn decode_hex(src: const u8[:], out: u8[>..]&) -> bool { return decode_with(src, true, out); }
