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
    var cn: u8[>..] = [];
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

    var ca_key: u8[121] = [0; 121];
    var inter_key: u8[121] = [0; 121];
    var leaf_key: u8[121] = [0; 121];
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

    // 6. 2-level chain (leaf -> intermediate CA -> root CA) succeeds; non-CA intermediate fails.
    var inter_ca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("inter-ca", "k-sec", "root-ca", "k-sec",
                                      inter_key[56..121], ca_key[..], true, nb, na, inter_ca_der));
    var chain_leaf_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("svc.internal", "k-sec", "inter-ca", "k-sec",
                                          leaf_key[56..121], inter_key[..], false, nb, na,
                                          "svc.internal", "", chain_leaf_der));
    var chain_list: u8[>..] = [];
    append_cert_entry(chain_list, chain_leaf_der[..]);
    append_cert_entry(chain_list, inter_ca_der[..]);
    assert(tls::x509_verify_tls_cert_list(chain_list[..], ca_der[..], "svc.internal", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(chain_list[..], ca_der[..], "wrong.internal", now, pub, cn, org));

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
    var lh: u8[>..] = [];
    var port: i32 = 0;
    assert(net::local_addr(lfd, lh, port));

    // 7a. Fail-closed empty ca_cert_der on client -> MUST reject!
    var s_ok = false; var c_ok = false;
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "localhost", "", "", "")
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7b. Wrong hostname on client -> MUST reject!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "evil.example.com", ca_der[..], "", "")
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7c. Empty-certificate mTLS bypass on server -> MUST reject!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ca_der[..]),
        cli_ku(port, "localhost", ca_der[..], "", "")
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7d. Oversized (> 64 KiB) ClientHello DoS -> MUST reject with Fatal Alert!
    var dos_rejected = false;
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_oversized_hello(port)
    ) { scope =>
        s_ok = scope.join(0);
        dos_rejected = scope.join(1);
    }
    assert(!s_ok && dos_rejected);

    // 7e. Valid TLS 1.3 + RFC 8446 §4.6.3 bidirectional KeyUpdate!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "localhost", ca_der[..], "", "")
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && c_ok);

    print("ok");
}
