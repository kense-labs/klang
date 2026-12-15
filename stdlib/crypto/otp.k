// Pure-K RFC 4226 (HOTP) and RFC 6238 (TOTP) One-Time Password authentication.
// Supports HMAC-SHA1 (default), HMAC-SHA256, and HMAC-SHA512 with constant-time verify.
namespace otp;

import std;
import crypto;
import encoding.base32;
import url;

let ALGO_SHA1:   i32 = 1;
let ALGO_SHA256: i32 = 256;
let ALGO_SHA512: i32 = 512;

fn rotl32(x: u32, n: u32) -> u32 { return (x << n) | (x >> (32 - n)); }

// RFC 3174 SHA-1 (used strictly for RFC 4226/6238 HOTP/TOTP interoperability).
fn sha1_raw(data: const u8[:]) -> u8[20] {
    var h0: u32 = 0x67452301;
    var h1: u32 = 0xefcdab89;
    var h2: u32 = 0x98badcfe;
    var h3: u32 = 0x10325476;
    var h4: u32 = 0xc3d2e1f0;

    var buf: u8[>..] = [];
    buf.append(data);
    let bit_len: u64 = (data.len as u64) * 8;
    buf.push(0x80);
    while (buf.len % 64) != 56 { buf.push(0); }
    for i in 8 {
        let sh = ((7 - i) * 8) as! u64;
        buf.push(((bit_len >> sh) & 0xff) as! u8);
    }

    var w:   u32[80] = [0; 80];
    var off: i64     = 0;
    while off < buf.len {
        for i in 16 {
            let p = off + i * 4;
            w[i] = ((buf[p] as u32) << 24) | ((buf[p + 1] as u32) << 16) |
                   ((buf[p + 2] as u32) << 8) | buf[p + 3];
        }
        var i: i64 = 16;
        while i < 80 {
            w[i] = rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
            i += 1;
        }
        var a = h0;
        var b = h1;
        var c = h2;
        var d = h3;
        var e = h4;
        for r in 80 {
            var f: u32 = 0;
            var k: u32 = 0;
            if r < 20 {
                f = (b & c) | ((~b) & d);
                k = 0x5a827999;
            } else if r < 40 {
                f = b ^ c ^ d;
                k = 0x6ed9eba1;
            } else if r < 60 {
                f = (b & c) | (b & d) | (c & d);
                k = 0x8f1bbcdc;
            } else {
                f = b ^ c ^ d;
                k = 0xca62c1d6;
            }
            let tmp = rotl32(a, 5) + f + e + k + w[r];
            e = d;
            d = c;
            c = rotl32(b, 30);
            b = a;
            a = tmp;
        }
        h0 += a;
        h1 += b;
        h2 += c;
        h3 += d;
        h4 += e;
        off += 64;
    }

    var out: u8[20] = [0; 20];
    let hs: u32[5] = [h0, h1, h2, h3, h4];
    for idx in 5 {
        out[idx * 4] = ((hs[idx] >> 24) & 0xff) as! u8;
        out[idx * 4 + 1] = ((hs[idx] >> 16) & 0xff) as! u8;
        out[idx * 4 + 2] = ((hs[idx] >> 8) & 0xff) as! u8;
        out[idx * 4 + 3] = (hs[idx] & 0xff) as! u8;
    }
    return out;
}

fn hmac_sha1(key: const u8[:], msg: const u8[:]) -> u8[20] {
    var kblk: u8[64] = [0; 64];
    if key.len > 64 {
        let kh = sha1_raw(key);
        for i in 20 { kblk[i] = kh[i]; }
    } else {
        for i in key.len { kblk[i] = key[i]; }
    }
    var inner: u8[>..] = [];
    for i in 64 { inner.push(kblk[i] ^ 0x36); }
    inner.append(msg);
    let ih = sha1_raw(inner[..]);

    var outer: u8[>..] = [];
    for i in 64 { outer.push(kblk[i] ^ 0x5c); }
    outer.append(ih[..]);
    return sha1_raw(outer[..]);
}

fn pow10(digits: i32) -> i64 {
    var p: i64 = 1;
    for _ in digits { p *= 10; }
    return p;
}

// Compute RFC 4226 HOTP numeric code (returns -1 on invalid digits/algo).
fn hotp(secret: const u8[:], counter: u64, digits: i32, algo: i32) -> i64 {
    if digits < 6 || digits > 10 { return -1; }
    var ctr: u8[8] = [0; 8];
    for i in 8 {
        let sh = ((7 - i) * 8) as! u64;
        ctr[i] = ((counter >> sh) & 0xff) as! u8;
    }

    var mac: u8[>..] = [];
    if algo == ALGO_SHA1 {
        let m = hmac_sha1(secret, ctr[..]);
        mac.append(m[..]);
    } else if algo == ALGO_SHA256 {
        let m = crypto::hmac_sha256(secret, ctr[..]);
        mac.append(m[..]);
    } else if algo == ALGO_SHA512 {
        let m = crypto::hmac_sha512(secret, ctr[..]);
        mac.append(m[..]);
    } else {
        return -1;
    }

    let off = (mac[mac.len - 1] & 0x0f) as i64;
    let bin: u32 = (((mac[off] & 0x7f) as u32) << 24) |
                   ((mac[off + 1] as u32) << 16) |
                   ((mac[off + 2] as u32) << 8) |
                   mac[off + 3];
    return bin % pow10(digits);
}

// Format a numeric OTP code with leading zeros to exact width `digits`.
fn format_code(code: i64, digits: i32, out: u8[>..]&) {
    var tmp: u8[16] = [0; 16];
    var v = if code < 0 { 0 } else { code };
    for i in digits {
        tmp[digits - 1 - i] = ('0' + (v % 10)) as! u8;
        v /= 10;
    }
    for i in digits { out.push(tmp[i]); }
}

// Compute RFC 6238 TOTP numeric code (returns -1 on invalid period/digits/algo/negative time).
fn totp(secret: const u8[:], unix_sec: i64, period: i64, digits: i32, algo: i32) -> i64 {
    if period <= 0 || unix_sec < 0 { return -1; }
    let step = (unix_sec / period) as u64;
    return hotp(secret, step, digits, algo);
}

// Constant-time TOTP verification across `[step - skew, step + skew]`.
fn verify_totp(secret: const u8[:], code: const u8[:], unix_sec: i64,
               period: i64, digits: i32, skew: i64, algo: i32) -> bool {
    if period <= 0 || unix_sec < 0 || digits < 6 || digits > 10 || skew < 0 { return false; }
    if code.len != digits { return false; }
    let base_step = unix_sec / period;
    var matched = false;
    var delta = -skew;
    while delta <= skew {
        let s = base_step + delta;
        if s >= 0 {
            let expected = hotp(secret, s as u64, digits, algo);
            if expected >= 0 {
                var exp_buf: u8[>..] = [];
                format_code(expected, digits, exp_buf);
                if ct_eq(exp_buf[..], code) { matched = true; }
            }
        }
        delta += 1;
    }
    return matched;
}

// Format an `otpauth://totp/<issuer>:<account>?secret=...&issuer=...&algorithm=...&digits=...&period=...` URI.
fn format_otpauth_uri(issuer: const u8[:], account: const u8[:], secret: const u8[:],
                      digits: i32, period: i64, algo: i32, out: u8[>..]&) {
    out.append("otpauth://totp/");
    url::percent_encode(issuer, out);
    out.push(':');
    url::percent_encode(account, out);
    out.append("?secret=");
    base32::encode_nopad(secret, out);
    out.append("&issuer=");
    url::percent_encode(issuer, out);
    out.append("&algorithm=");
    if algo == ALGO_SHA256 { out.append("SHA256"); }
    else if algo == ALGO_SHA512 { out.append("SHA512"); }
    else { out.append("SHA1"); }
    out.append("&digits=");
    format(out, digits);
    out.append("&period=");
    format(out, period);
}
