// The K standard library: `encoding.leb128`: Unsigned/Signed LEB128 and ZigZag
// variable-length binary integer codecs (WebAssembly, DWARF, Git, SQLite).

namespace leb128;

import std;

// ZigZag-encode a signed 64-bit integer so small-magnitude negative values encode compactly.
fn zigzag_encode(v: i64) -> u64
    ensures parity_zero: (v == 0) == (result == 0) && (v >= 0) == (result % 2 == 0)
{
    if v >= 0 { return (v as! u64) * 2; }
    return ((-(v + 1)) as! u64) * 2 + 1;
}

// Invert `zigzag_encode`.
fn zigzag_decode(u: u64) -> i64
    ensures sign_zero: (u == 0) == (result == 0) && (u % 2 == 0) == (result >= 0)
{
    let half = (u / 2) as! i64;
    if u % 2 == 0 { return half; }
    return -half - 1;
}

// Encode `v` as canonical unsigned LEB128 (1..10 bytes) appended to `out`.
fn encode_u64(v: u64, out: u8[>..]&) {
    var x = v;
    while true {
        let byte: u8 = (x & 0x7f) as! u8;
        x >>= 7;
        if x == 0 {
            out.push(byte);
            return;
        }
        out.push(byte | 0x80);
    }
}

// Decode an unsigned LEB128 u64 starting at `pos`. Advances `pos` only on success.
fn decode_u64(src: const u8[:], pos: i64&, out: u64&) -> bool {
    var cur = pos;
    var acc:   u64 = 0;
    var shift: u64 = 0;
    while cur < src.len {
        let b = src[cur];
        cur += 1;
        if shift == 63 && b > 1 { return false; }
        let low: u64 = b & 0x7f;
        acc |= low << shift;
        if (b & 0x80) == 0 {
            pos = cur;
            out = acc;
            return true;
        }
        shift += 7;
    }
    return false;
}

// Encode `v` as canonical signed LEB128 (1..10 bytes) appended to `out`.
fn encode_i64(v: i64, out: u8[>..]&) {
    var x = v;
    while true {
        let byte: u8 = (x & 0x7f) as! u8;
        x >>= 7;
        let sign_bit = (byte & 0x40) != 0;
        if (x == 0 && !sign_bit) || (x == -1 && sign_bit) {
            out.push(byte);
            return;
        }
        out.push(byte | 0x80);
    }
}

// Decode a signed LEB128 i64 starting at `pos` with sign extension and overflow rejection.
fn decode_i64(src: const u8[:], pos: i64&, out: i64&) -> bool {
    var cur = pos;
    var acc:   u64 = 0;
    var shift: u64 = 0;
    while cur < src.len {
        let b = src[cur];
        cur += 1;
        if shift == 63 {
            // 10th byte: continuation bit must be 0 and bits 1..6 must match sign bit 0.
            if b != 0x00 && b != 0x7f { return false; }
        }
        let low: u64 = b & 0x7f;
        acc |= low << shift;
        shift += 7;
        if (b & 0x80) == 0 {
            if shift < 64 && (b & 0x40) != 0 {
                let all_ones: u64 = 0xffffffffffffffff;
                acc |= all_ones << shift;
            }
            pos = cur;
            out = acc as! i64;
            return true;
        }
    }
    return false;
}

// Encode `v` using ZigZag + unsigned LEB128.
fn encode_zigzag(v: i64, out: u8[>..]&) {
    encode_u64(zigzag_encode(v), out);
}

// Decode a ZigZag + unsigned LEB128 i64 starting at `pos`.
fn decode_zigzag(src: const u8[:], pos: i64&, out: i64&) -> bool {
    var u: u64 = 0;
    if !decode_u64(src, pos, u) { return false; }
    out = zigzag_decode(u);
    return true;
}
