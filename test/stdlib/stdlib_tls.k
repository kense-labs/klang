import std;
import crypto;
import tls;
import net;
import time;

async fn tls_server_once(lfd: i64, srv_der: const u8[:], srv_key: const u8[:],
                         ca_der: const u8[:], want_cipher: u16,
                         want_cn: const u8[:], want_org: const u8[:]) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd <= 0 { return false; }
    defer net::close(cfd);

    var ch = tls::Channel { .. };
    var cn: u8[>..] = [];
    var org: u8[>..] = [];
    if !(await tls::server_handshake_async(cfd, srv_der, srv_key, ca_der, ch, cn, org, 5000)) {
        return false;
    }
    if ch.cipher != want_cipher { return false; }
    if cn[..] != want_cn || org[..] != want_org { return false; }

    var req: u8[>..] = [];
    if !(await tls::receive_async(cfd, ch, req, 5000)) { return false; }
    if req[..] != "ping-over-tls13" { return false; }
    if !(await tls::send_async(cfd, ch, "pong-over-tls13", 5000)) { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return true;
}

async fn tls_client_once(port: i32, ca_der: const u8[:], cli_der: const u8[:], cli_key: const u8[:],
                         cipher: u16) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd <= 0 { return false; }
    defer net::close(cfd);

    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, "localhost", ca_der, ch, cli_der, cli_key, cipher, 5000)) {
        return false;
    }
    if ch.cipher != cipher { return false; }
    if !(await tls::send_async(cfd, ch, "ping-over-tls13", 5000)) { return false; }
    var resp: u8[>..] = [];
    if !(await tls::receive_async(cfd, ch, resp, 5000)) { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return resp[..] == "pong-over-tls13";
}

fn main() {
    // 1. Mint pure-K X.509v3 P-256 CA, Server, Client, and Rogue certs.
    let now = time::now_unix();
    let nb = now - 3600;
    let na = now + 86400 * 365;

    var ca_key: u8[121] = [0; 121];
    var srv_key: u8[121] = [0; 121];
    var cli_key: u8[121] = [0; 121];
    var rogue_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(srv_key[..]));
    assert(crypto::p256_keygen_sec1(cli_key[..]));
    assert(crypto::p256_keygen_sec1(rogue_key[..]));

    var ca_der: u8[>..] = [];
    var srv_der: u8[>..] = [];
    var cli_der: u8[>..] = [];
    var rogue_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("k-test-ca", "k-org", "k-test-ca", "k-org", ca_key[56..121], ca_key[..], true, nb, na, ca_der));
    assert(tls::x509_create_cert_p256("localhost", "k-org", "k-test-ca", "k-org", srv_key[56..121], ca_key[..], false, nb, na, srv_der));
    assert(tls::x509_create_cert_p256("kubectl-admin", "system:masters", "k-test-ca", "k-org", cli_key[56..121], ca_key[..], false, nb, na, cli_der));
    assert(tls::x509_create_cert_p256("rogue", "evil", "rogue", "evil", rogue_key[56..121], rogue_key[..], false, nb, na, rogue_der));

    var pub_chk: u8[>..] = [];
    var cn_chk: u8[>..] = [];
    var org_chk: u8[>..] = [];
    assert(tls::x509_verify_signed_by_ca(cli_der[..], ca_der[..], pub_chk, cn_chk, org_chk));
    assert(cn_chk[..] == "kubectl-admin" && org_chk[..] == "system:masters");
    assert(!tls::x509_verify_signed_by_ca(rogue_der[..], ca_der[..], pub_chk, cn_chk, org_chk));

    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd > 0);
    defer net::close(lfd);
    var lhost: u8[>..] = [];
    var port: i32 = 0;
    assert(net::local_addr(lfd, lhost, port));

    // 2. TLS 1.3 with TLS_CHACHA20_POLY1305_SHA256 (0x1303)
    var s1 = false; var c1 = false;
    task_scope(
        tls_server_once(lfd, srv_der[..], srv_key[..], "", tls::CIPHER_CHACHA20_POLY1305_SHA256, "", ""),
        tls_client_once(port, ca_der[..], "", "", tls::CIPHER_CHACHA20_POLY1305_SHA256)
    ) { scope =>
        s1 = scope.join(0);
        c1 = scope.join(1);
    }
    assert(s1 && c1);

    // 3. TLS 1.3 with TLS_AES_128_GCM_SHA256 (0x1301) + Full Mutual TLS (mTLS)!
    var s2 = false; var c2 = false;
    task_scope(
        tls_server_once(lfd, srv_der[..], srv_key[..], ca_der[..], tls::CIPHER_AES_128_GCM_SHA256, "kubectl-admin", "system:masters"),
        tls_client_once(port, ca_der[..], cli_der[..], cli_key[..], tls::CIPHER_AES_128_GCM_SHA256)
    ) { scope =>
        s2 = scope.join(0);
        c2 = scope.join(1);
    }
    assert(s2 && c2);

    // 4. mTLS rejects client presenting rogue untrusted certificate.
    var s3 = true; var c3 = true;
    task_scope(
        tls_server_once(lfd, srv_der[..], srv_key[..], ca_der[..], tls::CIPHER_CHACHA20_POLY1305_SHA256, "rogue", "evil"),
        tls_client_once(port, ca_der[..], rogue_der[..], rogue_key[..], tls::CIPHER_CHACHA20_POLY1305_SHA256)
    ) { scope =>
        s3 = scope.join(0);
        c3 = scope.join(1);
    }
    assert(!s3);
    assert(!c3);

    print("ok");
}
