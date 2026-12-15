// The K standard library: `jwt`: RFC 7519 JSON Web Tokens (HS256 / HS512).
// Security-hardened: constant-time MAC verification (`ct_eq`), rejects `alg: "none"`,
// rejects algorithm confusion via explicit allowed-algorithm check, validates `exp` / `nbf`.

namespace jwt;

import std;
import base64;
import crypto;
import json;

const ALG_HS256: i32 = 1;
const ALG_HS512: i32 = 2;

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

fn fail(err: u8[>..]&, msg: const u8[:]) -> bool {
    err.clear();
    err.append(msg);
    return false;
}

// Verify a JWT signed with `expected_alg` (`ALG_HS256` or `ALG_HS512`).
// Pass `now_unix >= 0` to enforce `exp` (`now < exp`) and `nbf` (`now >= nbf`) claims;
// pass `now_unix < 0` to skip time-claim validation.
// Appends the decoded payload JSON to `out_payload` on success.
fn verify(token: const u8[:], secret: const u8[:], expected_alg: i32, now_unix: i64,
          out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_err.clear();
    if secret.len == 0 { return fail(out_err, "empty secret"); }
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
    let want_alg = if expected_alg == ALG_HS512 { "HS512" } else { "HS256" };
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

    var sig_bytes: u8[>..] = [];
    if !base64::decode_url_strict(sig_bytes, token[d2 + 1..]) {
        return fail(out_err, "invalid signature base64url");
    }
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
