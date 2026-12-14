// v0.8.0 pure-K stdlib security, protocol, and correctness regression & coverage test.
import std;
import dictionary;
import base64;
import json;
import regex;
import crypto;
import tls;
import os;
import net;
import time;

fn test_hash_seeded_and_dict() {
    // Exercise all length branches of std::hash_seeded (0, 1..3, 4..8, 9..24, >24, >40)
    let s1: u64 = 0x123456789abcdef1;
    let s2: u64 = 0xfedcba9876543211;
    assert(hash_seeded("", s1) != hash_seeded("", s2));
    assert(hash_seeded("a", s1) != hash_seeded("a", s2));
    assert(hash_seeded("abc", s1) != hash_seeded("abc", s2));
    assert(hash_seeded("abcd", s1) != hash_seeded("abcd", s2));
    assert(hash_seeded("abcdefgh", s1) != hash_seeded("abcdefgh", s2));
    assert(hash_seeded("0123456789abcdef01", s1) != hash_seeded("0123456789abcdef01", s2));
    let long_s = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    assert(hash_seeded(long_s, s1) != hash_seeded(long_s, s2));

    // Per-table randomized seed in dictionary<u8[:], ...>, dictionary<const u8[:], ...>, dictionary<i64, ...>
    var d1 = dictionary<const u8[:], i64> {};
    var d2 = dictionary<const u8[:], i64> {};
    d1.insert("alpha", 1);
    d2.insert("alpha", 1);
    assert(d1.seed != 0 && d2.seed != 0);
    block { let g = d1.get("alpha"); assert(g != null && g == 1); }
    d1.clear();
    block { assert(d1.count == 0 && d1.get("alpha") == null); }

    var buf: u8[>..] = "mutable-key";
    var dm = dictionary<u8[:], i64> {};
    dm.insert(buf[..], 77);
    block { let g = dm.get(buf[..]); assert(g != null && g == 77); }

    var di = dictionary<i64, i64> {};
    di.insert(42, 100);
    block { let g = di.get(42); assert(g != null && g == 100); }
}

fn test_base64_strict() {
    var out: u8[>..] = [];
    // Valid canonical standard base64
    assert(base64::decode_strict(out, "Zg==") && out[..] == "f");
    out.clear();
    assert(base64::decode_strict(out, "Zm8=") && out[..] == "fo");
    out.clear();
    assert(base64::decode_strict(out, "Zm9v") && out[..] == "foo");
    out.clear();
    // Non-canonical trailing bits MUST be rejected
    assert(!base64::decode_strict(out, "Zh=="));
    assert(!base64::decode_strict(out, "Zm9="));

    // Valid canonical URL-safe base64 (padded and unpadded)
    out.clear();
    assert(base64::decode_url_strict(out, "Zg") && out[..] == "f");
    out.clear();
    assert(base64::decode_url_strict(out, "Zg==") && out[..] == "f");
    out.clear();
    assert(base64::decode_url_strict(out, "Zm8") && out[..] == "fo");
    out.clear();
    assert(base64::decode_url_strict(out, "Zm8=") && out[..] == "fo");
    out.clear();
    assert(!base64::decode_url_strict(out, "Zh"));
    assert(!base64::decode_url_strict(out, "Zh=="));
    assert(!base64::decode_url_strict(out, "Zm9"));
    assert(!base64::decode_url_strict(out, "Zm9="));
    assert(!base64::decode_url_strict(out, "Zg="));
}

fn test_json_depth_limit() {
    var deep: u8[>..] = [];
    for _ in 65600 { deep.push('['); }
    for _ in 65600 { deep.push(']'); }
    var doc: json::Node[>..] = [];
    var dec: u8[>..] = [];
    let root, err = json::parse(deep[..], doc, dec);
    assert(root == null && err.len > 0);
}

fn test_regex_pike_fallback() {
    // Pattern with >400 instructions matching 180 KB so prog.len * width / 64 > MAX_BACKTRACK_WORDS (1048576).
    var pat: u8[>..] = "start:";
    for _ in 200 { pat.append("a?"); }
    pat.append("(b+)(c+)(d+)?");
    var err: u8[>..] = [];
    var re = regex::compile(pat[..], err);
    assert(err.len == 0);

    var text: u8[>..] = [];
    text.append("start:");
    let blen = 180000;
    let bstart = text.len;
    text.resize(bstart + blen, 'b');
    text.append("ccc");

    var matched = false;
    var g1_len: i64 = 0;
    var g2_eq = false;
    var g3_empty = false;
    regex::each_captures(re, text[..]) { caps =>
        matched = true;
        g1_len = regex::group(caps, 1).len;
        g2_eq = regex::group(caps, 2) == "ccc";
        g3_empty = regex::group(caps, 3).len == 0;
    };
    assert(matched && g1_len == blen && g2_eq && g3_empty);
}

fn test_crypto_compressed_pubkey() {
    var sec1: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(sec1[..]));
    let priv = sec1[7..39];
    let pub65 = sec1[56..121];
    let msg = "compressed-sec1-verify-test";
    var sig: u8[>..] = [];
    assert(crypto::p256_sign_der(priv, pub65, msg, sig));

    // Compress 65-byte pubkey (0x04 || X || Y) into 33-byte SEC1 (0x02/0x03 || X)
    var comp: u8[33] = [0; 33];
    comp[0] = if (pub65[64] & 1) == 0 { 2 } else { 3 };
    for i in 32 { comp[1 + i] = pub65[1 + i]; }
    assert(crypto::p256_verify_der(comp[..], msg, sig[..]));

    // Flip parity bit -> wrong Y -> signature MUST fail
    var bad_comp = comp;
    bad_comp[0] = if comp[0] == 2 { 3 } else { 2 };
    assert(!crypto::p256_verify_der(bad_comp[..], msg, sig[..]));

    // x >= p (all 0xff) -> rejected
    var oob_comp: u8[33] = [0xff; 33];
    oob_comp[0] = 2;
    assert(!crypto::p256_verify_der(oob_comp[..], msg, sig[..]));

    // Non-quadratic-residue x (x = 5 has no sqrt(x^3 - 3x + b) mod p on P-256)
    var nqr: u8[33] = [0; 33];
    nqr[0] = 2;
    nqr[32] = 5;
    assert(!crypto::p256_verify_der(nqr[..], msg, sig[..]));
}

async fn srv_eof_task(l: i64, sc: const u8[:], sk: const u8[:]) -> bool {
    let c = await net::accept_async(l, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    var ch = tls::Channel { .. };
    var cn: u8[>..] = []; var org: u8[>..] = [];
    if !(await tls::server_handshake_async(c, sc, sk, "", ch, cn, org, 5000)) { return false; }
    if !(await tls::send_async(c, ch, "hi", 3000)) { return false; }
    await tls::shutdown_async(c, ch, 2000);
    return true;
}

async fn cli_eof_task(p: i32, cab: const u8[:]) -> bool {
    let c = await net::connect_tcp_async("127.0.0.1", p, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(c, "localhost", cab, ch, "", "", tls::CIPHER_AES_128_GCM_SHA256, 5000)) {
        return false;
    }
    var buf: u8[>..] = [];
    if !(await tls::receive_async(c, ch, buf, 3000)) || buf[..] != "hi" { return false; }
    buf.clear();
    // Next read receives authenticated close_notify -> returns false with ch.eof == true!
    if await tls::receive_async(c, ch, buf, 3000) { return false; }
    return ch.eof;
}

async fn srv_seq_task(l: i64, sc: const u8[:], sk: const u8[:]) -> bool {
    let c = await net::accept_async(l, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    var ch = tls::Channel { .. };
    var cn: u8[>..] = []; var org: u8[>..] = [];
    if !(await tls::server_handshake_async(c, sc, sk, "", ch, cn, org, 5000)) { return false; }
    let _ = await tls::send_async(c, ch, "boom", 3000);
    return true;
}

async fn cli_seq_task(p: i32, cab: const u8[:]) -> bool {
    let c = await net::connect_tcp_async("127.0.0.1", p, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(c, "localhost", cab, ch, "", "", tls::CIPHER_AES_128_GCM_SHA256, 5000)) {
        return false;
    }
    // Fast-forward rx.seq to AES-128-GCM 2^24 limit -> receive_async MUST reject!
    ch.rx.seq = 16777216;
    var buf: u8[>..] = [];
    let got = await tls::receive_async(c, ch, buf, 3000);
    return !got && !ch.eof;
}

async fn srv_slowloris(l: i64) -> bool {
    let c = await net::accept_async(l, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    // Send header bytes slowly (1 byte per 35 ms -> 5 bytes = 175 ms > 80 ms deadline)
    let hdr: u8[8] = [23, 3, 3, 0, 3, 1, 2, 3];
    for i in 8 {
        let _ = await net::write_all_async(c, hdr[i..i + 1], 1000);
        await delay_ms(35);
    }
    return true;
}

async fn cli_slowloris(p: i32) -> bool {
    let c = await net::connect_tcp_async("127.0.0.1", p, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    var wire: u8[>..] = [];
    let ok = await tls::receive_record_async(c, wire, 80);
    return !ok;
}

async fn srv_bad_ee(l: i64) -> bool {
    let c = await net::accept_async(l, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    var rec: u8[>..] = [];
    if !(await tls::receive_record_async(c, rec, 3000)) || rec[0] != 22 { return false; }
    var sid: u8[>..] = [];
    var peer_pub: u8[32] = [0; 32];
    var cipher: u16 = 0;
    var want_h11 = false;
    if !tls::parse_client_hello(rec[5..], sid, peer_pub[..], cipher, want_h11) { return false; }
    var ent: u8[64] = [0x22; 64];
    var srv_pub: u8[32] = [0; 32];
    var shared: u8[32] = [0; 32];
    let _ = crypto::x25519_public(ent[32..], srv_pub[..]);
    let _ = crypto::x25519(ent[32..], peer_pub[..], shared[..]);
    var sh_body: u8[>..] = [];
    tls::put16(sh_body, 0x0303);
    sh_body.append(ent[..32]);
    sh_body.push(sid.len as! u8);
    sh_body.append(sid[..]);
    tls::put16(sh_body, cipher);
    sh_body.push(0);
    tls::put16(sh_body, 46);
    tls::put16(sh_body, 0x002b); tls::put16(sh_body, 2); tls::put16(sh_body, 0x0304);
    tls::put16(sh_body, 0x0033); tls::put16(sh_body, 36); tls::put16(sh_body, 0x001d); tls::put16(sh_body, 32);
    sh_body.append(srv_pub[..]);
    var sh: u8[>..] = [];
    sh.push(2);
    tls::put24(sh, sh_body.len);
    sh.append(sh_body[..]);
    var wire: u8[>..] = [];
    wire.push(22); tls::put16(wire, 0x0303); tls::put16(wire, sh.len);
    wire.append(sh[..]);
    var tr: u8[>..] = [];
    tr.append(rec[5..]);
    tr.append(sh[..]);
    let zeros: u8[32] = [0; 32];
    let empty_h = crypto::sha256("");
    let early = crypto::hmac_sha256(zeros[..], zeros[..]);
    let salt = crypto::hkdf_expand_label(early[..], "derived", empty_h[..], 32);
    let hand = crypto::hmac_sha256(salt[..], shared[..]);
    let hh = crypto::sha256(tr[..]);
    let s_hs = crypto::hkdf_expand_label(hand[..], "s hs traffic", hh[..], 32);
    var hs_tx = tls::Session { .. };
    tls::install_session(hs_tx, s_hs[..], cipher);
    // Send malformed EncryptedExtensions (declares ext_len=9 inside 2-byte body) -> hits client line 1805!
    let bad_ee: u8[6] = [8, 0, 0, 2, 0, 9];
    let _ = tls::protect_record(hs_tx, 22, bad_ee[..], wire);
    let _ = await net::write_all_async(c, wire[..], 2000);
    return true;
}

async fn cli_expect_fail(p: i32, cab: const u8[:]) -> bool {
    let c = await net::connect_tcp_async("127.0.0.1", p, 5000);
    if c <= 0 { return false; }
    defer net::close(c);
    var ch = tls::Channel { .. };
    return !(await tls::client_handshake_async(c, "localhost", cab, ch, "", "", 0, 3000));
}

async fn test_tls_v080_hardening() {
    // 1. Verify Channel.eof distinguishes authenticated close_notify from truncation/error
    var ca_key:  u8[121] = [0; 121]; var ca_cert:  u8[>..] = [];
    var ca2_key: u8[121] = [0; 121]; var ca2_cert: u8[>..] = [];
    var srv_key: u8[121] = [0; 121]; var srv_cert: u8[>..] = [];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(ca2_key[..]));
    assert(crypto::p256_keygen_sec1(srv_key[..]));
    let now = time::now_unix();
    assert(tls::x509_create_cert_p256("V080-CA-1", "Klang", "V080-CA-1", "Klang",
                                      ca_key[56..121], ca_key[..], true, now - 3600, now + 86400, ca_cert));
    assert(tls::x509_create_cert_p256("V080-CA-2", "Klang", "V080-CA-2", "Klang",
                                      ca2_key[56..121], ca2_key[..], true, now - 3600, now + 86400, ca2_cert));
    assert(tls::x509_create_cert_p256_san("localhost", "Klang", "V080-CA-2", "Klang",
                                          srv_key[56..121], ca2_key[..], false, now - 3600, now + 86400,
                                          "localhost", "127.0.0.1", srv_cert));

    // Multi-CA trust bundle: ca1 || ca2 (server cert is signed by ca2!)
    var ca_bundle: u8[>..] = [];
    ca_bundle.append(ca_cert[..]);
    ca_bundle.append(ca2_cert[..]);

    // Server cert chain: srv_cert || ca2_cert (concatenated DER chain!)
    var srv_chain: u8[>..] = [];
    srv_chain.append(srv_cert[..]);
    srv_chain.append(ca2_cert[..]);

    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd > 0);
    defer net::close(lfd);
    let port = net::local_port(lfd);

    var ok_s = false;
    var ok_c = false;
    task_scope(srv_eof_task(lfd, srv_chain[..], srv_key[..]), cli_eof_task(port, ca_bundle[..])) { scope =>
        ok_s = scope.join(0);
        ok_c = scope.join(1);
    }
    assert(ok_s && ok_c);

    // 2. Verify AES-128-GCM 2^24 limit enforced in receive & receive_async!
    var ok_seq = false;
    task_scope(srv_seq_task(lfd, srv_cert[..], srv_key[..]), cli_seq_task(port, ca2_cert[..])) { scope =>
        let _ = scope.join(0);
        ok_seq = scope.join(1);
    }
    assert(ok_seq);

    // 3. Verify validate_encrypted_extensions rejects malformed EE & accepts valid EE
    let good_ee: u8[6] = [8, 0, 0, 2, 0, 0];
    let good_ee_ext: u8[10] = [8, 0, 0, 6, 0, 4, 0, 16, 0, 0];
    let bad_ee_short: u8[4] = [8, 0, 0, 0];
    let bad_ee_len: u8[6] = [8, 0, 0, 2, 0, 5];
    let bad_ee_trunc: u8[8] = [8, 0, 0, 4, 0, 2, 0, 16];
    let bad_ee_over: u8[10] = [8, 0, 0, 6, 0, 4, 0, 16, 0, 9];
    assert(tls::validate_encrypted_extensions(good_ee[..]));
    assert(tls::validate_encrypted_extensions(good_ee_ext[..]));
    assert(!tls::validate_encrypted_extensions(bad_ee_short[..]));
    assert(!tls::validate_encrypted_extensions(bad_ee_len[..]));
    assert(!tls::validate_encrypted_extensions(bad_ee_trunc[..]));
    assert(!tls::validate_encrypted_extensions(bad_ee_over[..]));

    // 4. Verify append_certificate_msg rejects invalid/empty DER
    var cm: u8[>..] = [];
    assert(!tls::append_certificate_msg(cm, "", ""));
    let bad_der: u8[4] = [1, 2, 3, 4];
    assert(!tls::append_certificate_msg(cm, "", bad_der[..]));

    // 5. Verify Slowloris monotonic deadline: trickle 1 byte every 35 ms with 80 ms record timeout -> MUST time out!
    var ok_slow = false;
    task_scope(srv_slowloris(lfd), cli_slowloris(port)) { scope =>
        let _ = scope.join(0);
        ok_slow = scope.join(1);
    }
    assert(ok_slow);

    // 5b. Malformed EncryptedExtensions from peer rejected during handshake
    var ok_ee = false;
    task_scope(srv_bad_ee(lfd), cli_expect_fail(port, ca2_cert[..])) { scope =>
        let _ = scope.join(0);
        ok_ee = scope.join(1);
    }
    assert(ok_ee);

    // 6. Verify os::last_error() and net::last_error()
    var dummy: u8[>..] = [];
    assert(!os::read_file("/nonexistent_v080_path_xyz_12345", dummy));
    let _ = os::last_error();
    let _ = last_error();
    let _ = net::last_error();
}

fn main() {
    test_hash_seeded_and_dict();
    test_base64_strict();
    test_json_depth_limit();
    test_regex_pike_fallback();
    test_crypto_compressed_pubkey();
    task_scope(test_tls_v080_hardening()) { scope => scope.join(0); }
    print("stdlib_v080_hardening ok");
}
