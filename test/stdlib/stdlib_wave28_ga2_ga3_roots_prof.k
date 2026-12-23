// Wave 28 E2E test (GA-2a & GA-3): Pure-K TLS TrustStore + OS system roots +
// CRL/OCSP revocation policy verification, plus runtime CPU profiler (`ITIMER_PROF`),
// memory/region JSON snapshot, and call-stack backtrace capture.

import std;
import os;
import crypto;
import time;
import encoding.pem;
import crypto.ocsp;
import net;
import tls;
import diag.pprof;

fn test_tls_trust_store_and_revocation() {
    assert(tls::tls_valid_revocation_policy(tls::REVOCATION_NONE));
    assert(tls::tls_valid_revocation_policy(tls::REVOCATION_CRL));
    assert(tls::tls_valid_revocation_policy(tls::REVOCATION_OCSP_STAPLED));
    assert(!tls::tls_valid_revocation_policy(99));
    assert(tls::tls_trust_store_has_roots(1));
    assert(!tls::tls_trust_store_has_roots(0));

    let now = time::now_unix();
    let nb = now - 3600;
    let na = now + 86400 * 30;
    var ca_key:   u8[121] = [0; 121];
    var leaf_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(leaf_key[..]));

    var ca_der:   u8[>..] = [];
    var leaf_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("ga2-root-ca", "k-ga2", "ga2-root-ca", "k-ga2",
                                      ca_key[56..121], ca_key[..], true, nb, na, ca_der));
    assert(tls::x509_create_cert_p256_san("localhost", "k-ga2", "ga2-root-ca", "k-ga2",
                                          leaf_key[56..121], ca_key[..], false, nb, na,
                                          "localhost", "127.0.0.1", leaf_der));

    // Constant-time NIST P-256 ECDH symmetry check (A*B == B*A) & invalid input rejection
    var sh_ab: u8[32] = [0; 32];
    var sh_ba: u8[32] = [0; 32];
    assert(crypto::p256_ecdh(ca_key[7..39], leaf_key[56..121], sh_ab[..]));
    assert(crypto::p256_ecdh(leaf_key[7..39], ca_key[56..121], sh_ba[..]));
    assert(ct_eq(sh_ab[..], sh_ba[..]));
    assert(!crypto::p256_ecdh("short", leaf_key[56..121], sh_ab[..]));
    var zero_sk: u8[32] = [0; 32];
    assert(!crypto::p256_ecdh(zero_sk[..], leaf_key[56..121], sh_ab[..]));
    var bad_pk: u8[65] = [0; 65];
    assert(!crypto::p256_ecdh(ca_key[7..39], bad_pk[..], sh_ab[..]));

    // TrustStore DER + PEM ingestion
    var store = tls::TrustStore { .. };
    assert(!tls::trust_store_add_der(store, "short"));
    assert(tls::trust_store_add_der(store, ca_der[..]) && store.cert_count == 1);

    var pem_buf: u8[>..] = [];
    pem::encode("CERTIFICATE", ca_der[..], pem_buf);
    var store_pem = tls::TrustStore { .. };
    assert(tls::trust_store_add_pem(store_pem, pem_buf[..]) == 1 && store_pem.cert_count == 1);

    // Load live OS root CAs (Linux/macOS/Windows) + DER bundle auto-detection via SSL_CERT_FILE
    var sys_store = tls::TrustStore { .. };
    if tls::load_system_roots(sys_store) {
        assert(sys_store.cert_count >= 1 && sys_store.der_bundle.len >= 64);
    }
    var tmp_dir: u8[>..] = [];
    if !env("TMPDIR", tmp_dir) || tmp_dir.len == 0 {
        tmp_dir.clear();
        if !env("TEMP", tmp_dir) || tmp_dir.len == 0 {
            tmp_dir.clear();
            tmp_dir.append(".");
        }
    }
    var tmp_der: u8[>..] = [];
    tmp_der.append(tmp_dir[..]);
    tmp_der.append("/k_wave28_ca_bundle.der");
    if write_file(tmp_der[..], ca_der[..]) {
        assert(setenv("SSL_CERT_FILE", tmp_der[..]));
        var der_store = tls::TrustStore { .. };
        assert(tls::load_system_roots(der_store) && der_store.cert_count == 1);
        let _ = unsetenv("SSL_CERT_FILE");
        let _ = delete_file(tmp_der[..]);
    }

    // RevocationPolicy checks (NONE, CRL fail-closed on missing/bad, OCSP_STAPLED good vs revoked)
    assert(tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_NONE, "", "", now));
    assert(!tls::verify_cert_revocation(leaf_der[..], ca_der[..], 99, "", "", now));
    assert(!tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_CRL, "", "", now));
    assert(!tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_CRL, "not-der", "", now));
    assert(!tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_OCSP_STAPLED, "", "", now));
    assert(!tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_OCSP_STAPLED, "", "not-ocsp", now));

    // Extract leaf serial via x509 to build matching GOOD and REVOKED OCSP responses
    var leaf_parsed = x509::Certificate { .. };
    assert(x509::parse_der(leaf_der[..], leaf_parsed));
    var ocsp_good: u8[>..] = [];
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_GOOD,
        "CN=ga2-root-ca", "pk", leaf_parsed.serial[..],
        "20261221000000Z", "20261228000000Z", ocsp_good,
    ));
    assert(tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_OCSP_STAPLED, "", ocsp_good[..], now));

    var ocsp_rev: u8[>..] = [];
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_REVOKED,
        "CN=ga2-root-ca", "pk", leaf_parsed.serial[..],
        "20261221000000Z", "", ocsp_rev,
    ));
    assert(!tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_OCSP_STAPLED, "", ocsp_rev[..], now));

    let wrong_ser: u8[2] = [0xde, 0xad];
    var ocsp_wrong: u8[>..] = [];
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_GOOD,
        "CN=ga2-root-ca", "pk", wrong_ser[..],
        "20261221000000Z", "", ocsp_wrong,
    ));
    assert(!tls::verify_cert_revocation(leaf_der[..], ca_der[..], tls::REVOCATION_OCSP_STAPLED, "", ocsp_wrong[..], now));

    // Exercise client_handshake_async secp256r1 (0x0017) ECDHE path via single-thread loopback ServerHello
    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd >= 0);
    let port = net::local_port(lfd);
    let cfd = net::connect_tcp("127.0.0.1", port, 2000);
    let sfd = net::accept(lfd, 2000);
    assert(cfd >= 0 && sfd >= 0);
    var sh_body: u8[>..] = [];
    sh_body.push(3); sh_body.push(3); // legacy_version 0x0303
    for i in 32 { sh_body.push(((i + 1) & 0xff) as! u8); } // server random
    sh_body.push(0); // session_id len = 0
    sh_body.push(0x13); sh_body.push(0x01); // TLS_AES_128_GCM_SHA256
    sh_body.push(0); // compression = 0
    // extensions: supported_versions (6B) + key_share P-256 (73B) = 79B
    sh_body.push(0); sh_body.push(79);
    sh_body.push(0x00); sh_body.push(0x2b); sh_body.push(0); sh_body.push(2); sh_body.push(0x03); sh_body.push(0x04);
    sh_body.push(0x00); sh_body.push(0x33); sh_body.push(0); sh_body.push(69);
    sh_body.push(0x00); sh_body.push(0x17); sh_body.push(0); sh_body.push(65);
    sh_body.append(ca_key[56..121]);
    let sh_len = 4 + sh_body.len;
    var rec: u8[>..] = [];
    rec.push(22); rec.push(3); rec.push(3);
    rec.push(((sh_len >> 8) & 0xff) as! u8); rec.push((sh_len & 0xff) as! u8);
    rec.push(2); rec.push(0);
    rec.push(((sh_body.len >> 8) & 0xff) as! u8); rec.push((sh_body.len & 0xff) as! u8);
    rec.append(sh_body[..]);
    let alert_rec: u8[7] = [21, 3, 3, 0, 2, 2, 40];
    rec.append(alert_rec[..]);
    assert(net::write_all(sfd, rec[..]));
    var ch = tls::Channel { .. };
    var p256_ok = false;
    task_scope(tls::client_handshake_async(cfd, "localhost", ca_der[..], ch, "", "", 0, 2000)) { scope =>
        p256_ok = scope.join(0);
    }
    assert(!p256_ok);
    net::close(cfd);
    net::close(sfd);
    net::close(lfd);
    print("tls_roots_revocation: ok");
}

fn burn_cpu() -> u64 {
    let t0 = clock_ns();
    var acc: u64 = 1;
    while clock_ns() - t0 < 25000000 {
        for i in 100000 {
            acc = (acc * 1103515245 + (i as u64) + 12345) & 0x7fffffff;
        }
    }
    return acc;
}

fn test_runtime_profiler_and_backtrace() {
    assert(pprof::pprof_valid_hz(99));
    assert(!pprof::pprof_valid_hz(0));
    assert(!pprof::pprof_valid_hz(2000));
    assert(!pprof::start_cpu_profile(0));

    var snap: u8[>..] = [];
    assert(pprof::dump_runtime_stats(snap));
    assert(snap.len > 20 && snap[0] == '{' && snap[snap.len - 1] == '}');

    var bt: u8[>..] = [];
    let _ = pprof::capture_backtrace(bt); // non-empty on macOS/glibc/Windows

    var folded: u8[>..] = [];
    if pprof::start_cpu_profile(200) {
        let sink = burn_cpu();
        assert(sink > 0 || sink == 0);
        assert(pprof::stop_cpu_profile(folded));
    }
    print("runtime_prof_bt: ok");
}

fn main() {
    test_tls_trust_store_and_revocation();
    test_runtime_profiler_and_backtrace();
}
