import std;
import crypto;
import tls;
import net;
import time;

async fn srv_once(lfd: i64, srv_der: const u8[:], srv_key: const u8[:], ca_der: const u8[:]) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    if !(await tls::server_handshake_async(cfd, srv_der, srv_key, ca_der, ch, cn, org, 3000)) {
        return false;
    }
    var req: u8[>..] = [];
    if !(await tls::receive_async(cfd, ch, req, 3000)) { return false; }
    if req[..] != "before-ku" { return false; }
    if !(await tls::send_async(cfd, ch, "ack-1", 3000)) { return false; }
    // Client initiates KeyUpdate(request_peer_update=true) then sends "after-ku".
    req.clear();
    if !(await tls::receive_async(cfd, ch, req, 3000)) { return false; }
    if req[..] != "after-ku" { return false; }
    if !(await tls::send_async(cfd, ch, "ack-2", 3000)) { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return true;
}

async fn cli_ku(port: i32, host: const u8[:], ca_der: const u8[:],
                cli_der: const u8[:], cli_key: const u8[:]) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, host, ca_der, ch, cli_der, cli_key, 0, 3000)) {
        return false;
    }
    if !(await tls::send_async(cfd, ch, "before-ku", 3000)) { return false; }
    var resp: u8[>..] = [];
    if !(await tls::receive_async(cfd, ch, resp, 3000)) || resp[..] != "ack-1" { return false; }
    // Trigger RFC 8446 §4.6.3 bidirectional KeyUpdate!
    if !(await tls::key_update_async(cfd, ch, true, 3000)) { return false; }
    if !(await tls::send_async(cfd, ch, "after-ku", 3000)) { return false; }
    resp.clear();
    if !(await tls::receive_async(cfd, ch, resp, 3000)) || resp[..] != "ack-2" { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return true;
}

async fn cli_oversized_hello(port: i32) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    // Forge a TLS Handshake record declaring a 1 MiB ClientHello (DoS attempt).
    let evil: u8[10] = [22, 3, 1, 0, 5, 1, 0x10, 0x00, 0x00, 0];
    let _ = await net::write_all_async(cfd, evil[..], 2000);
    // Server must immediately reject and send a Fatal Alert or close.
    var resp: u8[>..] = [];
    let n = await net::read_async(cfd, resp, 16, 2000);
    return n <= 0 || (n >= 7 && resp[0] == 21 && resp[5] == 2);
}

async fn cli_frag_alpn_hello(port: i32) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var priv: u8[32] = [7; 32];
    var pubk: u8[32] = [0; 32];
    if !crypto::x25519_public(priv[..], pubk[..]) { return false; }
    var body: u8[>..] = [];
    // version 0x0303 + 32B random + 4B session_id + ciphers(0x1303) + comp(0)
    body.push(3); body.push(3);
    for i in 32 { body.push((i + 1) as u8); }
    body.push(4); body.push(1); body.push(2); body.push(3); body.push(4);
    body.push(0); body.push(2); body.push(0x13); body.push(0x03);
    body.push(1); body.push(0);
    // extensions: supported_versions (0x002b), key_share (0x0033), ALPN (0x0010 "http/1.1")
    var exts: u8[>..] = [];
    let sv: u8[7] = [0, 0x2b, 0, 3, 2, 3, 4];
    exts.append(sv[..]);
    let ks_hdr: u8[10] = [0, 0x33, 0, 38, 0, 36, 0, 0x1d, 0, 32];
    exts.append(ks_hdr[..]);
    exts.append(pubk[..]);
    let alpn: u8[15] = [0, 0x10, 0, 11, 0, 9, 8, 'h', 't', 't', 'p', '/', '1', '.', '1'];
    exts.append(alpn[..]);
    body.push(((exts.len >> 8) & 0xff) as! u8);
    body.push((exts.len & 0xff) as! u8);
    body.append(exts[..]);
    var ch: u8[>..] = [];
    ch.push(1);
    ch.push(((body.len >> 16) & 0xff) as! u8);
    ch.push(((body.len >> 8) & 0xff) as! u8);
    ch.push((body.len & 0xff) as! u8);
    ch.append(body[..]);
    // Split ClientHello across 2 TLS records (40 bytes + remainder)
    var r1: u8[>..] = [];
    r1.push(22); r1.push(3); r1.push(1); r1.push(0); r1.push(40);
    r1.append(ch[..40]);
    let rem = ch.len - 40;
    var r2: u8[>..] = [];
    r2.push(22); r2.push(3); r2.push(1);
    r2.push(((rem >> 8) & 0xff) as! u8);
    r2.push((rem & 0xff) as! u8);
    r2.append(ch[40..]);
    if !(await net::write_all_async(cfd, r1[..], 2000)) { return false; }
    if !(await net::write_all_async(cfd, r2[..], 2000)) { return false; }
    // Read ServerHello + CCS + encrypted flight then close
    var resp: u8[>..] = [];
    let n = await net::read_async(cfd, resp, 4096, 3000);
    return n > 5 && resp[0] == 22;
}

async fn cli_corrupt_app_record(port: i32, ca_der: const u8[:], mode: i64) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, "localhost", ca_der, ch, "", "", 0, 3000)) {
        return false;
    }
    if mode == 0 {
        // Plaintext non-application record (type 22) during data phase -> ALERT_UNEXPECTED_MESSAGE
        let bad: u8[7] = [22, 3, 3, 0, 2, 1, 0];
        let _ = await net::write_all_async(cfd, bad[..], 2000);
    } else if mode == 1 {
        // Tampered ciphertext record -> ALERT_BAD_RECORD_MAC
        let bad_mac: u8[26] = [23, 3, 3, 0, 21, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21];
        let _ = await net::write_all_async(cfd, bad_mac[..], 2000);
    } else if mode == 2 {
        // Plaintext alert record (type 21) -> clean shutdown fail
        let al: u8[7] = [21, 3, 3, 0, 2, 2, 0];
        let _ = await net::write_all_async(cfd, al[..], 2000);
    } else {
        // Encrypted close_notify alert via shutdown_async -> server receive_async sees kind == 21
        await tls::shutdown_async(cfd, ch, 2000);
        return true;
    }
    var r: u8[>..] = [];
    let _ = await net::read_async(cfd, r, 64, 1000);
    return true;
}

async fn srv_bad_hs_mac(lfd: i64) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var req: u8[>..] = [];
    let _ = await net::read_async(cfd, req, 4096, 2000);
    // Reply with valid TLS 1.3 ServerHello (X25519 + 0x1301) followed by a tampered encrypted record.
    var priv: u8[32] = [9; 32];
    var pubk: u8[32] = [0; 32];
    if !crypto::x25519_public(priv[..], pubk[..]) { return false; }
    var sh: u8[>..] = [];
    sh.push(2); sh.push(0); sh.push(0); sh.push(88);
    sh.push(3); sh.push(3);
    for i in 32 { sh.push((i + 3) as u8); }
    sh.push(0); // empty session_id
    sh.push(0x13); sh.push(0x01); // AES-128-GCM
    sh.push(0); // compression
    // extensions len = 48: supported_versions (6B) + key_share (40B) + 2B len
    let exts: u8[14] = [0, 46, 0, 0x2b, 0, 2, 3, 4, 0, 0x33, 0, 36, 0, 0x1d];
    sh.append(exts[..]);
    sh.push(0); sh.push(32);
    sh.append(pubk[..]);
    // Fix handshake body len (sh.len - 4)
    let bl = sh.len - 4;
    sh[1] = ((bl >> 16) & 0xff) as! u8;
    sh[2] = ((bl >> 8) & 0xff) as! u8;
    sh[3] = (bl & 0xff) as! u8;
    var wire: u8[>..] = [];
    wire.push(22); wire.push(3); wire.push(3);
    wire.push(((sh.len >> 8) & 0xff) as! u8);
    wire.push((sh.len & 0xff) as! u8);
    wire.append(sh[..]);
    // Tampered encrypted handshake record (record type 23) -> triggers client ALERT_BAD_RECORD_MAC!
    let bad_enc: u8[26] = [23, 3, 3, 0, 21, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
    wire.append(bad_enc[..]);
    let _ = await net::write_all_async(cfd, wire[..], 2000);
    var al: u8[>..] = [];
    let _ = await net::read_async(cfd, al, 64, 1000);
    return true;
}

fn append_cert_entry(list: u8[>..]&, der: const u8[:]) {
    list.push(((der.len >> 16) & 0xff) as! u8);
    list.push(((der.len >> 8) & 0xff) as! u8);
    list.push((der.len & 0xff) as! u8);
    list.append(der);
    list.push(0);
    list.push(0);
}

fn main() {
    let now = time::now_unix();
    let nb = now - 3600;
    let na = now + 86400 * 30;

    var ca_key:    u8[121] = [0; 121];
    var inter_key: u8[121] = [0; 121];
    var leaf_key:  u8[121] = [0; 121];
    var nonca_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(inter_key[..]));
    assert(crypto::p256_keygen_sec1(leaf_key[..]));
    assert(crypto::p256_keygen_sec1(nonca_key[..]));

    var ca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("root-ca", "k-sec", "root-ca", "k-sec",
                                      ca_key[56..121], ca_key[..], true, nb, na, ca_der));

    // 1. Expired certificate (1970) MUST be rejected.
    var exp_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "root-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, 100, 1000, exp_der));
    var pub: u8[>..] = []; var cn: u8[>..] = []; var org: u8[>..] = [];
    assert(!tls::x509_verify_signed_by_ca(exp_der[..], ca_der[..], pub, cn, org));

    // 2. Future not-yet-valid certificate MUST be rejected.
    var fut_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "root-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, now + 86400, now + 86400 * 2, fut_der));
    assert(!tls::x509_verify_signed_by_ca(fut_der[..], ca_der[..], pub, cn, org));

    // 3. Non-CA cert signing a leaf MUST be rejected (BasicConstraints cA:TRUE required).
    var nonca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("end-entity", "k-sec", "root-ca", "k-sec",
                                      nonca_key[56..121], ca_key[..], false, nb, na, nonca_der));
    var forged_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "end-entity", "k-sec",
                                      leaf_key[56..121], nonca_key[..], false, nb, na, forged_der));
    assert(!tls::x509_verify_signed_by_ca(forged_der[..], nonca_der[..], pub, cn, org));

    // 4. Issuer DN mismatch (signed by CA key, wrong issuer string) MUST be rejected.
    var bad_iss_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "other-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, nb, na, bad_iss_der));
    assert(!tls::x509_verify_signed_by_ca(bad_iss_der[..], ca_der[..], pub, cn, org));

    // 5. SAN DNS wildcard (*.example.com) + SAN IPv4 (127.0.0.1) + RFC 6125 CN suppression!
    var san_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("ignored-cn.local", "k-sec", "root-ca", "k-sec",
                                          leaf_key[56..121], ca_key[..], false, nb, na,
                                          "*.example.com", "127.0.0.1", san_der));
    var san_list: u8[>..] = [];
    append_cert_entry(san_list, san_der[..]);
    assert(tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "api.example.com", now, pub, cn, org));
    assert(tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "API.EXAMPLE.COM", now, pub, cn, org));
    assert(tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "127.0.0.1", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "example.com", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "a.b.example.com", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "ignored-cn.local", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "127.0.0.2", now, pub, cn, org));

    // 6. 2-level chain (leaf -> intermediate CA with pathLen=0 -> root CA) succeeds;
    //    3-level chain violating pathLen=0, wrong intermediate issuer, wrong intermediate sig, and non-CA intermediate all fail.
    var inter_ca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("inter-ca", "k-sec", "root-ca", "k-sec",
                                         inter_key[56..121], ca_key[..], true, nb, na,
                                         "", "", inter_ca_der, 0));
    var chain_leaf_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("svc.internal", "k-sec", "inter-ca", "k-sec",
                                         leaf_key[56..121], inter_key[..], false, nb, na,
                                         "svc.internal", "", chain_leaf_der));
    var chain_list: u8[>..] = [];
    append_cert_entry(chain_list, chain_leaf_der[..]);
    append_cert_entry(chain_list, inter_ca_der[..]);
    assert(tls::x509_verify_tls_cert_list(chain_list[..], ca_der[..], "svc.internal", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(chain_list[..], ca_der[..], "wrong.internal", now, pub, cn, org));

    // 3-level chain exceeding pathLen=0 on inter-ca MUST fail.
    var sub_ca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("sub-ca", "k-sec", "inter-ca", "k-sec",
                                      nonca_key[56..121], inter_key[..], true, nb, na, sub_ca_der));
    var deep_leaf_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("svc.internal", "k-sec", "sub-ca", "k-sec",
                                         leaf_key[56..121], nonca_key[..], false, nb, na,
                                         "svc.internal", "", deep_leaf_der));
    var deep_chain: u8[>..] = [];
    append_cert_entry(deep_chain, deep_leaf_der[..]);
    append_cert_entry(deep_chain, sub_ca_der[..]);
    append_cert_entry(deep_chain, inter_ca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(deep_chain[..], ca_der[..], "svc.internal", now, pub, cn, org));

    // Intermediate issuer mismatch & intermediate signature mismatch MUST fail.
    var bad_inter_iss: u8[>..] = [];
    append_cert_entry(bad_inter_iss, bad_iss_der[..]);
    append_cert_entry(bad_inter_iss, inter_ca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(bad_inter_iss[..], ca_der[..], "localhost", now, pub, cn, org));

    var wrong_sig_leaf: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("svc.internal", "k-sec", "inter-ca", "k-sec",
                                         leaf_key[56..121], nonca_key[..], false, nb, na,
                                         "svc.internal", "", wrong_sig_leaf));
    var bad_inter_sig: u8[>..] = [];
    append_cert_entry(bad_inter_sig, wrong_sig_leaf[..]);
    append_cert_entry(bad_inter_sig, inter_ca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(bad_inter_sig[..], ca_der[..], "svc.internal", now, pub, cn, org));

    // Non-CA intermediate chain MUST fail.
    var bad_chain: u8[>..] = [];
    append_cert_entry(bad_chain, forged_der[..]);
    append_cert_entry(bad_chain, nonca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(bad_chain[..], ca_der[..], "localhost", now, pub, cn, org));

    // 7. Live TLS 1.3 security tests over loopback TCP!
    var srv_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("localhost", "k-sec", "root-ca", "k-sec",
                                          leaf_key[56..121], ca_key[..], false, nb, na,
                                          "localhost", "127.0.0.1", srv_der));

    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd >= 0);
    defer net::close(lfd);
    var lh:   u8[>..] = [];
    var port: i32     = 0;
    assert(net::local_addr(lfd, lh, port));

    // 7a. Fail-closed empty ca_cert_der on client -> MUST reject!
    var s_ok = false; var c_ok = false;
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "localhost", "", "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7b. Wrong hostname on client -> MUST reject!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "evil.example.com", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7c. Empty-certificate mTLS bypass on server -> MUST reject!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ca_der[..]),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7d. Oversized (> 64 KiB) ClientHello DoS -> MUST reject with Fatal Alert!
    var dos_rejected = false;
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_oversized_hello(port),
    ) { scope =>
        s_ok = scope.join(0);
        dos_rejected = scope.join(1);
    }
    assert(!s_ok && dos_rejected);

    // 7e. Valid TLS 1.3 + RFC 8446 §4.6.3 bidirectional KeyUpdate!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && c_ok);

    // 8. X.509 GeneralizedTime (>= 2050-01-01) creation + parsing + verification!
    let y2055: i64 = 2682288000;
    let y2060: i64 = 2840140800;
    var gen_ca:   u8[>..] = [];
    var gen_leaf: u8[>..] = [];
    assert(tls::x509_create_cert_p256("gen-ca", "k-sec", "gen-ca", "k-sec",
                                      ca_key[56..121], ca_key[..], true, y2055, y2060, gen_ca));
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "gen-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, y2055, y2060, gen_leaf));
    var gen_list: u8[>..] = [];
    append_cert_entry(gen_list, gen_leaf[..]);
    assert(tls::x509_verify_tls_cert_list(gen_list[..], gen_ca[..], "localhost", y2055 + 3600, pub, cn, org));

    // 9. Fragmented ClientHello with session_id + ALPN "http/1.1" exercises multi-record reassembly,
    //    middlebox CCS compatibility record, and ALPN EncryptedExtensions.
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_frag_alpn_hello(port),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && c_ok);

    // 10. Post-handshake record validation errors (unexpected record type, bad MAC, plaintext & encrypted alert).
    for mode in 0..4 {
        task_scope(
            srv_once(lfd, srv_der[..], leaf_key[..], ""),
            cli_corrupt_app_record(port, ca_der[..], mode),
        ) { scope =>
            s_ok = scope.join(0);
            c_ok = scope.join(1);
        }
        assert(!s_ok && c_ok);
    }

    // 11. Client handshake rejects tampered encrypted handshake record with BAD_RECORD_MAC.
    task_scope(
        srv_bad_hs_mac(lfd),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && !c_ok);

    print("ok");
}
