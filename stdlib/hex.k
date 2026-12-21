// The K standard library: `hex`: RFC 4648 §8 hexadecimal encoding and decoding.
// Both encode and decode are `simd fn`s using branchless nibble arithmetic.

namespace hex;

import std;

let INVALID: u8 = 255;

fn digit(n: u8) -> u8 {
    let off: u8 = if n < 10 { '0' } else { 'a' - 10 };
    return n + off;
}

fn nibble(c: u8) -> u8 {
    var v = INVALID;
    if c - '0' < 10 { v = c - '0'; }
    if c - 'a' < 6 { v = c - 'a' + 10; }
    if c - 'A' < 6 { v = c - 'A' + 10; }
    return v;
}

// Appends lowercase hexadecimal characters (two per byte of `src`) to `out`.
simd fn encode(out: u8[>..]&, src: const u8[:]) {
    let start = out.len;
    out.resize(start + src.len * 2, 0);
    let dst = out[start..];
    var s = src;
    var d = dst;
    while s.len >= 1 && d.len >= 2 {
        let b = s[0];
        d[0] = digit(b >> 4);
        d[1] = digit(b & 15);
        s = s[1..];
        d = d[2..];
    }
}

// Appends decoded bytes from hex text `src` (lowercase or uppercase) to `out`.
// Returns false and leaves `out` unchanged if `src.len` is odd or contains non-hex characters.
simd fn decode(out: u8[>..]&, src: const u8[:]) -> bool {
    if src.len % 2 != 0 { return false; }
    let start = out.len;
    out.resize(start + src.len / 2, 0);
    let dst = out[start..];
    var s = src;
    var o = dst;
    var seen: u8 = 0;
    while s.len >= 2 && o.len >= 1 {
        let hi = nibble(s[0]);
        let lo = nibble(s[1]);
        seen |= hi | lo;
        o[0] = (hi << 4) | lo;
        s = s[2..];
        o = o[1..];
    }
    if seen == INVALID {
        out.resize(start);
        return false;
    }
    return true;
}
