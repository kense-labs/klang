// The K standard library: `jwt`: RFC 7519 / RFC 7518 JSON Web Tokens
// Supports symmetric (HS256 / HS512) and asymmetric OIDC/JWS algorithms (RS256 / PS256 / ES256 / EdDSA).
// Security-hardened: constant-time MAC verification (`ct_eq`), rejects `alg: "none"`,
// prevents algorithm confusion via explicit algorithm checks, and validates `exp` / `nbf`.

namespace jwt;

import std;
import base64;
import crypto;
import crypto.rsa;
import crypto.ed25519;
import json;

const ALG_HS256: i32 = 1;
const ALG_HS512: i32 = 2;
const ALG_RS256: i32 = 3;
const ALG_PS256: i32 = 4;
const ALG_ES256: i32 = 5;
const ALG_EDDSA: i32 = 6;

fn sign_impl(alg: i32, payload_json: const u8[:], secret: const u8[:], out: u8[>..]&) -> bool {
    if secret.len == 0 { return false; }
    let hdr = if alg == ALG_HS512 {
        "{\"alg\":\"HS512\",\"typ\":\"JWT\"}"
    } else {
        "{\"alg\":\"HS256\",\"typ\":\"JWT\"}"
    };
    let start = out.len;
    base64::encode_url(out, hdr, false);
    out.push('.');
    base64::encode_url(out, payload_json, false);
    let signing_input = out[start..];
    if alg == ALG_HS512 {
        var mac = crypto::hmac_sha512(secret, signing_input);
        out.push('.');
        base64::encode_url(out, mac[..], false);
        secure_zero(mac[..]);
    } else {
        var mac = crypto::hmac_sha256(secret, signing_input);
        out.push('.');
        base64::encode_url(out, mac[..], false);
        secure_zero(mac[..]);
    }
    return true;
}

fn sign_hs256(payload_json: const u8[:], secret: const u8[:], out: u8[>..]&) -> bool {
    return sign_impl(ALG_HS256, payload_json, secret, out);
}

fn sign_hs512(payload_json: const u8[:], secret: const u8[:], out: u8[>..]&) -> bool {
    return sign_impl(ALG_HS512, payload_json, secret, out);
}

// Convert DER ECDSA `(r, s)` sequence produced by `crypto::p256_sign_der` to RFC 7518 64-byte `R || S`.
fn der_ecdsa_to_raw64(der: const u8[:], out64: u8[:]) -> bool {
    if der.len < 8 || der[0] != 0x30 { return false; }
    var pos: i64 = 2;
    for part in 2 {
        if pos + 2 > der.len || der[pos] != 0x02 { return false; }
        let ilen: i64 = der[pos + 1];
        pos += 2;
        if pos + ilen > der.len { return false; }
        var src = der[pos..pos + ilen];
        pos += ilen;
        if src.len == 33 && src[0] == 0 { src = src[1..]; }
        if src.len > 32 { return false; }
        let base = part * 32;
        for i in 32 { out64[base + i] = 0; }
        let pad_len = 32 - src.len;
        for i in src.len { out64[base + pad_len + i] = src[i]; }
    }
    return pos == der.len;
}

// Sign a JWT with RFC 6979 deterministic ECDSA P-256 (`ES256`, 64-byte raw `R || S` JWS signature).
fn sign_es256(payload_json: const u8[:], priv32: const u8[:], pub65: const u8[:], out: u8[>..]&) -> bool {
    let start = out.len;
    base64::encode_url(out, "{\"alg\":\"ES256\",\"typ\":\"JWT\"}", false);
    out.push('.');
    base64::encode_url(out, payload_json, false);
    var der_sig: u8[>..] = [];
    if !crypto::p256_sign_der(priv32, pub65, out[start..], der_sig) {
        out.resize(start);
        return false;
    }
    var raw64: u8[64] = [0; 64];
    let _ = der_ecdsa_to_raw64(der_sig[..], raw64[..]);
    out.push('.');
    base64::encode_url(out, raw64[..], false);
    return true;
}

// Sign a JWT with RFC 8032 Ed25519 (`EdDSA`).
fn sign_eddsa(payload_json: const u8[:], seed32: const u8[:], out: u8[>..]&) -> bool {
    let start = out.len;
    base64::encode_url(out, "{\"alg\":\"EdDSA\",\"typ\":\"JWT\"}", false);
    out.push('.');
    base64::encode_url(out, payload_json, false);
    var sig: u8[64] = [0; 64];
    if !ed25519::sign(seed32, out[start..], sig[..]) {
        out.resize(start);
        return false;
    }
    out.push('.');
    base64::encode_url(out, sig[..], false);
    return true;
}

fn fail(err: u8[>..]&, msg: const u8[:]) -> bool {
    err.clear();
    err.append(msg);
    return false;
}

fn parse_jwt_envelope(token: const u8[:], want_alg: const u8[:],
                      d1_out: i64&, d2_out: i64&, sig_out: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_err.clear();
    var d1: i64 = -1;
    var d2: i64 = -1;
    for i in token.len {
        if token[i] == '.' {
            if d1 < 0 { d1 = i; }
            else if d2 < 0 { d2 = i; }
            else { return fail(out_err, "too many segments"); }
        }
    }
    if d1 <= 0 || d2 <= d1 + 1 || d2 + 1 >= token.len {
        return fail(out_err, "malformed token");
    }

    var hdr_raw: u8[>..] = [];
    if !base64::decode_url_strict(hdr_raw, token[..d1]) {
        return fail(out_err, "invalid header base64url");
    }
    var hdr_nodes: json::Node[>..] = [];
    var hdr_dec:   u8[>..]         = [];
    let hdr_root, hdr_err = json::parse(hdr_raw[..], hdr_nodes, hdr_dec);
    if hdr_err.len > 0 || !hdr_root { return fail(out_err, "invalid header json"); }
    let alg_node = json::member(hdr_root, "alg");
    var alg_ok = false;
    if alg_node {
        match alg_node.val {
            Str s => { alg_ok = s.s == want_alg; },
            _ => {},
        }
    }
    if !alg_ok { return fail(out_err, "algorithm mismatch"); }

    sig_out.clear();
    if !base64::decode_url_strict(sig_out, token[d2 + 1..]) {
        return fail(out_err, "invalid signature base64url");
    }
    d1_out = d1;
    d2_out = d2;
    return true;
}

fn verify_jwt_payload(token: const u8[:], d1: i64, d2: i64, now_unix: i64,
                      out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    var pay_raw: u8[>..] = [];
    if !base64::decode_url_strict(pay_raw, token[d1 + 1..d2]) {
        return fail(out_err, "invalid payload base64url");
    }
    var pay_nodes: json::Node[>..] = [];
    var pay_dec:   u8[>..]         = [];
    let pay_root, pay_err = json::parse(pay_raw[..], pay_nodes, pay_dec);
    if pay_err.len > 0 || !pay_root { return fail(out_err, "invalid payload json"); }
    if now_unix >= 0 {
        let exp_t, has_exp = json::as_i64(json::member(pay_root, "exp"));
        if has_exp && now_unix >= exp_t { return fail(out_err, "token expired"); }
        let nbf_t, has_nbf = json::as_i64(json::member(pay_root, "nbf"));
        if has_nbf && now_unix < nbf_t { return fail(out_err, "token not yet valid"); }
    }
    out_payload.append(pay_raw[..]);
    return true;
}

// Verify a JWT signed with `expected_alg` (`ALG_HS256` or `ALG_HS512`).
// Pass `now_unix >= 0` to enforce `exp` (`now < exp`) and `nbf` (`now >= nbf`) claims;
// pass `now_unix < 0` to skip time-claim validation.
fn verify(token: const u8[:], secret: const u8[:], expected_alg: i32, now_unix: i64,
          out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_err.clear();
    if secret.len == 0 { return fail(out_err, "empty secret"); }
    let want_alg = if expected_alg == ALG_HS512 { "HS512" } else { "HS256" };
    var d1:        i64     = 0;
    var d2:        i64     = 0;
    var sig_bytes: u8[>..] = [];
    if !parse_jwt_envelope(token, want_alg, d1, d2, sig_bytes, out_err) { return false; }

    let signing_input = token[..d2];
    var mac_ok = false;
    if expected_alg == ALG_HS512 {
        var mac = crypto::hmac_sha512(secret, signing_input);
        mac_ok = ct_eq(mac[..], sig_bytes[..]);
        secure_zero(mac[..]);
    } else {
        var mac = crypto::hmac_sha256(secret, signing_input);
        mac_ok = ct_eq(mac[..], sig_bytes[..]);
        secure_zero(mac[..]);
    }
    if !mac_ok { return fail(out_err, "invalid signature"); }
    return verify_jwt_payload(token, d1, d2, now_unix, out_payload, out_err);
}

// Verify an `RS256` (RSASSA-PKCS1-v1_5 SHA-256) JWT using RSA public modulus `rsa_n` & exponent `rsa_e`.
fn verify_rs256(token: const u8[:], rsa_n: const u8[:], rsa_e: const u8[:], now_unix: i64,
                out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    var d1:        i64     = 0;
    var d2:        i64     = 0;
    var sig_bytes: u8[>..] = [];
    if !parse_jwt_envelope(token, "RS256", d1, d2, sig_bytes, out_err) { return false; }
    if !rsa::verify_pkcs1_v15_sha256(rsa_n, rsa_e, token[..d2], sig_bytes[..]) {
        return fail(out_err, "invalid signature");
    }
    return verify_jwt_payload(token, d1, d2, now_unix, out_payload, out_err);
}

// Verify a `PS256` (RSASSA-PSS SHA-256, salt_len=32) JWT using RSA public modulus `rsa_n` & exponent `rsa_e`.
fn verify_ps256(token: const u8[:], rsa_n: const u8[:], rsa_e: const u8[:], now_unix: i64,
                out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    var d1:        i64     = 0;
    var d2:        i64     = 0;
    var sig_bytes: u8[>..] = [];
    if !parse_jwt_envelope(token, "PS256", d1, d2, sig_bytes, out_err) { return false; }
    if !rsa::verify_pss_sha256(rsa_n, rsa_e, token[..d2], sig_bytes[..], 32) {
        return fail(out_err, "invalid signature");
    }
    return verify_jwt_payload(token, d1, d2, now_unix, out_payload, out_err);
}

// Verify an `ES256` (ECDSA P-256 SHA-256, 64-byte raw `R || S`) JWT using 65-byte SEC1 public key `pub65`.
fn verify_es256(token: const u8[:], pub65: const u8[:], now_unix: i64,
                out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    var d1:        i64     = 0;
    var d2:        i64     = 0;
    var sig_bytes: u8[>..] = [];
    if !parse_jwt_envelope(token, "ES256", d1, d2, sig_bytes, out_err) { return false; }
    if !crypto::p256_verify_raw(pub65, token[..d2], sig_bytes[..]) {
        return fail(out_err, "invalid signature");
    }
    return verify_jwt_payload(token, d1, d2, now_unix, out_payload, out_err);
}

// Verify an `EdDSA` (Ed25519) JWT using 32-byte Ed25519 public key `pub32`.
fn verify_eddsa(token: const u8[:], pub32: const u8[:], now_unix: i64,
                out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    var d1:        i64     = 0;
    var d2:        i64     = 0;
    var sig_bytes: u8[>..] = [];
    if !parse_jwt_envelope(token, "EdDSA", d1, d2, sig_bytes, out_err) { return false; }
    if !ed25519::verify(pub32, token[..d2], sig_bytes[..]) {
        return fail(out_err, "invalid signature");
    }
    return verify_jwt_payload(token, d1, d2, now_unix, out_payload, out_err);
}
