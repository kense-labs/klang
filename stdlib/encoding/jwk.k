// The K standard library: `encoding.jwk` — pure-K RFC 7517 JSON Web Key (JWK / JWKS)
// parser, `kid` key selector, and zero-trust OIDC JWT verification (RS256/PS256/ES256/EdDSA)
// with strict key-type / algorithm confusion defenses.

namespace jwk;

import std;
import base64;
import json;
import jwt;

const KTY_UNKNOWN:     i32 = 0;
const KTY_RSA:         i32 = 1;
const KTY_EC_P256:     i32 = 2;
const KTY_OKP_ED25519: i32 = 3;

struct JwkEntry {
    kty:     i32 = 0,
    kid_off: i64 = 0,
    kid_len: i64 = 0,
    alg_off: i64 = 0,
    alg_len: i64 = 0,
    use_off: i64 = 0,
    use_len: i64 = 0,
    n_off:   i64 = 0,
    n_len:   i64 = 0,
    e_off:   i64 = 0,
    e_len:   i64 = 0,
    pub_off: i64 = 0,
    pub_len: i64 = 0,
}

root struct JwkSet {
    pool: u8[>..]       = [],
    keys: JwkEntry[>..] = [],
}

fn jwks_clear(s: JwkSet&) {
    s.pool.clear();
    s.keys.clear();
}

fn jwks_len(s: JwkSet&) -> i64 { return s.keys.len; }
fn jwks_kty(s: JwkSet&, idx: i64) -> i32 { return s.keys[idx].kty; }

fn jwks_kid(s: JwkSet&, idx: i64) -> const u8[:] {
    let e = s.keys[idx];
    return s.pool[e.kid_off..e.kid_off + e.kid_len];
}

fn jwks_alg(s: JwkSet&, idx: i64) -> const u8[:] {
    let e = s.keys[idx];
    return s.pool[e.alg_off..e.alg_off + e.alg_len];
}

fn jwks_find_kid(s: JwkSet&, kid: const u8[:]) -> i64 {
    if kid.len == 0 { return -1; }
    for i in s.keys.len {
        if jwks_kid(s, i) == kid { return i; }
    }
    return -1;
}

fn get_str_member(obj: json::Node?, name: const u8[:]) -> const u8[:], bool {
    let m = json::member(obj, name);
    if !m { return "", false; }
    match m.val {
        Str s => { return s.s, true; },
        _ => { return "", false; },
    }
}

fn parse_jwk_obj(obj: json::Node?, out: JwkSet&) -> bool {
    if !obj { return false; }
    let kty_s, has_kty = get_str_member(obj, "kty");
    if !has_kty { return false; }
    let kid_s, _ = get_str_member(obj, "kid");
    let alg_s, _ = get_str_member(obj, "alg");
    let use_s, _ = get_str_member(obj, "use");

    var ent = JwkEntry { .. };
    var tmp_a: u8[>..] = [];
    var tmp_b: u8[>..] = [];

    if kty_s == "RSA" {
        let n_b64, ok_n = get_str_member(obj, "n");
        let e_b64, ok_e = get_str_member(obj, "e");
        if !ok_n || !ok_e { return false; }
        if !base64::decode_url_strict(tmp_a, n_b64) || tmp_a.len == 0 { return false; }
        if !base64::decode_url_strict(tmp_b, e_b64) || tmp_b.len == 0 { return false; }
        ent.kty = KTY_RSA;
        ent.n_off = out.pool.len;
        ent.n_len = tmp_a.len;
        out.pool.append(tmp_a[..]);
        ent.e_off = out.pool.len;
        ent.e_len = tmp_b.len;
        out.pool.append(tmp_b[..]);
    } else if kty_s == "EC" {
        let crv_s, ok_c = get_str_member(obj, "crv");
        let x_b64, ok_x = get_str_member(obj, "x");
        let y_b64, ok_y = get_str_member(obj, "y");
        if !ok_c || crv_s != "P-256" || !ok_x || !ok_y { return false; }
        if !base64::decode_url_strict(tmp_a, x_b64) || tmp_a.len != 32 { return false; }
        if !base64::decode_url_strict(tmp_b, y_b64) || tmp_b.len != 32 { return false; }
        ent.kty = KTY_EC_P256;
        ent.pub_off = out.pool.len;
        ent.pub_len = 65;
        out.pool.push(0x04);
        out.pool.append(tmp_a[..]);
        out.pool.append(tmp_b[..]);
    } else if kty_s == "OKP" {
        let crv_s, ok_c = get_str_member(obj, "crv");
        let x_b64, ok_x = get_str_member(obj, "x");
        if !ok_c || crv_s != "Ed25519" || !ok_x { return false; }
        if !base64::decode_url_strict(tmp_a, x_b64) || tmp_a.len != 32 { return false; }
        ent.kty = KTY_OKP_ED25519;
        ent.pub_off = out.pool.len;
        ent.pub_len = 32;
        out.pool.append(tmp_a[..]);
    } else {
        return false;
    }

    ent.kid_off = out.pool.len;
    ent.kid_len = kid_s.len;
    out.pool.append(kid_s);
    ent.alg_off = out.pool.len;
    ent.alg_len = alg_s.len;
    out.pool.append(alg_s);
    ent.use_off = out.pool.len;
    ent.use_len = use_s.len;
    out.pool.append(use_s);
    out.keys.push(ent);
    return true;
}

// Parse a single RFC 7517 JWK JSON object into `out`.
fn parse_jwk(json_src: const u8[:], out: JwkSet&) -> bool {
    jwks_clear(out);
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(json_src, nodes, dec);
    if err.len > 0 || !root { return false; }
    return parse_jwk_obj(root, out);
}

// Parse an RFC 7517 JWKS document (`{"keys": [...]}`) with a strict `max_keys` DoS cap.
fn parse_jwks(json_src: const u8[:], out: JwkSet&, max_keys: i64 = 64) -> bool {
    jwks_clear(out);
    if max_keys <= 0 { return false; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(json_src, nodes, dec);
    if err.len > 0 || !root { return false; }
    let keys_arr = json::member(root, "keys");
    if !keys_arr { return false; }
    var is_arr = false;
    match keys_arr.val {
        Arr => { is_arr = true; },
        _ => {},
    }
    if !is_arr { return false; }
    var cur: json::Node? = keys_arr.first;
    while cur {
        if out.keys.len >= max_keys { return false; }
        if !parse_jwk_obj(cur, out) { return false; }
        cur .= cur.next;
    }
    return true;
}

// Extract `alg` (required) and `kid` (optional) from the unverified JWT header.
fn extract_jwt_header(token: const u8[:], alg_out: u8[>..]&, kid_out: u8[>..]&) -> bool {
    alg_out.clear();
    kid_out.clear();
    var dot: i64 = -1;
    for i in token.len {
        if token[i] == '.' { dot = i; break; }
    }
    if dot <= 0 { return false; }
    var hdr_raw: u8[>..] = [];
    if !base64::decode_url_strict(hdr_raw, token[..dot]) { return false; }
    var nodes: json::Node[>..] = [];
    var dec:   u8[>..]         = [];
    let root, err = json::parse(hdr_raw[..], nodes, dec);
    if err.len > 0 || !root { return false; }
    let alg_s, ok_a = get_str_member(root, "alg");
    if !ok_a || alg_s.len == 0 { return false; }
    alg_out.append(alg_s);
    let kid_s, ok_k = get_str_member(root, "kid");
    if ok_k { kid_out.append(kid_s); }
    return true;
}

fn set_err(out_err: u8[>..]&, msg: const u8[:]) -> bool {
    out_err.clear();
    out_err.append(msg);
    return false;
}

// Verify an asymmetric OIDC JWT against a JWKS set by selecting the key via `kid`
// (or single-key fallback when `kid` is absent) and strictly enforcing `kty` <-> `alg`.
fn verify_jwt(set: JwkSet&, token: const u8[:], now_unix: i64,
              out_payload: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_err.clear();
    var alg: u8[>..] = [];
    var kid: u8[>..] = [];
    if !extract_jwt_header(token, alg, kid) { return set_err(out_err, "invalid jwt header"); }

    var idx: i64 = -1;
    if kid.len > 0 {
        idx = jwks_find_kid(set, kid[..]);
    } else if set.keys.len == 1 {
        idx = 0;
    }
    if idx < 0 { return set_err(out_err, "key not found"); }

    let e = set.keys[idx];
    let key_alg = jwks_alg(set, idx);
    if key_alg.len > 0 && key_alg != alg[..] {
        return set_err(out_err, "key alg mismatch");
    }

    if alg[..] == "RS256" && e.kty == KTY_RSA {
        return jwt::verify_rs256(token, set.pool[e.n_off..e.n_off + e.n_len],
                                 set.pool[e.e_off..e.e_off + e.e_len], now_unix, out_payload, out_err);
    }
    if alg[..] == "PS256" && e.kty == KTY_RSA {
        return jwt::verify_ps256(token, set.pool[e.n_off..e.n_off + e.n_len],
                                 set.pool[e.e_off..e.e_off + e.e_len], now_unix, out_payload, out_err);
    }
    if alg[..] == "ES256" && e.kty == KTY_EC_P256 {
        return jwt::verify_es256(token, set.pool[e.pub_off..e.pub_off + e.pub_len],
                                 now_unix, out_payload, out_err);
    }
    if alg[..] == "EdDSA" && e.kty == KTY_OKP_ED25519 {
        return jwt::verify_eddsa(token, set.pool[e.pub_off..e.pub_off + e.pub_len],
                                 now_unix, out_payload, out_err);
    }
    return set_err(out_err, "mismatched key type or algorithm");
}
