// The K standard library: `crypto.hkdf`: RFC 5869 HMAC-based Extract-and-Expand
// Key Derivation Function (HKDF-SHA256 and HKDF-SHA512).

namespace hkdf;

import std;
import crypto;

// RFC 5869 §2.2 HKDF-Extract using HMAC-SHA256.
fn extract_sha256(salt: const u8[:], ikm: const u8[:]) -> u8[32] {
    if salt.len == 0 {
        let zeros: u8[32] = [0; 32];
        return crypto::hmac_sha256(zeros[..], ikm);
    }
    return crypto::hmac_sha256(salt, ikm);
}

// RFC 5869 §2.3 HKDF-Expand using HMAC-SHA256. Appends `okm_len` bytes to `out`.
fn expand_sha256(prk: const u8[:], info: const u8[:], okm_len: i64, out: u8[>..]&) -> bool {
    if prk.len < 32 || okm_len < 0 || okm_len > 255 * 32 { return false; }
    if okm_len == 0 { return true; }
    let n = (okm_len + 31) / 32;
    var prev:    u8[32]  = [0; 32];
    var msg:     u8[>..] = [];
    var written: i64     = 0;
    for i in n {
        msg.resize(0);
        if i > 0 { msg.append(prev[..]); }
        if info.len > 0 { msg.append(info); }
        msg.push((i + 1) as! u8);
        prev = crypto::hmac_sha256(prk, msg[..]);
        let take = if okm_len - written < 32 { okm_len - written } else { 32 };
        out.append(prev[0..take]);
        written += take;
    }
    return true;
}

// One-shot HKDF-SHA256 (extract + expand).
fn derive_sha256(salt: const u8[:], ikm: const u8[:], info: const u8[:],
                 okm_len: i64, out: u8[>..]&) -> bool {
    let prk = extract_sha256(salt, ikm);
    return expand_sha256(prk[..], info, okm_len, out);
}

// RFC 5869 §2.2 HKDF-Extract using HMAC-SHA512.
fn extract_sha512(salt: const u8[:], ikm: const u8[:]) -> u8[64] {
    if salt.len == 0 {
        let zeros: u8[64] = [0; 64];
        return crypto::hmac_sha512(zeros[..], ikm);
    }
    return crypto::hmac_sha512(salt, ikm);
}

// RFC 5869 §2.3 HKDF-Expand using HMAC-SHA512. Appends `okm_len` bytes to `out`.
fn expand_sha512(prk: const u8[:], info: const u8[:], okm_len: i64, out: u8[>..]&) -> bool {
    if prk.len < 64 || okm_len < 0 || okm_len > 255 * 64 { return false; }
    if okm_len == 0 { return true; }
    let n = (okm_len + 63) / 64;
    var prev:    u8[64]  = [0; 64];
    var msg:     u8[>..] = [];
    var written: i64     = 0;
    for i in n {
        msg.resize(0);
        if i > 0 { msg.append(prev[..]); }
        if info.len > 0 { msg.append(info); }
        msg.push((i + 1) as! u8);
        prev = crypto::hmac_sha512(prk, msg[..]);
        let take = if okm_len - written < 64 { okm_len - written } else { 64 };
        out.append(prev[0..take]);
        written += take;
    }
    return true;
}

// One-shot HKDF-SHA512 (extract + expand).
fn derive_sha512(salt: const u8[:], ikm: const u8[:], info: const u8[:],
                 okm_len: i64, out: u8[>..]&) -> bool {
    let prk = extract_sha512(salt, ikm);
    return expand_sha512(prk[..], info, okm_len, out);
}
