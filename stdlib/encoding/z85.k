// The K standard library: `encoding.z85`: ZeroMQ RFC 32 Z85 binary-to-ASCII
// encoding (25% overhead, safe inside JSON/C/XML/shell string literals).

namespace z85;

import std;

const ALPHABET: const u8[85] = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.-:+=^!/*?&<>()[]{}@%$#";

fn char_to_val(c: u8) -> i32 {
    for i in 85 {
        if ALPHABET[i] == c { return i as! i32; }
    }
    return -1;
}

// Encode binary `src` (length must be a multiple of 4) into Z85 appended to `out`.
fn encode(src: const u8[:], out: u8[>..]&) -> bool {
    if src.len % 4 != 0 { return false; }
    var pos: i64 = 0;
    while pos < src.len {
        let b0: u64 = src[pos];
        let b1: u64 = src[pos + 1];
        let b2: u64 = src[pos + 2];
        let b3: u64 = src[pos + 3];
        var v = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3;
        var chars: u8[5] = [0; 5];
        var j:     i64   = 4;
        while j >= 0 {
            chars[j] = ALPHABET[v % 85];
            v /= 85;
            j -= 1;
        }
        out.append(chars[..]);
        pos += 4;
    }
    return true;
}

// Decode Z85 string `src` (length must be a multiple of 5) into binary appended to `out`.
// Rejects invalid characters and 32-bit frame overflow (leaving `out` unchanged on error).
fn decode(src: const u8[:], out: u8[>..]&) -> bool {
    if src.len % 5 != 0 { return false; }
    let start_len = out.len;
    var pos: i64 = 0;
    while pos < src.len {
        var v: u64 = 0;
        for j in 5 {
            let d = char_to_val(src[pos + j]);
            if d < 0 {
                out.resize(start_len);
                return false;
            }
            v = v * 85 + (d as! u64);
        }
        if v > 0xffffffff {
            out.resize(start_len);
            return false;
        }
        out.push(((v >> 24) & 0xff) as! u8);
        out.push(((v >> 16) & 0xff) as! u8);
        out.push(((v >> 8) & 0xff) as! u8);
        out.push((v & 0xff) as! u8);
        pos += 5;
    }
    return true;
}
