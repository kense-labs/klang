// The K standard library: `http.webhook` — pure-K HMAC-SHA256 webhook
// signature generator & constant-time anti-replay verifier (`t=<ts>,v1=<hex>`)
// with formally verified timestamp-skew and digest-length invariants.

namespace webhook;

import std;
import crypto;
import hex;

fn webhook_valid_skew(max_skew_sec: i64) -> bool
    ensures valid: result == (0 <= max_skew_sec && max_skew_sec <= 86400)
{
    return 0 <= max_skew_sec && max_skew_sec <= 86400;
}

fn webhook_timestamp_fresh(now_sec: i64, ts_sec: i64, max_skew_sec: i64) -> bool
    requires 0 <= now_sec && now_sec <= 4000000000
    requires 0 <= ts_sec && ts_sec <= 4000000000
    requires 0 <= max_skew_sec && max_skew_sec <= 86400
    ensures exact: result == (ts_sec <= now_sec + max_skew_sec && now_sec <= ts_sec + max_skew_sec)
{
    return ts_sec <= now_sec + max_skew_sec && now_sec <= ts_sec + max_skew_sec;
}

fn webhook_sig_hex_len(n: i64) -> bool
    ensures valid: result == (n == 64)
{
    return n == 64;
}

fn append_dec(v: i64, out: u8[>..]&) {
    var n = v;
    if n == 0 { out.push('0'); return; }
    var tmp: u8[24] = [0; 24];
    var k:   i64    = 0;
    while n > 0 {
        tmp[k] = ('0' + (n % 10)) as! u8;
        n /= 10;
        k += 1;
    }
    while k > 0 { k -= 1; out.push(tmp[k]); }
}

fn parse_u64_dec(s: const u8[:], out: i64&) -> bool {
    if s.len == 0 || s.len > 15 { return false; }
    var acc: i64 = 0;
    for c in s {
        if c < '0' || c > '9' { return false; }
        acc = acc * 10 + (c - '0');
    }
    out = acc;
    return true;
}

fn compute_v1_hex(secret: const u8[:], ts_sec: i64, payload: const u8[:], hex_out: u8[>..]&) {
    var signed_msg: u8[>..] = [];
    append_dec(ts_sec, signed_msg);
    signed_msg.push('.');
    signed_msg.append(payload);
    let mac = crypto::hmac_sha256(secret, signed_msg[..]);
    hex_out.clear();
    hex::encode(hex_out, mac[..]);
}

// Build a `t=<ts>,v1=<hmac_sha256_hex>` webhook signature header value.
fn sign_header(secret: const u8[:], ts_sec: i64, payload: const u8[:], header_out: u8[>..]&) -> bool {
    if secret.len == 0 || ts_sec < 0 || ts_sec > 4000000000 { return false; }
    var v1: u8[>..] = [];
    compute_v1_hex(secret, ts_sec, payload, v1);
    header_out.clear();
    header_out.append("t=");
    append_dec(ts_sec, header_out);
    header_out.append(",v1=");
    header_out.append(v1[..]);
    return true;
}

// Verify a `t=<ts>,v1=<hex>` header against `secret`, `payload`, and anti-replay `max_skew_sec`.
fn verify_header(secret: const u8[:], header: const u8[:], payload: const u8[:],
                 now_sec: i64, max_skew_sec: i64 = 300) -> bool {
    if secret.len == 0 || now_sec < 0 || now_sec > 4000000000 || !webhook_valid_skew(max_skew_sec) {
        return false;
    }
    var has_t = false;
    var ts_sec: i64 = 0;
    var v1_off: i64 = -1;
    var v1_len: i64 = 0;
    var pos:    i64 = 0;
    while pos < header.len {
        var end = pos;
        while end < header.len && header[end] != ',' { end += 1; }
        let part = header[pos..end];
        if part.len >= 3 && part[0] == 't' && part[1] == '=' {
            if !parse_u64_dec(part[2..], ts_sec) || ts_sec > 4000000000 { return false; }
            has_t = true;
        } else if part.len >= 4 && part[0] == 'v' && part[1] == '1' && part[2] == '=' {
            v1_off = pos + 3;
            v1_len = end - v1_off;
        }
        pos = if end < header.len { end + 1 } else { header.len };
    }
    if !has_t || !webhook_sig_hex_len(v1_len) { return false; }
    if !webhook_timestamp_fresh(now_sec, ts_sec, max_skew_sec) { return false; }
    var expected: u8[>..] = [];
    compute_v1_hex(secret, ts_sec, payload, expected);
    return ct_eq(expected[..], header[v1_off..v1_off + v1_len]);
}
