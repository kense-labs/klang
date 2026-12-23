// no-jit — uses thread_spawn for live loopback TLS 1.3 PG/MySQL/Redis/Kafka mock servers
// Wave 27 E2E test (GA-1): Pure-K TLS 1.3 + context::Context + sql::Params/TxState/ConnPool
// integration across `net.pg`, `net.mysql`, `net.redis`, `net.kafka`, and `sql`.

import std;
import os;
import crypto;
import time;
import net;
import tls;
import context;
import sql;
import net.pgwire;
import net.pg;
import net.mysql;
import net.resp;
import net.redis;
import net.kafka;

fn run_srv_tls_handshake(fd: i64, srv_der: const u8[:], srv_key: const u8[:], ch_out: tls::Channel&) -> bool {
    var sd:  u8[>..] = []; sd.append(srv_der);
    var sk:  u8[>..] = []; sk.append(srv_key);
    var ca:  u8[0]   = [];
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    var local_ch = tls::Channel { .. };
    var ok = false;
    task_scope(tls::server_handshake_async(fd, sd[..], sk[..], ca[..], local_ch, cn, org, 5000)) { scope =>
        ok = scope.join(0);
    }
    if ok { ch_out = local_ch; }
    tls::reset(local_ch);
    return ok;
}

fn pg_push_auth(kind: u32, extra: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    pgwire::push_be32(kind, body);
    if extra.len > 0 { body.append(extra); }
    pgwire::encode_tagged(pgwire::PG_MSG_AUTH, body[..], out);
}

fn pg_push_ready(tx: u8, out: u8[>..]&) {
    var b: u8[1] = [tx];
    pgwire::encode_tagged(pgwire::PG_MSG_READY, b[..], out);
}

fn pg_push_row1(val: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    pgwire::push_be16(1, body);
    pgwire::push_be32(val.len as! u32, body);
    body.append(val);
    pgwire::encode_tagged(pgwire::PG_MSG_ROW, body[..], out);
}

struct TlsSrvArgs {
    lst:     i64      = -1,
    srv_der: u8[2048] = [0; 2048],
    srv_len: i64      = 0,
    srv_key: u8[121]  = [0; 121],
}

thread_fn mock_ga1_tls_server(args: TlsSrvArgs) {
    let lst = args.lst;
    let srv_der = args.srv_der[0..args.srv_len];
    let srv_key = args.srv_key[..];
    var rx: u8[>..] = [];
    var tx: u8[>..] = [];

    // Conn 0: PG SSLRequest ('S') -> TLS 1.3 -> SCRAM-SHA-256 -> BEGIN -> query_ctx -> COMMIT -> BEGIN -> ROLLBACK -> Terminate
    let s0 = net::accept(lst, 5000);
    if s0 > 0 {
        rx.clear();
        let _ = net::read(s0, rx, 8); // SSLRequest (8B)
        let _ = net::write_all(s0, "S");
        var ch = tls::Channel { .. };
        if run_srv_tls_handshake(s0, srv_der, srv_key, ch) {
            rx.clear(); let _ = tls::receive(s0, ch, rx); // Startup
            tx.clear(); pg_push_auth(pgwire::PG_AUTH_SASL as! u32, "SCRAM-SHA-256\x00\x00", tx);
            let _ = tls::send(s0, ch, tx[..]);

            rx.clear(); let _ = tls::receive(s0, ch, rx); // SASLInitial
            tx.clear(); pg_push_auth(pgwire::PG_AUTH_SASL_CONT as! u32,
                "r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096", tx);
            let _ = tls::send(s0, ch, tx[..]);

            rx.clear(); let _ = tls::receive(s0, ch, rx); // SASLResponse
            tx.clear();
            pg_push_auth(pgwire::PG_AUTH_SASL_FINAL as! u32, "v=6rriTRBi23WpRR/wtup+mMhUZUn/dB5nLTJRsjl95G4=", tx);
            pg_push_auth(pgwire::PG_AUTH_OK as! u32, "", tx);
            pg_push_ready('I', tx);
            let _ = tls::send(s0, ch, tx[..]);

            // BEGIN
            rx.clear(); let _ = tls::receive(s0, ch, rx);
            tx.clear(); pgwire::encode_tagged('C', "BEGIN\x00", tx); pg_push_ready('T', tx);
            let _ = tls::send(s0, ch, tx[..]);

            // Parameterized query_ctx
            rx.clear(); let _ = tls::receive(s0, ch, rx);
            tx.clear(); pg_push_row1("tls-ok", tx); pgwire::encode_tagged('C', "SELECT 1\x00", tx); pg_push_ready('T', tx);
            let _ = tls::send(s0, ch, tx[..]);

            // COMMIT
            rx.clear(); let _ = tls::receive(s0, ch, rx);
            tx.clear(); pgwire::encode_tagged('C', "COMMIT\x00", tx); pg_push_ready('I', tx);
            let _ = tls::send(s0, ch, tx[..]);

            // BEGIN + ROLLBACK
            rx.clear(); let _ = tls::receive(s0, ch, rx);
            tx.clear(); pgwire::encode_tagged('C', "BEGIN\x00", tx); pg_push_ready('T', tx);
            let _ = tls::send(s0, ch, tx[..]);

            rx.clear(); let _ = tls::receive(s0, ch, rx);
            tx.clear(); pgwire::encode_tagged('C', "ROLLBACK\x00", tx); pg_push_ready('I', tx);
            let _ = tls::send(s0, ch, tx[..]);

            // Drop without replying to next query_ctx to exercise broken-connection close(c) path
            rx.clear(); let _ = tls::receive(s0, ch, rx);
            let _ = tls::shutdown(s0, ch);
        }
        net::close(s0);
    }

    // Conn 1: PG SSLRequest rejected ('N')
    let s1 = net::accept(lst, 5000);
    if s1 > 0 {
        rx.clear(); let _ = net::read(s1, rx, 8);
        let _ = net::write_all(s1, "N");
        net::close(s1);
    }

    // Conn 2: MySQL InitialHandshakeV10 -> SSLRequest -> TLS 1.3 -> HandshakeResp41 -> OK -> query_ctx OK -> QUIT
    let s2 = net::accept(lst, 5000);
    if s2 > 0 {
        var pl: u8[>..] = [];
        pl.push(10); pl.append("8.4.0"); pl.push(0);
        pl.push(1); pl.push(0); pl.push(0); pl.push(0);
        pl.append("12345678"); pl.push(0);
        for _ in 18 { pl.push(0); }
        pl.append("abcdefghijkl"); pl.push(0);
        pl.append("caching_sha2_password"); pl.push(0);
        tx.clear(); let _ = mysql::encode_packet(0, pl[..], tx);
        let _ = net::write_all(s2, tx[..]);

        rx.clear();
        while rx.len < 36 {
            let n = net::read(s2, rx, 36 - rx.len);
            if n <= 0 { break; }
        } // SSLRequest (exact 36B so ClientHello bytes stay untouched in socket buffer)
        var ch = tls::Channel { .. };
        if run_srv_tls_handshake(s2, srv_der, srv_key, ch) {
            rx.clear(); let _ = tls::receive(s2, ch, rx); // HandshakeResponse41 (seq=2)
            // Exercise MySQL 8.4 caching_sha2_password AuthMoreData 0x01 0x04 (full auth over TLS)
            var more_full: u8[2] = [0x01, 0x04];
            tx.clear(); let _ = mysql::encode_packet(3, more_full[..], tx);
            let _ = tls::send(s2, ch, tx[..]);
            rx.clear(); let _ = tls::receive(s2, ch, rx); // cleartext password over TLS (seq=4)
            var ok_pl: u8[7] = [mysql::PKT_OK, 0, 0, 2, 0, 0, 0];
            tx.clear(); let _ = mysql::encode_packet(5, ok_pl[..], tx);
            let _ = tls::send(s2, ch, tx[..]);

            rx.clear(); let _ = tls::receive(s2, ch, rx); // COM_QUERY (bound params)
            tx.clear(); let _ = mysql::encode_packet(1, ok_pl[..], tx);
            let _ = tls::send(s2, ch, tx[..]);

            rx.clear(); let _ = tls::receive(s2, ch, rx); // COM_QUERY (plain)
            tx.clear(); let _ = mysql::encode_packet(1, ok_pl[..], tx);
            let _ = tls::send(s2, ch, tx[..]);

            // Drop without replying to next query_ctx to exercise broken-connection close(c) path
            rx.clear(); let _ = tls::receive(s2, ch, rx);
            let _ = tls::shutdown(s2, ch);
        }
        net::close(s2);
    }

    // Conn 3: Redis TLS 1.3 -> PING -> exec_ctx -> SUBSCRIBE -> Pub/Sub message
    let s3 = net::accept(lst, 5000);
    if s3 > 0 {
        var ch = tls::Channel { .. };
        if run_srv_tls_handshake(s3, srv_der, srv_key, ch) {
            rx.clear(); let _ = tls::receive(s3, ch, rx); // PING
            let _ = tls::send(s3, ch, "+PONG\r\n");

            rx.clear(); let _ = tls::receive(s3, ch, rx); // exec_ctx SET
            let _ = tls::send(s3, ch, "+OK\r\n");

            rx.clear(); let _ = tls::receive(s3, ch, rx); // SUBSCRIBE events
            let _ = tls::send(s3, ch, "*3\r\n$7\r\nmessage\r\n$6\r\nevents\r\n$5\r\nhello\r\n");

            // Stall briefly on next exec_ctx so client short_ctx deadline expires -> close(c) path
            rx.clear(); let _ = tls::receive(s3, ch, rx);
            sleep_ms(80);
            let _ = tls::shutdown(s3, ch);
        }
        net::close(s3);
    }

    // Conn 4: Kafka TCP -> ApiVersions (corr=1) -> Metadata (corr=2)
    let s4 = net::accept(lst, 5000);
    if s4 > 0 {
        rx.clear(); let _ = net::read(s4, rx, 4096); // ApiVersions
        tx.clear();
        kafka::push_be32(6, tx); // size = 4B corr + 2B error_code(0)
        kafka::push_be32(1, tx);
        kafka::push_be16(0, tx);
        let _ = net::write_all(s4, tx[..]);

        rx.clear(); let _ = net::read(s4, rx, 4096); // Metadata
        tx.clear();
        kafka::push_be32(8, tx); // size = 4B corr + 4B payload
        kafka::push_be32(2, tx);
        kafka::push_be32(0, tx);
        let _ = net::write_all(s4, tx[..]);
        net::close(s4);
    }
}

fn test_sql_pool_ctx() {
    assert(sql::sql_pool_has_capacity(1, 0, 2));
    assert(!sql::sql_pool_has_capacity(1, 1, 2));
    var pool = sql::ConnPool { .. };
    let _ = sql::init(pool, 2, 1, 10000);
    var bg = context::Context { .. };
    context::background(bg);
    var cctx = context::Context { .. };
    context::with_cancel(bg, cctx);
    let c1 = sql::acquire_ctx(pool, cctx, 100);
    assert(c1 > 0);
    assert(sql::release_or_discard(pool, c1, true, 110));
    assert(sql::idle_count(pool) == 1);
    let c2 = sql::acquire_ctx(pool, cctx, 120);
    assert(c2 == c1);
    assert(sql::release_or_discard(pool, c2, false, 130));
    assert(sql::idle_count(pool) == 0 && sql::in_use_count(pool) == 0);
    context::cancel_ctx(cctx);
    assert(sql::acquire_ctx(pool, cctx, 140) == 0);
    context::free_ctx(cctx);
    context::free_ctx(bg);
    print("sql_pool_ctx: ok");
}

fn main() {
    test_sql_pool_ctx();

    let now = time::now_unix();
    let nb = now - 3600;
    let na = now + 86400 * 30;
    var ca_key:  u8[121] = [0; 121];
    var srv_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(srv_key[..]));

    var ca_der:  u8[>..] = [];
    var srv_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("ga1-ca", "k-ga1", "ga1-ca", "k-ga1",
                                      ca_key[56..121], ca_key[..], true, nb, na, ca_der));
    assert(tls::x509_create_cert_p256_san("localhost", "k-ga1", "ga1-ca", "k-ga1",
                                          srv_key[56..121], ca_key[..], false, nb, na,
                                          "localhost", "127.0.0.1", srv_der));

    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    let port = net::local_port(lst);
    var args = TlsSrvArgs { lst: lst, srv_len: srv_der.len };
    for i in srv_der.len { args.srv_der[i] = srv_der[i]; }
    for i in 121 { args.srv_key[i] = srv_key[i]; }
    let tid = thread_spawn(mock_ga1_tls_server, args);

    var bg = context::Context { .. };
    context::background(bg);
    var live_ctx = context::Context { .. };
    context::with_timeout(bg, 5000, live_ctx);
    var canceled_ctx = context::Context { .. };
    context::with_cancel(bg, canceled_ctx);
    context::cancel_ctx(canceled_ctx);

    // 1. PostgreSQL over TLS 1.3 + SCRAM + query_ctx + TxState
    assert(pg::pg_ssl_upgrade_ok('S') && !pg::pg_ssl_upgrade_ok('N'));
    assert(pg::pg_effective_timeout_ms(5000, false, 0) == 5000);
    assert(pg::pg_effective_timeout_ms(5000, true, 0) == 0);
    assert(pg::pg_effective_timeout_ms(5000, true, 1200) == 1200);
    var pgc = pg::Client { .. };
    assert(!pg::connect_scram_tls(pgc, "127.0.0.1", port, "user", "pencil", "app", "rOprNGfwEbeRWgbNEkqO", "", 5000));
    assert(pg::connect_scram_tls(pgc, "127.0.0.1", port, "user", "pencil", "app",
                                 "rOprNGfwEbeRWgbNEkqO", ca_der[..], 5000));
    assert(pg::is_connected(pgc) && pgc.use_tls);
    var tx1 = sql::TxState { .. };
    assert(pg::begin_tx(pgc, live_ctx, tx1) && sql::status(tx1) == sql::TX_ACTIVE);
    assert(!pg::begin_tx(pgc, live_ctx, tx1));
    var p = sql::Params { .. };
    let _ = sql::text_val(p, "alice");
    var rows = pg::ResultRows { .. };
    assert(!pg::query_ctx(pgc, canceled_ctx, "SELECT $1", p, rows));
    assert(pg::query_ctx(pgc, live_ctx, "SELECT $1", p, rows));
    assert(pg::rows_count(rows) == 1);
    var is_null = false;
    var fval: u8[>..] = [];
    assert(pg::row_field(rows, 0, 0, is_null, fval) && !is_null && fval[..] == "tls-ok");
    assert(pg::commit_tx(pgc, live_ctx, tx1) && sql::status(tx1) == sql::TX_COMMITTED);
    assert(!pg::commit_tx(pgc, live_ctx, tx1));
    var tx2 = sql::TxState { .. };
    assert(pg::begin_tx(pgc, live_ctx, tx2));
    assert(pg::rollback_tx(pgc, live_ctx, tx2) && sql::status(tx2) == sql::TX_ROLLED_BACK);
    assert(!pg::rollback_tx(pgc, live_ctx, tx2));
    // Server drops connection mid-query_ctx -> auto-closes client to protect pool
    var empty_pg = sql::Params { .. };
    assert(!pg::query_ctx(pgc, live_ctx, "SELECT 9", empty_pg, rows));
    assert(!pg::is_connected(pgc) && !pgc.use_tls);
    // Conn 1: SSL 'N' rejected
    assert(!pg::connect_scram_tls(pgc, "127.0.0.1", port, "user", "pencil", "app",
                                  "rOprNGfwEbeRWgbNEkqO", ca_der[..], 5000));
    print("pg_tls_ctx: ok");

    // 2. MySQL over TLS 1.3 + query_ctx + sql::Params
    assert(mysql::mysql_effective_timeout_ms(5000, false, 0) == 5000);
    assert(mysql::mysql_effective_timeout_ms(5000, true, 0) == 0);
    assert(mysql::mysql_effective_timeout_ms(5000, true, 500) == 500);
    var myc = mysql::Client { .. };
    assert(!mysql::connect_tls(myc, "127.0.0.1", port, "root", "secret", "app", "", 5000));
    assert(mysql::connect_tls(myc, "127.0.0.1", port, "root", "secret", "app", ca_der[..], 5000));
    assert(mysql::is_connected(myc) && myc.use_tls && myc.server_ver[..] == "8.4.0");
    var mp = sql::Params { .. };
    let _ = sql::int_val(mp, 42);
    var mrep: u8[>..] = [];
    assert(!mysql::query_ctx(myc, canceled_ctx, "SELECT ?", mp, mrep));
    assert(mysql::query_ctx(myc, live_ctx, "SELECT ?", mp, mrep) && mrep[0] == mysql::PKT_OK);
    var empty_mp = sql::Params { .. };
    assert(mysql::query_ctx(myc, live_ctx, "SELECT 1", empty_mp, mrep) && mrep[0] == mysql::PKT_OK);
    // Server drops connection mid-query_ctx -> auto-closes client
    assert(!mysql::query_ctx(myc, live_ctx, "SELECT 2", empty_mp, mrep));
    assert(!mysql::is_connected(myc) && !myc.use_tls);
    print("mysql_tls_ctx: ok");

    // 3. Redis over TLS 1.3 + exec_ctx + Pub/Sub
    assert(redis::redis_effective_timeout_ms(5000, false, 0) == 5000);
    assert(redis::redis_effective_timeout_ms(5000, true, 0) == 0);
    assert(redis::redis_effective_timeout_ms(5000, true, 300) == 300);
    var rdc = redis::Client { .. };
    assert(!redis::connect_tls(rdc, "127.0.0.1", port, "", 5000));
    assert(redis::connect_tls(rdc, "127.0.0.1", port, ca_der[..], 5000));
    assert(redis::is_connected(rdc) && rdc.use_tls);
    assert(redis::ping(rdc));
    var rwire: u8[>..]        = [];
    var rargs: const u8[:][3] = ["SET", "k", "v"];
    resp::encode_cmd(rargs[..], rwire);
    var rf = resp::RespFrame { .. };
    var rval: u8[>..] = [];
    assert(!redis::exec_ctx(rdc, canceled_ctx, rwire[..], rf, rval));
    assert(redis::exec_ctx(rdc, live_ctx, rwire[..], rf, rval) && rval[..] == "OK");
    assert(!redis::subscribe(rdc, ""));
    assert(redis::subscribe(rdc, "events"));
    var pch: u8[>..] = [];
    var ppl: u8[>..] = [];
    assert(!redis::read_pubsub_ctx(rdc, canceled_ctx, pch, ppl));
    assert(redis::read_pubsub_ctx(rdc, live_ctx, pch, ppl) && pch[..] == "events" && ppl[..] == "hello");
    // Short deadline expires during exec_ctx -> auto-closes client
    var short_ctx = context::Context { .. };
    context::with_timeout(bg, 25, short_ctx);
    assert(!redis::exec_ctx(rdc, short_ctx, rwire[..], rf, rval));
    context::free_ctx(short_ctx);
    redis::close(rdc);
    assert(!redis::is_connected(rdc) && !rdc.use_tls);
    print("redis_tls_ctx: ok");

    // 4. Kafka live TCP client + Produce/Fetch v0 encoders + Context
    assert(kafka::kafka_valid_port(9092) && !kafka::kafka_valid_port(0));
    assert(kafka::kafka_valid_timeout(5000) && !kafka::kafka_valid_timeout(0));
    assert(kafka::kafka_next_corr_id(1) == 2);
    var kw: u8[>..] = [];
    assert(!kafka::encode_produce_v0_req(1, "k", "", 0, 1, 1000, "abc", kw));
    assert(kafka::encode_produce_v0_req(1, "k", "orders", 0, 1, 1000, "abc", kw) && kw.len > 20);
    kw.clear();
    assert(!kafka::encode_fetch_v0_req(2, "k", "", 0, 0, 1024, 100, kw));
    assert(kafka::encode_fetch_v0_req(2, "k", "orders", 0, 0, 1024, 100, kw) && kw.len > 20);
    var kc = kafka::Client { .. };
    assert(!kafka::connect(kc, "127.0.0.1", 0, 1000));
    assert(kafka::connect(kc, "127.0.0.1", port, 5000) && kafka::is_connected(kc));
    var kbody: u8[>..] = [];
    assert(!kafka::api_versions_ctx(kc, canceled_ctx, "klang", kbody));
    assert(kafka::api_versions_ctx(kc, live_ctx, "klang", kbody) && kbody.len == 2);
    assert(kafka::metadata_ctx(kc, live_ctx, "klang", "orders", kbody) && kbody.len == 4);
    kafka::close(kc);
    assert(!kafka::is_connected(kc));
    print("kafka_client_ctx: ok");

    context::free_ctx(canceled_ctx);
    context::free_ctx(live_ctx);
    context::free_ctx(bg);
    thread_wait(tid);
    net::close(lst);
}
