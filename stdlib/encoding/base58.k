// The K standard library: `encoding.base58`: Standard Bitcoin/IPFS/Solana
// Base58 and Base58Check (double-SHA-256 4-byte checksum) codec.

namespace base58;

import std;
import crypto;

const ALPHABET: const u8[58] = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";

fn decode_upper_1(c: u8) -> i32
    ensures ok: result == -1 || (9 <= result && result < 22)
{
    if c >= 'A' && c <= 'H' { return 9 + (c as i32 - 'A'); }
    if c >= 'J' && c <= 'N' { return 17 + (c as i32 - 'J'); }
    return -1;
}

fn decode_upper(c: u8) -> i32
    ensures ok: result == -1 || (9 <= result && result < 33)
{
    if c >= 'P' && c <= 'Z' { return 22 + (c as i32 - 'P'); }
    return decode_upper_1(c);
}

fn decode_lower(c: u8) -> i32
    ensures ok: result == -1 || (33 <= result && result < 58)
{
    if c >= 'a' && c <= 'k' { return 33 + (c as i32 - 'a'); }
    if c >= 'm' && c <= 'z' { return 44 + (c as i32 - 'm'); }
    return -1;
}

fn decode_alpha(c: u8) -> i32
    ensures ok: result == -1 || (9 <= result && result < 58)
{
    if c <= 'Z' { return decode_upper(c); }
    return decode_lower(c);
}

fn decode_digit(c: u8) -> i32
    ensures valid_range: result == -1 || (0 <= result && result < 58)
{
    if c >= '1' && c <= '9' { return c as i32 - '1'; }
    return decode_alpha(c);
}

// Encode `src` bytes into Base58 appended to `out` (preserving leading zero bytes as '1').
fn encode(src: const u8[:], out: u8[>..]&) {
    if src.len == 0 { return; }
    var zeros: i64 = 0;
    while zeros < src.len && src[zeros] == 0 { zeros += 1; }

    // Base-58 digits stored least-significant first.
    var digits: u8[>..] = [];
    var idx = zeros;
    while idx < src.len {
        var carry: i64 = src[idx];
        for j in digits.len {
            let dj: i64 = digits[j];
            let v = dj * 256 + carry;
            digits[j] = (v % 58) as! u8;
            carry = v / 58;
        }
        while carry > 0 {
            digits.push((carry % 58) as! u8);
            carry /= 58;
        }
        idx += 1;
    }

    for i in zeros { out.push('1'); }
    var k = digits.len;
    while k > 0 {
        k -= 1;
        out.push(ALPHABET[digits[k]]);
    }
}

// Decode a Base58 string `src` into bytes appended to `out`.
// Returns false (leaving `out` unchanged) if any character is outside the Base58 alphabet.
fn decode(src: const u8[:], out: u8[>..]&) -> bool {
    if src.len == 0 { return true; }
    var zeros: i64 = 0;
    while zeros < src.len && src[zeros] == '1' { zeros += 1; }

    var bytes_le: u8[>..] = [];
    var idx = zeros;
    while idx < src.len {
        let d = decode_digit(src[idx]);
        if d < 0 { return false; }
        var carry: i64 = d;
        for j in bytes_le.len {
            let bj: i64 = bytes_le[j];
            let v = bj * 58 + carry;
            bytes_le[j] = (v & 0xff) as! u8;
            carry = v >> 8;
        }
        while carry > 0 {
            bytes_le.push((carry & 0xff) as! u8);
            carry >>= 8;
        }
        idx += 1;
    }

    for i in zeros { out.push(0); }
    var k = bytes_le.len;
    while k > 0 {
        k -= 1;
        out.push(bytes_le[k]);
    }
    return true;
}

// Base58Check encode: appends SHA256(SHA256(payload))[0..4] and Base58-encodes.
fn encode_check(payload: const u8[:], out: u8[>..]&) {
    let h1 = crypto::sha256(payload);
    let h2 = crypto::sha256(h1[..]);
    var buf: u8[>..] = [];
    if payload.len > 0 { buf.append(payload); }
    buf.append(h2[0..4]);
    encode(buf[..], out);
}

// Base58Check decode: verifies the trailing 4-byte double-SHA-256 checksum in constant time.
fn decode_check(src: const u8[:], out: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    if !decode(src, raw) || raw.len < 4 { return false; }
    let payload_len = raw.len - 4;
    let payload = raw[0..payload_len];
    let h1 = crypto::sha256(payload);
    let h2 = crypto::sha256(h1[..]);
    var diff: u8 = 0;
    for i in 4 { diff |= raw[payload_len + i] ^ h2[i]; }
    if diff != 0 { return false; }
    if payload_len > 0 { out.append(payload); }
    return true;
}
