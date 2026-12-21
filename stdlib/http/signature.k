// The K standard library: `http.signature` — pure-K webhook & HTTP API
// HMAC-SHA256 request signing (`t=<unix>,v1=<hex>`), dual-secret rotation,
// overflow-safe anti-replay clock-skew enforcement, and fluent RFC 9110
// `WWW-Authenticate` challenge builder.

namespace http_signature;

import std;
import crypto;
import hex;

const VERIFY_OK:            i32 = 0;
const VERIFY_MALFORMED:     i32 = 1;
const VERIFY_SKEW_EXCEEDED: i32 = 2;
const VERIFY_INVALID_SIG:   i32 = 3;

fn ct_eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var diff: u8 = 0;
    for i in a.len {
        diff |= a[i] ^ b[i];
    }
    return diff == 0;
}

fn is_lower_hex_64(s: const u8[:]) -> bool {
    if s.len != 64 { return false; }
    for c in s {
        if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) { return false; }
    }
    return true;
}

fn parse_nonneg_i64(s: const u8[:], out: i64&) -> bool {
    if s.len == 0 || s.len > 19 { return false; }
    var acc: i64 = 0;
    for c in s {
        if c < '0' || c > '9' { return false; }
        let d: i64 = c - '0';
        if acc > (0x7fffffffffffffff - d) / 10 { return false; }
        acc = acc * 10 + d;
    }
    out = acc;
    return true;
}

fn compute_mac_hex(secret: const u8[:], timestamp_unix: i64, payload: const u8[:], out_hex: u8[>..]&) {
    var msg: u8[>..] = [];
    format(msg, timestamp_unix, ".");
    if payload.len > 0 { msg.append(payload); }
    let mac = crypto::hmac_sha256(secret, msg[..]);
    out_hex.clear();
    hex::encode(out_hex, mac[..]);
}

// Compute canonical webhook signature header `t=<timestamp_unix>,v1=<64-lower-hex>`.
fn sign_header(secret: const u8[:], timestamp_unix: i64, payload: const u8[:], out: u8[>..]&) -> bool {
    if secret.len == 0 || timestamp_unix < 0 { return false; }
    var mac_hex: u8[>..] = [];
    compute_mac_hex(secret, timestamp_unix, payload, mac_hex);
    format(out, "t=", timestamp_unix, ",v1=", mac_hex[..]);
    return true;
}

// Overflow-safe anti-replay skew check: `|now_unix - ts_unix| <= max_skew_sec` for non-negative inputs.
fn within_skew(ts_unix: i64, now_unix: i64, max_skew_sec: i64) -> bool {
    if ts_unix < 0 || now_unix < 0 || max_skew_sec < 0 { return false; }
    let delta = if now_unix >= ts_unix { now_unix - ts_unix } else { ts_unix - now_unix };
    return delta <= max_skew_sec;
}

// Verify a `t=<unix>,v1=<hex>[,v1=<hex>...]` signature header against `secret`.
fn verify_header(secret: const u8[:], header: const u8[:], payload: const u8[:],
                 now_unix: i64, max_skew_sec: i64) -> i32 {
    if secret.len == 0 || header.len == 0 || max_skew_sec < 0 || now_unix < 0 {
        return VERIFY_MALFORMED;
    }
    var has_ts = false;
    var ts_val:       i64     = 0;
    var v1_count:     i64     = 0;
    var expected_hex: u8[>..] = [];
    var mac_ready = false;
    var matched = false;

    // Pass 1: parse all comma-separated `k=v` pairs strictly (reject duplicate `t=`, spaces, CRLF, or invalid v1 hex).
    var pos: i64 = 0;
    while pos < header.len {
        let comma = find(header[pos..], ",");
        let end = if comma < 0 { header.len } else { pos + comma };
        let part = header[pos..end];
        if part.len == 0 { return VERIFY_MALFORMED; }
        let eq = find(part, "=");
        if eq <= 0 || eq + 1 >= part.len { return VERIFY_MALFORMED; }
        let k = part[..eq];
        let v = part[eq + 1..];
        if k == "t" {
            if has_ts || !parse_nonneg_i64(v, ts_val) { return VERIFY_MALFORMED; }
            has_ts = true;
        } else if k == "v1" {
            if !is_lower_hex_64(v) { return VERIFY_MALFORMED; }
            v1_count += 1;
        } else {
            return VERIFY_MALFORMED;
        }
        pos = if comma < 0 { header.len } else { end + 1 };
    }
    if !has_ts || v1_count == 0 { return VERIFY_MALFORMED; }
    if !within_skew(ts_val, now_unix, max_skew_sec) { return VERIFY_SKEW_EXCEEDED; }

    compute_mac_hex(secret, ts_val, payload, expected_hex);
    mac_ready = true;

    // Pass 2: constant-time compare every `v1=` entry without short-circuiting on secret match.
    pos = 0;
    while pos < header.len {
        let comma = find(header[pos..], ",");
        let end = if comma < 0 { header.len } else { pos + comma };
        let part = header[pos..end];
        let eq = find(part, "=");
        if part[..eq] == "v1" && mac_ready {
            if ct_eq_bytes(part[eq + 1..], expected_hex[..]) {
                matched = true;
            }
        }
        pos = if comma < 0 { header.len } else { end + 1 };
    }
    return if matched { VERIFY_OK } else { VERIFY_INVALID_SIG };
}

// Verify against an active secret and optional previous secret during zero-downtime key rotation.
fn verify_rotating(active: const u8[:], previous: const u8[:], header: const u8[:],
                   payload: const u8[:], now_unix: i64, max_skew_sec: i64) -> i32 {
    let r1 = verify_header(active, header, payload, now_unix, max_skew_sec);
    if r1 == VERIFY_OK || r1 == VERIFY_MALFORMED || r1 == VERIFY_SKEW_EXCEEDED { return r1; }
    if previous.len == 0 { return r1; }
    return verify_header(previous, header, payload, now_unix, max_skew_sec);
}

// Fluent UFCS webhook verifier with sticky configuration.
root struct Verifier {
    active:       u8[>..] = [],
    previous:     u8[>..] = [],
    max_skew_sec: i64     = 300,
}

fn with_active(v: Verifier&, secret: const u8[:]) -> Verifier& {
    v.active.clear();
    v.active.append(secret);
    return v;
}

fn with_previous(v: Verifier&, secret: const u8[:]) -> Verifier& {
    v.previous.clear();
    v.previous.append(secret);
    return v;
}

fn with_max_skew(v: Verifier&, max_skew_sec: i64) -> Verifier& {
    v.max_skew_sec = max_skew_sec;
    return v;
}

fn verify(v: Verifier&, header: const u8[:], payload: const u8[:], now_unix: i64) -> i32 {
    return verify_rotating(v.active[..], v.previous[..], header, payload, now_unix, v.max_skew_sec);
}

// Fluent RFC 9110 `WWW-Authenticate` header builder with sticky-error injection protection.
root struct ChallengeBuilder {
    buf:        u8[>..] = [],
    param_cnt:  i64     = 0,
    has_scheme: bool    = false,
    failed:     bool    = false,
}

fn is_token_char(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
           (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.';
}

fn is_safe_quoted(s: const u8[:]) -> bool {
    for c in s {
        if c < 0x20 || c == 0x7f || c == '"' || c == '\\' { return false; }
    }
    return true;
}

fn scheme(b: ChallengeBuilder&, name: const u8[:]) -> ChallengeBuilder& {
    if b.failed || b.has_scheme || name.len == 0 {
        b.failed = true;
        return b;
    }
    for c in name {
        if !is_token_char(c) {
            b.failed = true;
            return b;
        }
    }
    b.buf.append(name);
    b.has_scheme = true;
    return b;
}

fn param(b: ChallengeBuilder&, key: const u8[:], value: const u8[:]) -> ChallengeBuilder& {
    if b.failed || !b.has_scheme || key.len == 0 || !is_safe_quoted(value) {
        b.failed = true;
        return b;
    }
    for c in key {
        if !is_token_char(c) {
            b.failed = true;
            return b;
        }
    }
    if b.param_cnt == 0 {
        b.buf.push(' ');
    } else {
        b.buf.append(", ");
    }
    format(b.buf, key, "=\"", value, "\"");
    b.param_cnt += 1;
    return b;
}

fn build(b: ChallengeBuilder&, out: u8[>..]&) -> bool {
    if b.failed || !b.has_scheme { return false; }
    out.append(b.buf[..]);
    return true;
}
