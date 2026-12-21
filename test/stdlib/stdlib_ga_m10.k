// Enterprise GA M10 (Wave 21) E2E test suite:
// 1. http.server: fluent UFCS Response builders, ServerConfig normalization,
//    graceful CancelToken shutdown via serve_listener, and pure-K async TLS 1.3 HTTPS server (`serve_tls13_conn`)
// 2. sql: typed Params fluent builder, injection-safe quote_ident/quote_literal/bind_query,
//    bounded LIFO ConnPool state machine, and strict LIFO savepoint/transaction TxState
// 3. crypto.pkcs8: RFC 5958 PKCS#8 PrivateKeyInfo (Ed25519 + P-256), RFC 5280 SPKI,
//    and RFC 2986 PKCS#10 CSR fluent builder & Ed25519 self-signature verifier

import std;
import crypto;
import crypto.ed25519;
import crypto.pkcs8;
import encoding.asn1;
import encoding.pem;
import http.server;
import net;
import sql;
import sync;
import time;
import tls;

async fn https_server_task(lfd: i64, srv_der: const u8[:], srv_key: const u8[:], ca_der: const u8[:]) -> i64 {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd <= 0 { return -1; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    if !(await tls::server_handshake_async(cfd, srv_der, srv_key, ca_der, ch, cn, org, 5000)) {
        return -2;
    }
    var buf:   u8[>..] = [];
    var frame: u8[>..] = [];
    var wire:  u8[>..] = [];
    var req = http_server::Request { .. };
    var resp = http_server::Response { .. };
    var served: i64 = 0;
    loop {
        let rc = await http_server::tls13_read_frame(cfd, ch, buf, frame);
        if rc <= 0 { break; }
        assert(http_server::parse_request(frame[..], req) == 1);
        http_server::resp_reset(resp);
        if req.path[..] == "/ok" {
            let _ = resp.set_status(200).header("X-Proto", "tls13").json(200, "{\"ok\":true}");
        } else {
            let _ = resp.no_content().with_close(true);
        }
        wire.clear();
        http_server::format_response(resp, wire);
        if !(await http_server::tls13_write_wire(cfd, ch, wire[..])) { break; }
        served += 1;
        if resp.close { break; }
    }
    await tls::shutdown_async(cfd, ch, 2000);
    return served;
}

async fn https_client_task(port: i32, ca_der: const u8[:], cli_der: const u8[:], cli_key: const u8[:],
                           send_bad: bool) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd <= 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, "localhost", ca_der, ch, cli_der, cli_key, 0, 5000)) {
        return false;
    }
    if send_bad {
        if !(await tls::send_async(cfd, ch, "BAD\r\n\r\n", 5000)) { return false; }
        var out: u8[>..] = [];
        if !(await tls::receive_async(cfd, ch, out, 5000)) { return false; }
        await tls::shutdown_async(cfd, ch, 2000);
        return http_server::contains_ci(out[..], "400 Bad Request");
    }
    // Pipelined keep-alive + Connection: close over pure-K TLS 1.3
    let wire = "GET /ok HTTP/1.1\r\nHost: localhost\r\n\r\nGET /empty HTTP/1.1\r\nHost: localhost\r\n\r\n";
    if !(await tls::send_async(cfd, ch, wire, 5000)) { return false; }
    var resp_all: u8[>..] = [];
    while !http_server::contains_ci(resp_all[..], "204 No Content") {
        var chunk: u8[>..] = [];
        if !(await tls::receive_async(cfd, ch, chunk, 5000)) || chunk.len == 0 { break; }
        resp_all.append(chunk[..]);
    }
    await tls::shutdown_async(cfd, ch, 2000);
    return http_server::contains_ci(resp_all[..], "X-Proto: tls13") &&
           http_server::contains_ci(resp_all[..], "{\"ok\":true}") &&
           http_server::contains_ci(resp_all[..], "204 No Content");
}

fn test_http_server_m10() {
    // 1. Fluent Response UFCS builders & sticky header_err
    var r = http_server::Response { .. };
    let _ = r.set_status(201).header("X-Trace", "abc").text(201, "created").with_close(false);
    assert(r.status == 201 && !r.header_err && r.body[..] == "created" && !r.close);
    let _ = r.header("Bad\r\nHeader", "v");
    assert(r.header_err);
    http_server::resp_reset(r);
    let _ = r.json(200, "{\"k\":1}").no_content().with_close(true);
    assert(r.status == 204 && r.body.len == 0 && r.close && !r.header_err);

    // 2. ServerConfig normalization
    let def_cfg = http_server::normalize_config(http_server::ServerConfig {
        max_header_bytes: 0, max_body_bytes: -1, read_timeout_ms: 0, accept_poll_ms: -5, max_conns: -1,
    });
    assert(def_cfg.max_header_bytes == 65536 && def_cfg.max_body_bytes == 16777216 &&
           def_cfg.read_timeout_ms == 5000 && def_cfg.accept_poll_ms == 50 && def_cfg.max_conns == 0);
    let cust_cfg = http_server::normalize_config(http_server::ServerConfig {
        max_header_bytes: 4096, max_body_bytes: 8192, read_timeout_ms: 2000, accept_poll_ms: 10, max_conns: 2,
    });
    assert(cust_cfg.max_header_bytes == 4096 && cust_cfg.max_conns == 2);

    // 3. serve_listener invalid fd + graceful CancelToken shutdown + pipelined/bad request stats
    var stop = sync::cancel_token_new();
    defer sync::cancel_token_release(stop);
    var stats = http_server::ServerStats { .. };
    assert(!http_server::serve_listener(-1, stop, cust_cfg, stats) { req, resp =>
        let _ = resp.no_content();
    });

    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    defer net::close(lst);
    let port = net::local_port(lst);
    assert(port > 0);

    // Pre-queue 2 connections (1 pipelined valid + 1 bad request) before calling serve_listener with max_conns=2
    let c1 = net::connect_tcp("127.0.0.1", port, 2000);
    assert(c1 > 0);
    assert(net::write_all(c1, "GET /hi HTTP/1.1\r\nHost: localhost\r\n\r\nGET /bye HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"));
    let c2 = net::connect_tcp("127.0.0.1", port, 2000);
    assert(c2 > 0);
    assert(net::write_all(c2, "BAD\r\n\r\n"));

    let ok_srv = http_server::serve_listener(lst, stop, cust_cfg, stats) { req, resp =>
        if req.path[..] == "/hi" {
            let _ = resp.text(200, "hello");
        } else {
            let _ = resp.text(200, "bye").with_close(true);
        }
    };
    assert(ok_srv && stats.accepted == 2 && stats.requests == 2 && stats.bad_requests == 1);

    var r1: u8[>..] = [];
    loop {
        let n = net::read(c1, r1, 4096);
        if n <= 0 { break; }
    }
    net::close(c1);
    assert(http_server::contains_ci(r1[..], "hello") && http_server::contains_ci(r1[..], "bye"));

    var r2: u8[>..] = [];
    loop {
        let n = net::read(c2, r2, 4096);
        if n <= 0 { break; }
    }
    net::close(c2);
    assert(http_server::contains_ci(r2[..], "400 Bad Request"));

    // Graceful stop via CancelToken when listener has no pending client (hits accept timeout -> stop)
    var stop2 = sync::cancel_token_new();
    defer sync::cancel_token_release(stop2);
    sync::cancel_token_cancel(stop2);
    assert(http_server::serve_listener(lst, stop2, def_cfg, stats) { req, resp =>
        let _ = resp.no_content();
    });
    assert(stats.accepted == 0);

    // 4. Pure-K async TLS 1.3 HTTPS server (`serve_tls13_conn`) over loopback (zero OpenSSL, JIT-safe)
    let now = time::now_unix();
    var ca_key:  u8[121] = [0; 121];
    var srv_key: u8[121] = [0; 121];
    var cli_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(srv_key[..]));
    assert(crypto::p256_keygen_sec1(cli_key[..]));
    var ca_der:  u8[>..] = [];
    var srv_der: u8[>..] = [];
    var cli_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("k-ca", "kense", "k-ca", "kense", ca_key[56..121], ca_key[..], true, now - 3600, now + 86400, ca_der));
    assert(tls::x509_create_cert_p256("localhost", "kense", "k-ca", "kense", srv_key[56..121], ca_key[..], false, now - 3600, now + 86400, srv_der));
    assert(tls::x509_create_cert_p256("cli", "kense", "k-ca", "kense", cli_key[56..121], ca_key[..], false, now - 3600, now + 86400, cli_der));

    var s_cnt: i64 = 0;
    var c_ok = false;
    task_scope(
        https_server_task(lst, srv_der[..], srv_key[..], ca_der[..]),
        https_client_task(port, ca_der[..], cli_der[..], cli_key[..], false),
    ) { sc =>
        s_cnt = sc.join(0);
        c_ok = sc.join(1);
    }
    assert(s_cnt == 2 && c_ok);

    // Also cover malformed request path over TLS 1.3
    var bad_cnt: i64 = -1;
    var bad_ok = false;
    task_scope(
        https_server_task(lst, srv_der[..], srv_key[..], ca_der[..]),
        https_client_task(port, ca_der[..], cli_der[..], cli_key[..], true),
    ) { sc =>
        bad_cnt = sc.join(0);
        bad_ok = sc.join(1);
    }
    assert(bad_cnt == 0 && bad_ok);
}

fn test_sql_m10() {
    // 1. Typed Params fluent builder + quoting + placeholder binding
    var p = sql::Params { .. };
    let _ = p.reset().int_val(42).text_val("O'Brien").bool_val(true).bool_val(false)
        .null_val().float_val(1.5).blob_val([0xde, 0xad]);
    assert(p.count() == 7);
    assert(p.kind_at(0) == sql::VAL_INT && p.kind_at(1) == sql::VAL_TEXT && p.kind_at(-1) == -1 && p.kind_at(99) == -1);

    var idq: u8[>..] = [];
    assert(sql::quote_ident("user\"table", idq) && idq[..] == "\"user\"\"table\"");
    assert(!sql::quote_ident("", idq));
    let nul_s: u8[3] = ['a', 0, 'b'];
    assert(!sql::quote_ident(nul_s[..], idq));
    assert(!sql::quote_literal(nul_s[..], idq));

    var q1: u8[>..] = [];
    assert(sql::bind_query("SELECT \"$1\", 'it''s ?' FROM users WHERE id=$1 AND name=$2 AND active=$3 AND del=$4 AND note IS $5 AND score=$6 AND raw=$7", p, q1));
    assert(q1[..] == "SELECT \"$1\", 'it''s ?' FROM users WHERE id=42 AND name='O''Brien' AND active=TRUE AND del=FALSE AND note IS NULL AND score=1.5 AND raw=X'dead'");

    // Positional `?` binding
    var p2 = sql::Params { .. };
    let _ = p2.int_val(7).text_val("a");
    var q2: u8[>..] = [];
    assert(sql::bind_query("SELECT ?, ?", p2, q2) && q2[..] == "SELECT 7, 'a'");

    // Fail-closed binding cases: out of range, overflow, unclosed quotes, NUL text param
    var qbad: u8[>..] = [];
    assert(!sql::bind_query("SELECT $0", p2, qbad));
    assert(!sql::bind_query("SELECT $3", p2, qbad));
    assert(!sql::bind_query("SELECT $99999999999999999999", p2, qbad));
    assert(!sql::bind_query("SELECT ?, ?, ?", p2, qbad));
    assert(!sql::bind_query("SELECT 'unclosed", p2, qbad));
    assert(!sql::bind_query("SELECT \"unclosed", p2, qbad));
    var pnul = sql::Params { .. };
    let _ = pnul.text_val(nul_s[..]);
    assert(!sql::bind_query("SELECT $1", pnul, qbad));
    assert(!sql::format_param(pnul, -1, qbad));

    // 2. Bounded Connection Pool (`ConnPool`)
    var pool = sql::ConnPool { .. };
    let _ = pool.init(2, 1, 1000);
    assert(!pool.is_closed() && pool.in_use_count() == 0 && pool.idle_count() == 0);
    assert(pool.acquire(-1) == 0);
    let c1 = pool.acquire(100);
    let c2 = pool.acquire(100);
    assert(c1 == 1 && c2 == 2 && pool.in_use_count() == 2);
    assert(pool.acquire(100) == 0); // max_open=2 reached

    // Release c1 -> becomes idle; release c2 -> exceeds max_idle=1 so closed immediately
    assert(pool.release(c1, 200));
    assert(pool.idle_count() == 1 && pool.in_use_count() == 1);
    assert(!pool.release(c1, 200)); // double release rejected
    assert(!pool.release(0, 200));
    assert(!pool.release(c2, -1));
    assert(pool.release(c2, 200));
    assert(pool.idle_count() == 1 && pool.in_use_count() == 0);

    // LIFO reuse of c1 before idle timeout
    let c1_reused = pool.acquire(500);
    assert(c1_reused == c1 && pool.idle_count() == 0 && pool.in_use_count() == 1);

    // Reusing freed slot for new conn + discard broken conn
    let c3 = pool.acquire(500);
    assert(c3 == 3 && pool.in_use_count() == 2);
    assert(pool.discard(c3) && pool.in_use_count() == 1);
    assert(!pool.discard(c3) && !pool.discard(0));

    // Idle timeout reclamation
    assert(pool.release(c1, 600));
    assert(pool.reclaim_idle(-1) == 0);
    assert(pool.reclaim_idle(1000) == 0);
    assert(pool.reclaim_idle(1600) == 1 && pool.idle_count() == 0);

    // Close drops idle and rejects further acquire; checked-out conn released after close is discarded
    let c4 = pool.acquire(2000);
    let c5 = pool.acquire(2000);
    assert(pool.release(c4, 2000));
    pool.close();
    assert(pool.is_closed() && pool.idle_count() == 0 && pool.in_use_count() == 1);
    assert(pool.acquire(2000) == 0);
    assert(pool.release(c5, 2000) && pool.idle_count() == 0 && pool.in_use_count() == 0);

    // Clamping edge cases on init
    var pclamp = sql::ConnPool { .. };
    let _ = pclamp.init(0, -5, 0);
    assert(pclamp.reclaim_idle(10) == 0);
    let _ = pclamp.init(2, 10, 500);

    // 3. Strict LIFO Savepoint & Transaction Tracker (`TxState`)
    var tx = sql::TxState { .. };
    assert(tx.status() == sql::TX_IDLE && tx.depth() == 0);
    assert(!tx.commit() && !tx.rollback() && !tx.savepoint("s1") && !tx.release_savepoint("s1") && !tx.rollback_to("s1"));
    assert(tx.begin() && tx.status() == sql::TX_ACTIVE);
    assert(!tx.begin());
    assert(!tx.savepoint("") && !tx.savepoint("1bad") && !tx.savepoint("bad-name"));
    assert(tx.savepoint("sp_1") && tx.savepoint("sp_2") && tx.savepoint("sp_3") && tx.depth() == 3);
    assert(!tx.rollback_to("missing") && !tx.release_savepoint("missing"));
    assert(tx.rollback_to("sp_2") && tx.depth() == 2); // rolls back sp_3, keeps sp_2
    assert(tx.release_savepoint("sp_1") && tx.depth() == 0); // releases sp_1 and nested sp_2
    assert(tx.commit() && tx.status() == sql::TX_COMMITTED);
    assert(!tx.begin() && !tx.commit() && !tx.rollback() && !tx.savepoint("s"));

    var tx2 = sql::TxState { .. };
    assert(tx2.begin() && tx2.savepoint("a") && tx2.rollback() && tx2.status() == sql::TX_ROLLED_BACK && tx2.depth() == 0);
}

fn test_pkcs8_and_csr_m10() {
    // 1. Ed25519 PKCS#8 private key + SPKI public key DER & PEM round-trip
    var seed: u8[32] = [0; 32];
    for i in 32 { seed[i] = (i * 7 + 11) as! u8; }
    var pub32: u8[32] = [0; 32];
    assert(ed25519::public_key(seed[..], pub32[..]));

    var ed_priv_pem: u8[>..] = [];
    assert(pkcs8::encode_ed25519_private_pem(seed[..], ed_priv_pem));
    var kind:    i32     = 0;
    var dec_key: u8[>..] = [];
    assert(pkcs8::parse_private_pem(ed_priv_pem[..], kind, dec_key));
    assert(kind == pkcs8::KEY_ED25519 && dec_key[..] == seed[..]);

    var ed_pub_pem: u8[>..] = [];
    assert(pkcs8::encode_ed25519_public_pem(pub32[..], ed_pub_pem));
    var dec_pub: u8[>..] = [];
    assert(pkcs8::parse_public_pem(ed_pub_pem[..], kind, dec_pub));
    assert(kind == pkcs8::KEY_ED25519 && dec_pub[..] == pub32[..]);

    // 2. P-256 PKCS#8 private key + SPKI public key DER & PEM round-trip
    var p256_sec1: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(p256_sec1[..]));
    let p256_priv = p256_sec1[7..39];
    let p256_pub = p256_sec1[56..121];

    var ec_priv_pem: u8[>..] = [];
    assert(pkcs8::encode_p256_private_pem(p256_priv, ec_priv_pem));
    assert(pkcs8::parse_private_pem(ec_priv_pem[..], kind, dec_key));
    assert(kind == pkcs8::KEY_P256 && dec_key[..] == p256_priv);

    var ec_pub_pem: u8[>..] = [];
    assert(pkcs8::encode_p256_public_pem(p256_pub, ec_pub_pem));
    assert(pkcs8::parse_public_pem(ec_pub_pem[..], kind, dec_pub));
    assert(kind == pkcs8::KEY_P256 && dec_pub[..] == p256_pub);

    // 3. RFC 2986 PKCS#10 CSR fluent builder -> sign -> verify + tamper rejection
    var b = pkcs8::CsrBuilder { .. };
    let _ = b.cn("api.kense.io").org("Kense Labs").san_dns("api.kense.io").san_dns("edge.kense.io");
    var csr_pem: u8[>..] = [];
    assert(b.sign_ed25519_pem(seed[..], csr_pem));

    var parsed = pkcs8::ParsedCsr { .. };
    assert(pkcs8::parse_and_verify_csr_pem(csr_pem[..], parsed));
    assert(parsed.cn[..] == "api.kense.io" && parsed.org[..] == "Kense Labs");
    assert(parsed.pub_key[..] == pub32[..]);
    assert(parsed.san_count() == 2 && parsed.san_at(0) == "api.kense.io" && parsed.san_at(1) == "edge.kense.io");

    // Tampered CSR signature must fail closed
    var csr_der: u8[>..] = [];
    assert(b.sign_ed25519_der(seed[..], csr_der));
    csr_der[csr_der.len - 1] = csr_der[csr_der.len - 1] ^ 0x01;
    assert(!pkcs8::parse_and_verify_csr_der(csr_der[..], parsed));

    // Negative / malformed inputs across PKCS#8, SPKI & CSR
    var bad_out: u8[>..] = [];
    assert(!pkcs8::encode_ed25519_private_pem("short", bad_out));
    assert(!pkcs8::encode_p256_private_pem("short", bad_out));
    assert(!pkcs8::encode_ed25519_public_pem("short", bad_out));
    assert(!pkcs8::encode_p256_public_pem("short", bad_out));
    assert(!pkcs8::parse_private_pem("not-pem", kind, dec_key));
    assert(!pkcs8::parse_public_pem("not-pem", kind, dec_pub));
    assert(!pkcs8::parse_and_verify_csr_pem("not-pem", parsed));

    var bad_b = pkcs8::CsrBuilder { .. };
    let _ = bad_b.cn("").org("").san_dns("");
    assert(!bad_b.sign_ed25519_pem(seed[..], bad_out));

    // Malformed DER structures for branch coverage of fail-closed parsers
    let empty_seq: u8[2] = [0x30, 0x00];
    assert(!pkcs8::parse_private_der(empty_seq[..], kind, dec_key));
    assert(!pkcs8::parse_public_der(empty_seq[..], kind, dec_pub));
    assert(!pkcs8::parse_and_verify_csr_der(empty_seq[..], parsed));

    // Unknown OID in AlgorithmIdentifier
    var bad_alg: u8[>..] = [];
    let _ = asn1::write_oid("1.2.840.113549.1.1.1", bad_alg);
    var bad_alg_seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, bad_alg[..], bad_alg_seq);
    var bad_spki: u8[>..] = [];
    bad_spki.append(bad_alg_seq[..]);
    var dummy_bs: u8[3] = [0, 1, 2];
    asn1::write_tlv(asn1::TAG_BIT_STR, dummy_bs[..], bad_spki);
    var bad_spki_der: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, bad_spki[..], bad_spki_der);
    assert(!pkcs8::parse_public_der(bad_spki_der[..], kind, dec_pub));

    // Ed25519 OID with trailing garbage parameter & EC OID with wrong curve
    var ed_extra: u8[>..] = [];
    let _ = asn1::write_oid(pkcs8::OID_ED25519, ed_extra);
    asn1::write_null(ed_extra);
    var ktmp: i32 = 0;
    assert(!pkcs8::parse_alg_id(ed_extra[..], ktmp));

    var ec_bad_curve: u8[>..] = [];
    let _ = asn1::write_oid(pkcs8::OID_EC_PUBKEY, ec_bad_curve);
    let _ = asn1::write_oid("1.3.132.0.34", ec_bad_curve); // P-384 unsupported
    assert(!pkcs8::parse_alg_id(ec_bad_curve[..], ktmp));

    var ec_no_curve: u8[>..] = [];
    let _ = asn1::write_oid(pkcs8::OID_EC_PUBKEY, ec_no_curve);
    assert(!pkcs8::parse_alg_id(ec_no_curve[..], ktmp));

    var not_oid: u8[2] = [0x05, 0x00];
    assert(!pkcs8::parse_alg_id(not_oid[..], ktmp));
}

fn main() {
    test_http_server_m10();
    test_sql_m10();
    test_pkcs8_and_csr_m10();
    print("stdlib_ga_m10 ok");
}
