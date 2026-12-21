// The K standard library: `uuid`: RFC 9562 UUID generation, parsing, formatting,
// and ordering (v4 CSPRNG, v7 time-ordered sortable, v8 deterministic SHA-256).

namespace uuid;

import std;
import os;
import crypto;

struct Uuid {
    bytes: u8[16] = [0; 16],
}

fn nil() -> Uuid { return Uuid { .. }; }

fn max() -> Uuid { return Uuid { bytes: [0xff; 16] }; }

fn is_nil(u: Uuid) -> bool {
    var acc: u8 = 0;
    for i in 16 { acc |= u.bytes[i]; }
    return acc == 0;
}

// Generate an RFC 9562 version 4 (CSPRNG random) UUID.
fn v4() -> Uuid {
    var u = Uuid { .. };
    assert(random_bytes(u.bytes[..]));
    u.bytes[6] = (u.bytes[6] & 0x0f) | 0x40;
    u.bytes[8] = (u.bytes[8] & 0x3f) | 0x80;
    return u;
}

// Generate an RFC 9562 version 7 (Unix-ms time-ordered, lexicographically sortable) UUID
// using an explicit millisecond timestamp.
fn v7_at_ms(unix_ms: i64) -> Uuid {
    var u = Uuid { .. };
    assert(random_bytes(u.bytes[6..]));
    let ts: u64 = if unix_ms > 0 { unix_ms as! u64 } else { 0 };
    u.bytes[0] = ((ts >> 40) & 0xff) as! u8;
    u.bytes[1] = ((ts >> 32) & 0xff) as! u8;
    u.bytes[2] = ((ts >> 24) & 0xff) as! u8;
    u.bytes[3] = ((ts >> 16) & 0xff) as! u8;
    u.bytes[4] = ((ts >> 8) & 0xff) as! u8;
    u.bytes[5] = (ts & 0xff) as! u8;
    u.bytes[6] = (u.bytes[6] & 0x0f) | 0x70;
    u.bytes[8] = (u.bytes[8] & 0x3f) | 0x80;
    return u;
}

// Generate an RFC 9562 version 7 UUID using the current wall-clock time in milliseconds.
fn v7() -> Uuid {
    let ms = div_euclid(time_ns(), 1000000);
    return v7_at_ms(ms);
}

// Generate a deterministic RFC 9562 version 8 name-based UUID using SHA-256(namespace || name).
fn v8_sha256(ns: Uuid, name: const u8[:]) -> Uuid {
    var st = crypto::sha256_init();
    crypto::sha256_update(st, ns.bytes[..]);
    crypto::sha256_update(st, name);
    let dig = crypto::sha256_final(st);
    var u = Uuid { .. };
    for i in 16 { u.bytes[i] = dig[i]; }
    u.bytes[6] = (u.bytes[6] & 0x0f) | 0x80;
    u.bytes[8] = (u.bytes[8] & 0x3f) | 0x80;
    return u;
}

fn version(u: Uuid) -> u8 { return (u.bytes[6] >> 4) & 0x0f; }

// Returns the RFC 9562 variant bits: 2 for standard RFC 4122/9562 (`10xx`), 0 for NCS, 3 for Microsoft/future.
fn variant(u: Uuid) -> u8 {
    let b = u.bytes[8];
    if (b & 0x80) == 0 { return 0; }
    if (b & 0xc0) == 0x80 { return 2; }
    return 3;
}

// Extracts the 48-bit Unix millisecond timestamp from a UUIDv7 (returns -1 if not v7).
fn timestamp_ms(u: Uuid) -> i64 {
    if version(u) != 7 { return -1; }
    let ms: u64 = ((u.bytes[0] as u64) << 40) | ((u.bytes[1] as u64) << 32) |
                  ((u.bytes[2] as u64) << 24) | ((u.bytes[3] as u64) << 16) |
                  ((u.bytes[4] as u64) << 8) | u.bytes[5];
    return ms as! i64;
}

fn hex_nib(v: u8, upper: bool) -> u8 {
    if v < 10 { return '0' + v; }
    return (if upper { 'A' } else { 'a' }) + (v - 10);
}

fn format_impl(u: Uuid, out: u8[>..]&, upper: bool) {
    for i in 16 {
        if i == 4 || i == 6 || i == 8 || i == 10 { out.push('-'); }
        out.push(hex_nib((u.bytes[i] >> 4) & 0x0f, upper));
        out.push(hex_nib(u.bytes[i] & 0x0f, upper));
    }
}

// Canonical 36-character lowercase form `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`.
fn format(u: Uuid, out: u8[>..]&) { format_impl(u, out, false); }

// 36-character uppercase form.
fn format_upper(u: Uuid, out: u8[>..]&) { format_impl(u, out, true); }

// RFC 9562 URN form `urn:uuid:xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`.
fn format_urn(u: Uuid, out: u8[>..]&) {
    out.append("urn:uuid:");
    format_impl(u, out, false);
}

fn parse_hex(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as i32; }
    if c >= 'a' && c <= 'f' { return (c - 'a' + 10) as i32; }
    if c >= 'A' && c <= 'F' { return (c - 'A' + 10) as i32; }
    return -1;
}

// Parse a UUID in canonical 36-char, uppercase, braced `{...}`, `urn:uuid:...`,
// or compact 32-hex form. Rejects malformed lengths, bad hyphen positions, and non-hex chars.
fn parse(text: const u8[:]) -> Uuid, bool {
    var s = text;
    if s.len == 45 && (s[0..9] == "urn:uuid:" || s[0..9] == "URN:UUID:") {
        s = s[9..];
    } else if s.len == 38 && s[0] == '{' && s[37] == '}' {
        s = s[1..37];
    }
    var u = Uuid { .. };
    if s.len == 32 {
        for i in 16 {
            let hi = parse_hex(s[i * 2]);
            let lo = parse_hex(s[i * 2 + 1]);
            if hi < 0 || lo < 0 { return Uuid { .. }, false; }
            u.bytes[i] = ((hi << 4) | lo) as! u8;
        }
        return u, true;
    }
    if s.len != 36 { return Uuid { .. }, false; }
    if s[8] != '-' || s[13] != '-' || s[18] != '-' || s[23] != '-' {
        return Uuid { .. }, false;
    }
    var bi: i64 = 0;
    var p:  i64 = 0;
    while p < 36 {
        if p == 8 || p == 13 || p == 18 || p == 23 {
            p += 1;
            continue;
        }
        let hi = parse_hex(s[p]);
        let lo = parse_hex(s[p + 1]);
        if hi < 0 || lo < 0 { return Uuid { .. }, false; }
        u.bytes[bi] = ((hi << 4) | lo) as! u8;
        bi += 1;
        p += 2;
    }
    return u, true;
}

fn eq(a: Uuid, b: Uuid) -> bool {
    for i in 16 {
        if a.bytes[i] != b.bytes[i] { return false; }
    }
    return true;
}

// Lexicographic comparison (-1, 0, 1); matches chronological order for UUIDv7.
fn cmp(a: Uuid, b: Uuid) -> i32 {
    for i in 16 {
        if a.bytes[i] < b.bytes[i] { return -1; }
        if a.bytes[i] > b.bytes[i] { return 1; }
    }
    return 0;
}
