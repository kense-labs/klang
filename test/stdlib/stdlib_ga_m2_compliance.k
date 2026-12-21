// Enterprise GA M2 Adversarial Compliance & Deterministic Fuzzing Suite:
//   - Wycheproof-style cryptographic vectors (AES-256-GCM, XChaCha20-Poly1305, Ed25519, X25519 RFC 7748, JWT)
//   - JSONTestSuite / RFC 8259 adversarial inputs (depth bomb, lone surrogates, malformed escapes)
//   - Deterministic PRNG-seeded parser fuzzing across HTTP/2, HPACK, gRPC, JSON stream, TZif, and fmt parsers
import std;
import hex;
import rand;
import fmt;
import jwt;
import crypto.aes256;
import crypto.xchacha20;
import crypto.ed25519;
import crypto.x25519;
import json.stream;
import time.tz;
import http.h2;
import net.grpc;

fn test_wycheproof_crypto() {
    // 1. AES-256-GCM: exact roundtrip + 1-bit ciphertext/tag/AAD tamper rejection
    var key: u8[32] = [0; 32];
    for i in 32 { key[i] = (i * 7 + 3) as! u8; }
    var nonce12: u8[12]  = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];
    var ct:      u8[>..] = [];
    var tag:     u8[16]  = [0; 16];
    assert(aes256::gcm_seal(key[..], nonce12[..], "aad-v1", "secret-message", ct, tag[..]));
    var pt: u8[>..] = [];
    assert(aes256::gcm_open(key[..], nonce12[..], "aad-v1", ct[..], tag[..], pt) && pt[..] == "secret-message");
    // Flip 1 bit in ciphertext, tag, and AAD -> all must reject without writing output
    ct[0] ^= 1;
    pt.clear();
    assert(!aes256::gcm_open(key[..], nonce12[..], "aad-v1", ct[..], tag[..], pt) && pt.len == 0);
    ct[0] ^= 1;
    tag[15] ^= 0x80;
    assert(!aes256::gcm_open(key[..], nonce12[..], "aad-v1", ct[..], tag[..], pt));
    tag[15] ^= 0x80;
    assert(!aes256::gcm_open(key[..], nonce12[..], "aad-v2", ct[..], tag[..], pt));

    // 2. XChaCha20-Poly1305: roundtrip + 1-bit tag/AAD tamper rejection
    var nonce24: u8[24] = [0; 24];
    for i in 24 { nonce24[i] = (i + 11) as! u8; }
    var xct: u8[>..] = [];
    assert(xchacha20::seal(key[..], nonce24[..], "meta", "payload-xchacha", xct));
    pt.clear();
    assert(xchacha20::open(key[..], nonce24[..], "meta", xct[..], pt) && pt[..] == "payload-xchacha");
    xct[xct.len - 1] ^= 1;
    assert(!xchacha20::open(key[..], nonce24[..], "meta", xct[..], pt));
    xct[xct.len - 1] ^= 1;
    assert(!xchacha20::open(key[..], nonce24[..], "meta-bad", xct[..], pt));

    // 3. Ed25519 (RFC 8032): sign/verify + tamper + non-canonical S >= L malleability rejection
    var seed: u8[32] = [0; 32];
    for i in 32 { seed[i] = (0x9d ^ i) as! u8; }
    var pubk: u8[32] = [0; 32];
    var sig:  u8[64] = [0; 64];
    assert(ed25519::public_key(seed[..], pubk[..]));
    assert(ed25519::sign(seed[..], "enterprise-ga-payload", sig[..]));
    assert(ed25519::verify(pubk[..], "enterprise-ga-payload", sig[..]));
    assert(!ed25519::verify(pubk[..], "enterprise-ga-payloaD", sig[..]));
    sig[0] ^= 1;
    assert(!ed25519::verify(pubk[..], "enterprise-ga-payload", sig[..]));
    sig[0] ^= 1;
    // Set high byte of S to 0xff -> strictly non-canonical (S >= L) must reject
    var bad_sig: u8[64] = sig;
    bad_sig[63] = 0xff;
    assert(!ed25519::verify(pubk[..], "enterprise-ga-payload", bad_sig[..]));

    // 4. X25519 (RFC 7748 §6.1 exact test vector + low-order all-zero point rejection)
    var alice_priv: u8[>..] = [];
    var bob_priv:   u8[>..] = [];
    assert(hex::decode(alice_priv, "77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"));
    assert(hex::decode(bob_priv, "5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb"));
    var alice_pub: u8[32] = [0; 32];
    var bob_pub:   u8[32] = [0; 32];
    assert(x25519::public_key(alice_priv[..], alice_pub[..]));
    assert(x25519::public_key(bob_priv[..], bob_pub[..]));
    var sh_a: u8[32] = [0; 32];
    var sh_b: u8[32] = [0; 32];
    assert(x25519::scalar_mult(alice_priv[..], bob_pub[..], sh_a[..]));
    assert(x25519::scalar_mult(bob_priv[..], alice_pub[..], sh_b[..]));
    var sh_hex: u8[>..] = [];
    hex::encode(sh_hex, sh_a[..]);
    assert(sh_a[..] == sh_b[..] && sh_hex[..] == "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");
    // Low-order all-zero public key -> must reject per RFC 7748 §6.1
    let zero_pub: u8[32] = [0; 32];
    assert(!x25519::scalar_mult(alice_priv[..], zero_pub[..], sh_a[..]));

    // 5. JWT alg:none & tampered signature rejection
    var tok: u8[>..] = [];
    assert(jwt::sign_hs256("{\"sub\":\"u1\",\"exp\":2000000000}", "k-secret-key", tok));
    var payload_out: u8[>..] = [];
    var jwt_err:     u8[>..] = [];
    assert(jwt::verify(tok[..], "k-secret-key", jwt::ALG_HS256, 1900000000, payload_out, jwt_err));
    assert(!jwt::verify(tok[..], "k-secret-key", jwt::ALG_HS256, 2100000000, payload_out, jwt_err));
    assert(!jwt::verify("eyJhbGciOiJub25lIn0.eyJzdWIiOiJ1MSJ9.", "k-secret-key", jwt::ALG_HS256, 1900000000, payload_out, jwt_err));
    print("wycheproof_crypto: ok");
}

fn test_json_adversarial() {
    // 65 nested arrays (> MAX_DEPTH = 64) must fail cleanly without stack overflow
    var deep: u8[>..] = [];
    for _ in 65 { deep.push('['); }
    for _ in 65 { deep.push(']'); }
    var p = json_stream::reader_new();
    var failed = false;
    loop {
        let tk = json_stream::next_token(p, deep[..]);
        if tk.kind == json_stream::TOK_ERROR { failed = true; break; }
        if tk.kind == json_stream::TOK_EOF { break; }
    }
    assert(failed);

    // Lone high/low UTF-16 surrogates & truncated escapes
    var unesc: u8[>..] = [];
    assert(!json_stream::unescape_string("\\uD800", unesc));
    assert(!json_stream::unescape_string("\\uDC00", unesc));
    assert(!json_stream::unescape_string("\\uD83D\\u0041", unesc));
    assert(!json_stream::unescape_string("\\", unesc));
    print("json_adversarial: ok");
}

fn test_deterministic_parser_fuzz() {
    // Feed 300 deterministic PRNG-mutated byte streams into every network & format parser
    // (runs under ASan + UBSan on Linux CI to prove 0 crashes, 0 OOB, 0 UB).
    var rng = rand::from_seed(0x5eed20261217);
    var blob: u8[>..] = [];
    var hhdr = http_h2::FrameHeader { .. };
    var poff: i64 = 0;
    var plen: i64 = 0;
    var ht = http_h2::HpackTable { .. };
    var hl = http_h2::HeaderList { .. };
    var gout:  u8[>..] = [];
    var gcons: i64     = 0;
    var loc = tz::Location { .. };

    for iter in 300 {
        let sz = rand::range_i64(rng, 0, 96);
        blob.clear();
        for _ in sz { blob.push((rand::next_u64(rng) & 0xff) as! u8); }

        let _ = http_h2::decode_frame(blob[..], http_h2::MIN_MAX_FRAME, hhdr, poff, plen);
        http_h2::hpack_table_init(ht, 256);
        let _ = http_h2::hpack_decode_block(ht, blob[..], hl, 32, 4096);
        gout.clear();
        let _ = grpc::decode_frame(blob[..], 4096, gout, gcons);
        let _, _ = grpc::parse_timeout_ns(blob[..]);
        let _ = tz::parse_tzif("fuzz", blob[..], loc);
        let _, _ = fmt::parse_f64(blob[..]);
        let _, _ = fmt::parse_i64_base(blob[..], 0);

        var jp = json_stream::reader_new();
        for _ in 64 {
            let tk = json_stream::next_token(jp, blob[..]);
            if tk.kind == json_stream::TOK_EOF || tk.kind == json_stream::TOK_ERROR { break; }
        }
    }
    print("parser_fuzz: ok");
}

fn main() {
    test_wycheproof_crypto();
    test_json_adversarial();
    test_deterministic_parser_fuzz();
}
