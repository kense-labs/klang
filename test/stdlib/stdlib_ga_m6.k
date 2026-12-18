// Enterprise GA M6 (Wave 17) E2E test suite:
// 1. encoding.jwk: RFC 7517 JWK/JWKS (RSA/EC P-256/OKP Ed25519) & zero-trust OIDC JWT verification
// 2. json.patch:   RFC 7396 JSON Merge Patch & atomic RFC 6902 JSON Patch (add/remove/replace/move/copy/test)
// 3. http.cors:    Fetch-spec CORS policy validation, preflight evaluation & header formatting

import std;
import base64;
import crypto;
import crypto.ed25519;
import encoding.jwk;
import json.patch;
import http.cors;
import jwt;

const RSA_N_B64: const u8[:] = "jZ5OHqX1ZY-TuuZ6liPgCX0K-Muoa6blMZFfYDMcJW3HHeSMPs6dbkcBCMmZvgExpB30WhOeZEQa_S8qOl2Pk9kyCVhy8AU_bShlpJ3SoJaWjFk5MlMa7SOUgLeBI2IPvUqgpBf_SKqhA8IWiSpnjPdxssxWjG6BrYtbXtQpzkYFEFs_0RpKz0JekkHpUkh2tmZnvdKH0Su8_eQwLHjgw_MzmRlvaEX4HXfCCnLGdcYMzTZ8NlshSNnIcNiQqkTV2pp1rCcy7uDE8cGAr9By80XI8er6qmgryOZ-mEI_fpHknEHBPvs_I_FYRO-Mkq4XD_OvaZifacjx_hIvW-teqw";
const RSA_E_B64: const u8[:] = "AQAB";
const TOK_RS256: const u8[:] = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6InJzYS0xIn0.eyJzdWIiOiJvaWRjX3VzZXIiLCJleHAiOjIwMDAwMDAwMDB9.HPgHepJrYUsw_FdGXkW5tjSbHNN8SamHeNrKMUwFgleu7WyLiuW4Nv-mIuXmzKQQOCs3TnyRkgK-QaqdQy3hTvSqhSdHeXQPVJ3sMSRSTxEwsz6KvjnfRw7TLpjTbxXiGC2NSEVQG-OtYDjhOvTklWVOJ1-BfVY0t7jvlVAieZnrpTLvihU9Jb6Kb65s9Gc8EmIsUTQvNfDK6K3QYFXSVdHl3OOHI_VUhiSol7RMVgRzFCGuPIxejlvUk9Lxam_h4AwDtRlbPHWS5lNbrOxg-_2FWMu8LUJNeOmL1Ywb6ZMjV90rutLHyKKZI3GSRFCLZCE83sfK8FpLRC78NMbUPg";
const TOK_PS256: const u8[:] = "eyJhbGciOiJQUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6InJzYS0xIn0.eyJzdWIiOiJvaWRjX3VzZXIiLCJleHAiOjIwMDAwMDAwMDB9.Ps-xLPhTZEj5CeEyylomk3hSfdjbzXsdPHyPwKsT4vFPsJZJIFUMIdeMaZZvCYg9IAV9l2r6Ukz2EsO6H4puXC7R1X386BN6jZu7mWJh1JJIj2Qn0IPd7Wis5vNEJ9dtWKgZHWq06FyXsnfJ1SNnn2M2fGdvQNOS9KIAMtTYKhUGWz2KQS4B6VoAZ7huuopowSvvOFHrhRe_nVL0Dtml9fyx98e3aEsHrRBX7MEDVQUbHLw4Ody6IEywDnv0oexNByXYN2JECUeFm7scSI5UzVFIgT2eRHuPqSumtZHksb_sSVzPiSpiCcov3uKlp4sZBOfTw9Q3dhs-W-S87zYe-A";

fn make_kid_es256(kid: const u8[:], payload: const u8[:], priv32: const u8[:], pub65: const u8[:], out: u8[>..]&) {
    out.clear();
    var hdr: u8[>..] = [];
    hdr.append("{\"alg\":\"ES256\",\"typ\":\"JWT\",\"kid\":\"");
    hdr.append(kid);
    hdr.append("\"}");
    base64::encode_url(out, hdr[..], false);
    out.push('.');
    base64::encode_url(out, payload, false);
    var der_sig: u8[>..] = [];
    assert(crypto::p256_sign_der(priv32, pub65, out[..], der_sig));
    var raw64: u8[64] = [0; 64];
    assert(jwt::der_ecdsa_to_raw64(der_sig[..], raw64[..]));
    out.push('.');
    base64::encode_url(out, raw64[..], false);
}

fn make_kid_eddsa(kid: const u8[:], payload: const u8[:], seed32: const u8[:], out: u8[>..]&) {
    out.clear();
    var hdr: u8[>..] = [];
    hdr.append("{\"alg\":\"EdDSA\",\"typ\":\"JWT\",\"kid\":\"");
    hdr.append(kid);
    hdr.append("\"}");
    base64::encode_url(out, hdr[..], false);
    out.push('.');
    base64::encode_url(out, payload, false);
    var sig: u8[64] = [0; 64];
    assert(ed25519::sign(seed32, out[..], sig[..]));
    out.push('.');
    base64::encode_url(out, sig[..], false);
}

fn test_jwk() {
    // Generate P-256 and Ed25519 keypairs + base64url coordinates
    let ec_priv: u8[32] = [
        0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28,
        0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f, 0x30,
        0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38,
        0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x40,
    ];
    var ec_pub: u8[65] = [0; 65];
    assert(crypto::p256_public_from_secret(ec_priv[..], ec_pub[..]));
    var ec_x: u8[>..] = [];
    var ec_y: u8[>..] = [];
    base64::encode_url(ec_x, ec_pub[1..33], false);
    base64::encode_url(ec_y, ec_pub[33..65], false);

    let ed_seed: u8[32] = [
        0x9d, 0x61, 0xb1, 0x9d, 0xef, 0xfd, 0x5a, 0x60,
        0xba, 0x84, 0x4a, 0xf4, 0x92, 0xec, 0x2c, 0xc4,
        0x44, 0x49, 0xc5, 0x69, 0x7b, 0x32, 0x69, 0x19,
        0x70, 0x3b, 0xac, 0x03, 0x1c, 0xae, 0x7f, 0x60,
    ];
    var ed_pub: u8[32] = [0; 32];
    assert(ed25519::public_key(ed_seed[..], ed_pub[..]));
    var ed_x: u8[>..] = [];
    base64::encode_url(ed_x, ed_pub[..], false);

    // Build a 3-key JWKS JSON (RSA + EC P-256 + OKP Ed25519)
    var jwks_json: u8[>..] = [];
    jwks_json.append("{\"keys\":[{\"kty\":\"RSA\",\"kid\":\"rsa-1\",\"use\":\"sig\",\"n\":\"");
    jwks_json.append(RSA_N_B64);
    jwks_json.append("\",\"e\":\"");
    jwks_json.append(RSA_E_B64);
    jwks_json.append("\"},{\"kty\":\"EC\",\"crv\":\"P-256\",\"kid\":\"ec-1\",\"alg\":\"ES256\",\"x\":\"");
    jwks_json.append(ec_x[..]);
    jwks_json.append("\",\"y\":\"");
    jwks_json.append(ec_y[..]);
    jwks_json.append("\"},{\"kty\":\"OKP\",\"crv\":\"Ed25519\",\"kid\":\"ed-1\",\"x\":\"");
    jwks_json.append(ed_x[..]);
    jwks_json.append("\"}]}");

    var set = jwk::JwkSet { .. };
    assert(jwk::parse_jwks(jwks_json[..], set, 16));
    assert(jwk::jwks_len(set) == 3);
    assert(jwk::jwks_kty(set, 0) == jwk::KTY_RSA && jwk::jwks_kid(set, 0) == "rsa-1");
    assert(jwk::jwks_kty(set, 1) == jwk::KTY_EC_P256 && jwk::jwks_alg(set, 1) == "ES256");
    assert(jwk::jwks_kty(set, 2) == jwk::KTY_OKP_ED25519);
    assert(jwk::jwks_find_kid(set, "ed-1") == 2);
    assert(jwk::jwks_find_kid(set, "missing") == -1);
    assert(jwk::jwks_find_kid(set, "") == -1);

    // Verify all 4 asymmetric algorithms through JWKS kid routing!
    var pay: u8[>..] = [];
    var err: u8[>..] = [];
    assert(jwk::verify_jwt(set, TOK_RS256, 1800000000, pay, err));
    assert(pay[..] == "{\"sub\":\"oidc_user\",\"exp\":2000000000}");
    pay.clear();
    assert(jwk::verify_jwt(set, TOK_PS256, 1800000000, pay, err));

    let claims = "{\"sub\":\"k_user\",\"exp\":2000000000}";
    var es_kid_tok: u8[>..] = [];
    make_kid_es256("ec-1", claims, ec_priv[..], ec_pub[..], es_kid_tok);
    pay.clear();
    assert(jwk::verify_jwt(set, es_kid_tok[..], 1800000000, pay, err) && pay[..] == claims);

    var ed_kid_tok: u8[>..] = [];
    make_kid_eddsa("ed-1", claims, ed_seed[..], ed_kid_tok);
    pay.clear();
    assert(jwk::verify_jwt(set, ed_kid_tok[..], 1800000000, pay, err) && pay[..] == claims);

    // Single-key fallback when JWT has no `kid` (via parse_jwk)
    var single_ec_json: u8[>..] = [];
    single_ec_json.append("{\"kty\":\"EC\",\"crv\":\"P-256\",\"x\":\"");
    single_ec_json.append(ec_x[..]);
    single_ec_json.append("\",\"y\":\"");
    single_ec_json.append(ec_y[..]);
    single_ec_json.append("\"}");
    var single_set = jwk::JwkSet { .. };
    assert(jwk::parse_jwk(single_ec_json[..], single_set));
    var nokid_es: u8[>..] = [];
    assert(jwt::sign_es256(claims, ec_priv[..], ec_pub[..], nokid_es));
    pay.clear();
    assert(jwk::verify_jwt(single_set, nokid_es[..], 1800000000, pay, err) && pay[..] == claims);

    // Security rejections:
    // 1. Multi-key JWKS with no `kid` -> key not found
    assert(!jwk::verify_jwt(set, nokid_es[..], 1800000000, pay, err));
    // 2. Unknown `kid` -> key not found
    var bad_kid_tok: u8[>..] = [];
    make_kid_eddsa("unknown-kid", claims, ed_seed[..], bad_kid_tok);
    assert(!jwk::verify_jwt(set, bad_kid_tok[..], 1800000000, pay, err));
    // 3. Key `alg` pin mismatch (ec-1 pins ES256, header claims EdDSA)
    var pin_mismatch: u8[>..] = [];
    make_kid_eddsa("ec-1", claims, ed_seed[..], pin_mismatch);
    assert(!jwk::verify_jwt(set, pin_mismatch[..], 1800000000, pay, err));
    // 4. Key-type confusion (rsa-1 has no alg pin, header claims EdDSA on RSA key!)
    var kty_confuse: u8[>..] = [];
    make_kid_eddsa("rsa-1", claims, ed_seed[..], kty_confuse);
    assert(!jwk::verify_jwt(set, kty_confuse[..], 1800000000, pay, err));
    // 5. Invalid JWT header cases
    assert(!jwk::verify_jwt(set, "nodot", 0, pay, err));
    assert(!jwk::verify_jwt(set, "!!!.a.b", 0, pay, err));
    assert(!jwk::verify_jwt(set, "e30.a.b", 0, pay, err)); // {} missing alg
    // 6. Malformed JWK / JWKS & DoS cap rejections
    assert(!jwk::parse_jwks(jwks_json[..], single_set, 0));
    assert(!jwk::parse_jwks(jwks_json[..], single_set, 2)); // max_keys exceeded
    assert(!jwk::parse_jwks("not json", single_set, 4));
    assert(!jwk::parse_jwks("{}", single_set, 4));
    assert(!jwk::parse_jwks("{\"keys\":123}", single_set, 4));
    assert(!jwk::parse_jwks("{\"keys\":[{\"kty\":\"oct\"}]}", single_set, 4));
    assert(!jwk::parse_jwk("not json", single_set));
    assert(!jwk::parse_jwk("{\"kty\":123}", single_set));
    assert(!jwk::parse_jwk("{\"kty\":\"RSA\"}", single_set));
    assert(!jwk::parse_jwk("{\"kty\":\"RSA\",\"n\":\"!!!\",\"e\":\"AQAB\"}", single_set));
    assert(!jwk::parse_jwk("{\"kty\":\"RSA\",\"n\":\"AQAB\",\"e\":\"!!!\"}", single_set));
    assert(!jwk::parse_jwk("{\"kty\":\"EC\",\"crv\":\"P-384\",\"x\":\"AA\",\"y\":\"AA\"}", single_set));
    assert(!jwk::parse_jwk("{\"kty\":\"EC\",\"crv\":\"P-256\",\"x\":\"AA\",\"y\":\"AA\"}", single_set));
    var bad_ec_y: u8[>..] = [];
    bad_ec_y.append("{\"kty\":\"EC\",\"crv\":\"P-256\",\"x\":\"");
    bad_ec_y.append(ec_x[..]);
    bad_ec_y.append("\",\"y\":\"AA\"}");
    assert(!jwk::parse_jwk(bad_ec_y[..], single_set));
    assert(!jwk::parse_jwk("{\"kty\":\"OKP\",\"crv\":\"X25519\",\"x\":\"AA\"}", single_set));
    assert(!jwk::parse_jwk("{\"kty\":\"OKP\",\"crv\":\"Ed25519\",\"x\":\"AA\"}", single_set));

    print("jwk: ok");
}

fn test_json_patch() {
    var out: u8[>..] = [];

    // 1. RFC 7396 JSON Merge Patch (nested merge, null delete, replace array/scalar, non-object target/patch)
    assert(json_patch::merge_patch(
        "{\"title\":\"Goodbye!\",\"author\":{\"givenName\":\"John\",\"familyName\":\"Doe\"},\"tags\":[\"example\",\"sample\"],\"content\":\"This will be unchanged\"}",
        "{\"title\":\"Hello!\",\"phoneNumber\":\"+01-123-456-7890\",\"author\":{\"familyName\":null},\"tags\":[\"example\"]}",
        out,
    ));
    assert(out[..] == "{\"title\":\"Hello!\",\"author\":{\"givenName\":\"John\"},\"tags\":[\"example\"],\"content\":\"This will be unchanged\",\"phoneNumber\":\"+01-123-456-7890\"}");

    // Non-object patch replaces target; object patch on non-object target creates object
    assert(json_patch::merge_patch("{\"a\":1}", "[1,true,false,null,1.5]", out));
    assert(out[..] == "[1,true,false,null,1.5]");
    assert(json_patch::merge_patch("42", "{\"x\":\"y\"}", out));
    assert(out[..] == "{\"x\":\"y\"}");

    // Merge patch errors: bad max_depth, depth overflow, bad JSON
    assert(!json_patch::merge_patch("{}", "{}", out, 0));
    assert(!json_patch::merge_patch("{}", "{\"a\":{\"b\":{\"c\":1}}}", out, 1));
    assert(!json_patch::merge_patch("{bad", "{}", out));
    assert(!json_patch::merge_patch("{}", "{bad", out));

    // 2. RFC 6902 Atomic JSON Patch: add, remove, replace, move, copy, test (objects + arrays + ~0/~1)
    let doc1 = "{\"a/b\":1,\"c~d\":[10,20],\"meta\":{\"x\":true,\"y\":2.5,\"z\":null}}";
    let p1 = "[{\"op\":\"test\",\"path\":\"/a~1b\",\"value\":1},{\"op\":\"test\",\"path\":\"/meta\",\"value\":{\"z\":null,\"y\":2.5,\"x\":true}},{\"op\":\"test\",\"path\":\"/c~0d\",\"value\":[10,20]},{\"op\":\"add\",\"path\":\"/c~0d/-\",\"value\":30},{\"op\":\"add\",\"path\":\"/c~0d/1\",\"value\":15},{\"op\":\"replace\",\"path\":\"/a~1b\",\"value\":\"ok\"},{\"op\":\"copy\",\"from\":\"/meta\",\"path\":\"/meta_copy\"},{\"op\":\"move\",\"from\":\"/c~0d/0\",\"path\":\"/moved\"},{\"op\":\"remove\",\"path\":\"/meta/z\"}]";
    assert(json_patch::apply_patch(doc1, p1, out));
    assert(out[..] == "{\"a/b\":\"ok\",\"c~d\":[15,20,30],\"meta\":{\"x\":true,\"y\":2.5},\"meta_copy\":{\"x\":true,\"y\":2.5,\"z\":null},\"moved\":10}");

    // Root add / replace / no-op self-move / nested array traversal / array replace & mid-remove & array test
    assert(json_patch::apply_patch("{\"k\":1}", "[{\"op\":\"add\",\"path\":\"\",\"value\":[{\"v\":1}]},{\"op\":\"replace\",\"path\":\"/0/v\",\"value\":2},{\"op\":\"move\",\"from\":\"/0/v\",\"path\":\"/0/v\"}]", out));
    assert(out[..] == "[{\"v\":2}]");
    assert(json_patch::apply_patch("[10,20,30]", "[{\"op\":\"test\",\"path\":\"/1\",\"value\":20},{\"op\":\"replace\",\"path\":\"/0\",\"value\":11},{\"op\":\"replace\",\"path\":\"/1\",\"value\":22},{\"op\":\"remove\",\"path\":\"/1\"}]", out));
    assert(out[..] == "[11,30]");
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"replace\",\"path\":\"/bad\",\"value\":2}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"replace\",\"path\":\"/5\",\"value\":2}]", out));
    assert(!json_patch::apply_patch("123", "[{\"op\":\"replace\",\"path\":\"/a\",\"value\":2}]", out));
    assert(json_patch::apply_patch("1", "[{\"op\":\"replace\",\"path\":\"\",\"value\":99},{\"op\":\"test\",\"path\":\"\",\"value\":99}]", out));
    assert(out[..] == "99");

    // Atomicity check: failed `test` after earlier `add` leaves `out` untouched!
    out.clear();
    out.append("SENTINEL");
    assert(!json_patch::apply_patch("{\"a\":1}", "[{\"op\":\"add\",\"path\":\"/b\",\"value\":2},{\"op\":\"test\",\"path\":\"/a\",\"value\":999}]", out));
    assert(out[..] == "SENTINEL");

    // Exhaustive RFC 6902 error & anti-DoS checks
    assert(!json_patch::apply_patch("{}", "[]", out, 0));
    assert(!json_patch::apply_patch("{bad", "[]", out));
    assert(!json_patch::apply_patch("{}", "{bad", out));
    assert(!json_patch::apply_patch("{}", "{}", out)); // patch not array
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"add\",\"path\":\"/a\",\"value\":1},{\"op\":\"add\",\"path\":\"/b\",\"value\":2}]", out, 1)); // max_ops
    assert(!json_patch::apply_patch("{}", "[{\"op\":123,\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"add\",\"path\":\"/a\"}]", out)); // missing value
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"add\",\"path\":\"bad\",\"value\":1}]", out)); // no leading /
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"add\",\"path\":\"/~2\",\"value\":1}]", out)); // bad escape
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"add\",\"path\":\"/no/parent\",\"value\":1}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"add\",\"path\":\"/bad/x\",\"value\":1}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"add\",\"path\":\"/5/x\",\"value\":1}]", out));
    assert(!json_patch::apply_patch("123", "[{\"op\":\"add\",\"path\":\"/a/b\",\"value\":1}]", out));
    assert(!json_patch::apply_patch("123", "[{\"op\":\"add\",\"path\":\"/a\",\"value\":1}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"add\",\"path\":\"/bad\",\"value\":2}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"add\",\"path\":\"/5\",\"value\":2}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"remove\",\"path\":\"/missing\"}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"remove\",\"path\":\"/bad\"}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"remove\",\"path\":\"/5\"}]", out));
    assert(!json_patch::apply_patch("123", "[{\"op\":\"remove\",\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"replace\",\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"replace\",\"path\":\"/missing\",\"value\":1}]", out));
    assert(!json_patch::apply_patch("{\"a\":{\"b\":1}}", "[{\"op\":\"move\",\"from\":\"/a\",\"path\":\"/a/b\"}]", out)); // proper prefix!
    assert(!json_patch::apply_patch("{\"a\":1}", "[{\"op\":\"move\",\"from\":\"\",\"path\":\"/a\"}]", out)); // root proper prefix!
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"move\",\"path\":\"/a\"}]", out)); // missing from
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"move\",\"from\":\"/missing\",\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"copy\",\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"copy\",\"from\":\"/missing\",\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("[1]", "[{\"op\":\"copy\",\"from\":\"/bad\",\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("123", "[{\"op\":\"copy\",\"from\":\"/a\",\"path\":\"/b\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"copy\",\"from\":\"/a/b\",\"path\":\"/c\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"test\",\"path\":\"/a\"}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"test\",\"path\":\"/missing\",\"value\":1}]", out));
    assert(!json_patch::apply_patch("{\"a\":1}", "[{\"op\":\"test\",\"path\":\"/a\",\"value\":\"1\"}]", out)); // kind mismatch
    assert(!json_patch::apply_patch("[1,2]", "[{\"op\":\"test\",\"path\":\"\",\"value\":[1,3]}]", out));
    assert(!json_patch::apply_patch("{\"a\":1}", "[{\"op\":\"test\",\"path\":\"\",\"value\":{\"a\":1,\"b\":2}}]", out));
    assert(!json_patch::apply_patch("{\"a\":1}", "[{\"op\":\"test\",\"path\":\"\",\"value\":{\"b\":1}}]", out));
    assert(!json_patch::apply_patch("{}", "[{\"op\":\"bogus\",\"path\":\"/a\"}]", out));

    print("json_patch: ok");
}

fn test_cors() {
    var p = cors::CorsPolicy { .. };
    var d = cors::CorsDecision { .. };
    var hdrs: u8[>..] = [];

    // Policy safety validation: reject wildcard `*` + credentials and negative max_age
    cors::policy_init(p, true, true, 600);
    assert(!cors::policy_validate(p));
    assert(!cors::evaluate(p, "https://app.klang.dev", "GET", "", false, d));
    cors::policy_init(p, false, false, -1);
    assert(!cors::policy_validate(p));

    // Strict allowlist + credentials + preflight policy
    cors::policy_init(p, false, true, 600);
    assert(!cors::add_origin(p, ""));
    assert(!cors::add_origin(p, "https://bad\r\n.dev"));
    assert(cors::add_origin(p, "https://app.klang.dev"));
    assert(cors::add_method(p, "GET") && cors::add_method(p, "POST"));
    assert(cors::add_header(p, "Authorization") && cors::add_header(p, "Content-Type"));
    assert(cors::add_expose_header(p, "X-Request-Id"));

    // Simple request: exact match succeeds, prefix spoof fails
    assert(cors::evaluate(p, "https://app.klang.dev", "GET", "", false, d));
    assert(d.allowed && d.vary_origin && d.allow_credentials && d.allow_origin[..] == "https://app.klang.dev");
    hdrs.clear();
    cors::format_headers(d, hdrs);
    assert(hdrs[..] == "Access-Control-Allow-Origin: https://app.klang.dev\r\nVary: Origin\r\nAccess-Control-Allow-Credentials: true\r\nAccess-Control-Expose-Headers: X-Request-Id\r\n");

    assert(!cors::evaluate(p, "https://app.klang.dev.evil.com", "GET", "", false, d));
    hdrs.clear();
    cors::format_headers(d, hdrs);
    assert(hdrs.len == 0);

    // Preflight: valid method + case-insensitive comma-separated headers
    assert(cors::evaluate(p, "https://app.klang.dev", "POST", " authorization , content-type ", true, d));
    assert(d.allowed && d.is_preflight && d.max_age_sec == 600);
    hdrs.clear();
    cors::format_headers(d, hdrs);
    assert(hdrs[..] == "Access-Control-Allow-Origin: https://app.klang.dev\r\nVary: Origin\r\nAccess-Control-Allow-Credentials: true\r\nAccess-Control-Allow-Methods: GET, POST\r\nAccess-Control-Allow-Headers: Authorization, Content-Type\r\nAccess-Control-Max-Age: 600\r\n");

    // Preflight rejections: disallowed method / disallowed header
    assert(!cors::evaluate(p, "https://app.klang.dev", "DELETE", "", true, d));
    assert(!cors::evaluate(p, "https://app.klang.dev", "POST", "X-Evil-Header", true, d));

    // Public wildcard policy (no credentials -> valid, no Vary: Origin)
    cors::policy_init(p, true, false, 0);
    assert(cors::evaluate(p, "https://anyone.example", "GET", "", false, d));
    assert(d.allowed && !d.vary_origin && d.allow_origin[..] == "*");

    print("cors: ok");
}

fn main() {
    test_jwk();
    test_json_patch();
    test_cors();
    print("stdlib_ga_m6: all ok");
}
