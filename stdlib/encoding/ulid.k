// The K standard library: `encoding.ulid`: ULID 128-bit lexicographically
// sortable identifiers with Crockford Base32 encoding and decoding.

namespace ulid;

import std;
import os;

const ALPHABET: const u8[32] = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

struct Ulid {
    bytes: u8[16] = [0; 16],
}

fn nil() -> Ulid { return Ulid { .. }; }

// Generate a ULID for an explicit 48-bit Unix millisecond timestamp with CSPRNG randomness.
fn generate_at(unix_ms: i64) -> Ulid {
    var u = Ulid { .. };
    assert(random_bytes(u.bytes[6..]));
    let ts: u64 = if unix_ms > 0 { unix_ms as! u64 } else { 0 };
    u.bytes[0] = ((ts >> 40) & 0xff) as! u8;
    u.bytes[1] = ((ts >> 32) & 0xff) as! u8;
    u.bytes[2] = ((ts >> 24) & 0xff) as! u8;
    u.bytes[3] = ((ts >> 16) & 0xff) as! u8;
    u.bytes[4] = ((ts >> 8) & 0xff) as! u8;
    u.bytes[5] = (ts & 0xff) as! u8;
    return u;
}

// Generate a ULID using the current wall-clock Unix timestamp in milliseconds.
fn generate() -> Ulid {
    return generate_at(div_euclid(time_ns(), 1000000));
}

// Extract the 48-bit Unix millisecond timestamp from a ULID.
fn timestamp_ms(u: Ulid) -> i64 {
    var ts: u64 = 0;
    for i in 6 {
        ts = (ts << 8) | u.bytes[i];
    }
    return ts as! i64;
}

// Encode a ULID as 26 uppercase Crockford Base32 characters appended to `out`.
fn encode(u: Ulid, out: u8[>..]&) {
    let b = u.bytes;
    var dst: u8[26] = [0; 26];
    // 10 timestamp characters (48 bits, padded with 2 leading zero bits).
    dst[0] = ALPHABET[(b[0] & 0xe0) >> 5];
    dst[1] = ALPHABET[b[0] & 0x1f];
    dst[2] = ALPHABET[(b[1] & 0xf8) >> 3];
    dst[3] = ALPHABET[((b[1] & 0x07) << 2) | ((b[2] & 0xc0) >> 6)];
    dst[4] = ALPHABET[(b[2] & 0x3e) >> 1];
    dst[5] = ALPHABET[((b[2] & 0x01) << 4) | ((b[3] & 0xf0) >> 4)];
    dst[6] = ALPHABET[((b[3] & 0x0f) << 1) | ((b[4] & 0x80) >> 7)];
    dst[7] = ALPHABET[(b[4] & 0x7c) >> 2];
    dst[8] = ALPHABET[((b[4] & 0x03) << 3) | ((b[5] & 0xe0) >> 5)];
    dst[9] = ALPHABET[b[5] & 0x1f];
    // 16 randomness characters (80 bits = 2 groups of 40 bits -> 8 chars each).
    for g in 2 {
        let bo = 6 + g * 5;
        let co = 10 + g * 8;
        dst[co] = ALPHABET[(b[bo] & 0xf8) >> 3];
        dst[co + 1] = ALPHABET[((b[bo] & 0x07) << 2) | ((b[bo + 1] & 0xc0) >> 6)];
        dst[co + 2] = ALPHABET[(b[bo + 1] & 0x3e) >> 1];
        dst[co + 3] = ALPHABET[((b[bo + 1] & 0x01) << 4) | ((b[bo + 2] & 0xf0) >> 4)];
        dst[co + 4] = ALPHABET[((b[bo + 2] & 0x0f) << 1) | ((b[bo + 3] & 0x80) >> 7)];
        dst[co + 5] = ALPHABET[(b[bo + 3] & 0x7c) >> 2];
        dst[co + 6] = ALPHABET[((b[bo + 3] & 0x03) << 3) | ((b[bo + 4] & 0xe0) >> 5)];
        dst[co + 7] = ALPHABET[b[bo + 4] & 0x1f];
    }
    out.append(dst[..]);
}

fn decode_char(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as! i32; }
    var u = c;
    if u >= 'a' && u <= 'z' { u = u - 'a' + 'A'; }
    if u == 'O' { return 0; }
    if u == 'I' || u == 'L' { return 1; }
    if u >= 'A' && u <= 'H' { return (10 + (u - 'A')) as! i32; }
    if u == 'J' || u == 'K' { return (18 + (u - 'J')) as! i32; }
    if u == 'M' || u == 'N' { return (20 + (u - 'M')) as! i32; }
    if u >= 'P' && u <= 'T' { return (22 + (u - 'P')) as! i32; }
    if u >= 'V' && u <= 'Z' { return (27 + (u - 'V')) as! i32; }
    return -1;
}

// Decode a 26-character Crockford Base32 ULID string (case-insensitive; accepts I/L->1, O->0).
// Rejects invalid characters, wrong length, and 128-bit overflow (first char > '7').
fn decode(text: const u8[:]) -> Ulid, bool {
    var u = Ulid { .. };
    if text.len != 26 { return u, false; }
    var v: u8[26] = [0; 26];
    for i in 26 {
        let d = decode_char(text[i]);
        if d < 0 { return u, false; }
        v[i] = d as! u8;
    }
    if v[0] > 7 { return u, false; }

    u.bytes[0] = (v[0] << 5) | v[1];
    u.bytes[1] = (v[2] << 3) | (v[3] >> 2);
    u.bytes[2] = (v[3] << 6) | (v[4] << 1) | (v[5] >> 4);
    u.bytes[3] = (v[5] << 4) | (v[6] >> 1);
    u.bytes[4] = (v[6] << 7) | (v[7] << 2) | (v[8] >> 3);
    u.bytes[5] = (v[8] << 5) | v[9];

    for g in 2 {
        let bo = 6 + g * 5;
        let co = 10 + g * 8;
        u.bytes[bo] = (v[co] << 3) | (v[co + 1] >> 2);
        u.bytes[bo + 1] = (v[co + 1] << 6) | (v[co + 2] << 1) | (v[co + 3] >> 4);
        u.bytes[bo + 2] = (v[co + 3] << 4) | (v[co + 4] >> 1);
        u.bytes[bo + 3] = (v[co + 4] << 7) | (v[co + 5] << 2) | (v[co + 6] >> 3);
        u.bytes[bo + 4] = (v[co + 6] << 5) | v[co + 7];
    }
    return u, true;
}

fn eq(a: Ulid, b: Ulid) -> bool {
    for i in 16 {
        if a.bytes[i] != b.bytes[i] { return false; }
    }
    return true;
}

fn cmp(a: Ulid, b: Ulid) -> i32 {
    for i in 16 {
        if a.bytes[i] < b.bytes[i] { return -1; }
        if a.bytes[i] > b.bytes[i] { return 1; }
    }
    return 0;
}
