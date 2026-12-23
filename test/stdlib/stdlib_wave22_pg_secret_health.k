// no-jit — uses thread_spawn for live loopback TCP PostgreSQL v3 mock server
// Wave 22 E2E test: GA-1 live TCP PostgreSQL client (`net.pg` with trust auth,
// RFC 7677 SCRAM-SHA-256 auth, Simple Query, Extended Query Parse/Bind/Execute/Sync,
// Close, SQLSTATE error handling), GA-4 zero-leak `security.secret` + key rotation,
// and `http.health` Kubernetes liveness/readiness probe registry.

import std;
import crypto;
import net;
import net.pgwire;
import net.pg;
import security.secret;
import http.health;
import diag.audit;

fn push_auth_msg(kind: u32, extra: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    pgwire::push_be32(kind, body);
    if extra.len > 0 { body.append(extra); }
    pgwire::encode_tagged(pgwire::PG_MSG_AUTH, body[..], out);
}

fn push_ready_msg(tx: u8, out: u8[>..]&) {
    var body: u8[1] = [tx];
    pgwire::encode_tagged(pgwire::PG_MSG_READY, body[..], out);
}

fn push_error_msg(code: const u8[:], msg: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    body.push('S'); body.append("ERROR"); body.push(0);
    body.push('C'); body.append(code); body.push(0);
    body.push('M'); body.append(msg); body.push(0);
    body.push(0);
    pgwire::encode_tagged(pgwire::PG_MSG_ERROR, body[..], out);
}

fn push_data_row_2(col0: const u8[:], col1_null: bool, col1: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    pgwire::push_be16(2, body);
    pgwire::push_be32(col0.len as! u32, body);
    body.append(col0);
    if col1_null {
        pgwire::push_be32(0xFFFFFFFF, body);
    } else {
        pgwire::push_be32(col1.len as! u32, body);
        body.append(col1);
    }
    pgwire::encode_tagged(pgwire::PG_MSG_ROW, body[..], out);
}

// Worker thread running a mock PostgreSQL v3 server on accepted loopback connections:
// conn 0: trust auth -> simple query (2 rows w/ NULL) -> extended query -> close_stmt -> error query
// conn 1: full RFC 7677 SCRAM-SHA-256 handshake -> simple query
// conn 2: trust auth startup ErrorResponse
// conn 3: scram auth startup ErrorResponse
thread_fn mock_pg_server(lst: i64) {
    var rx: u8[>..] = [];
    var tx: u8[>..] = [];

    // Conn 0: Trust auth + Simple Query + Extended Query + Close + ErrorResponse
    let s0 = net::accept(lst, 5000);
    if s0 > 0 {
        rx.clear();
        let _ = net::read(s0, rx, 4096); // StartupMessage
        tx.clear();
        push_auth_msg(pgwire::PG_AUTH_OK as! u32, "", tx);
        push_ready_msg('I', tx);
        let _ = net::write_all(s0, tx[..]);

        // Query 1: Simple Query returning 2 rows (row 0 has NULL col 1, row 1 has "42")
        rx.clear();
        let _ = net::read(s0, rx, 4096);
        tx.clear();
        push_data_row_2("alice", true, "", tx);
        push_data_row_2("bob", false, "42", tx);
        pgwire::encode_tagged('C', "SELECT 2\x00", tx);
        push_ready_msg('I', tx);
        let _ = net::write_all(s0, tx[..]);

        // Query 2: Extended Query (Parse + Bind + Execute + Sync)
        rx.clear();
        let _ = net::read(s0, rx, 4096);
        tx.clear();
        pgwire::encode_tagged('1', "", tx); // ParseComplete
        pgwire::encode_tagged('2', "", tx); // BindComplete
        push_data_row_2("prepared", false, "ok", tx);
        pgwire::encode_tagged('C', "SELECT 1\x00", tx);
        push_ready_msg('T', tx);
        let _ = net::write_all(s0, tx[..]);

        // Query 3: Close statement + Sync
        rx.clear();
        let _ = net::read(s0, rx, 4096);
        tx.clear();
        pgwire::encode_tagged('3', "", tx); // CloseComplete
        push_ready_msg('I', tx);
        let _ = net::write_all(s0, tx[..]);

        // Query 4: ErrorResponse SQLSTATE 23505
        rx.clear();
        let _ = net::read(s0, rx, 4096);
        tx.clear();
        push_error_msg("23505", "duplicate key", tx);
        push_ready_msg('E', tx);
        let _ = net::write_all(s0, tx[..]);

        rx.clear();
        let _ = net::read(s0, rx, 4096); // Terminate ('X')
        net::close(s0);
    }

    // Conn 1: Full RFC 7677 §3 SCRAM-SHA-256 live TCP handshake
    let s1 = net::accept(lst, 5000);
    if s1 > 0 {
        rx.clear();
        let _ = net::read(s1, rx, 4096); // StartupMessage
        tx.clear();
        push_auth_msg(pgwire::PG_AUTH_SASL as! u32, "SCRAM-SHA-256\x00\x00", tx);
        let _ = net::write_all(s1, tx[..]);

        rx.clear();
        let _ = net::read(s1, rx, 4096); // SASLInitialResponse
        tx.clear();
        push_auth_msg(
            pgwire::PG_AUTH_SASL_CONT as! u32,
            "r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096",
            tx,
        );
        let _ = net::write_all(s1, tx[..]);

        rx.clear();
        let _ = net::read(s1, rx, 4096); // SASLResponse
        tx.clear();
        push_auth_msg(pgwire::PG_AUTH_SASL_FINAL as! u32, "v=6rriTRBi23WpRR/wtup+mMhUZUn/dB5nLTJRsjl95G4=", tx);
        push_auth_msg(pgwire::PG_AUTH_OK as! u32, "", tx);
        push_ready_msg('I', tx);
        let _ = net::write_all(s1, tx[..]);

        rx.clear();
        let _ = net::read(s1, rx, 4096); // Terminate ('X')
        net::close(s1);
    }

    // Conn 2: Trust startup ErrorResponse
    let s2 = net::accept(lst, 5000);
    if s2 > 0 {
        rx.clear();
        let _ = net::read(s2, rx, 4096);
        tx.clear();
        push_error_msg("28P01", "invalid password", tx);
        let _ = net::write_all(s2, tx[..]);
        net::close(s2);
    }

    // Conn 3: SCRAM startup ErrorResponse
    let s3 = net::accept(lst, 5000);
    if s3 > 0 {
        rx.clear();
        let _ = net::read(s3, rx, 4096);
        tx.clear();
        push_error_msg("28000", "auth rejected", tx);
        let _ = net::write_all(s3, tx[..]);
        net::close(s3);
    }
}

fn test_pg_loopback_client() {
    var cli = pg::Client { .. };
    var rows = pg::ResultRows { .. };
    assert(!pg::is_connected(cli));
    assert(!pg::connect_trust(cli, "127.0.0.1", 0, "u", "d", 1000));
    assert(!pg::connect_trust(cli, "127.0.0.1", 5432, "u", "d", 0));
    assert(!pg::connect_trust(cli, "127.0.0.1", 1, "u", "d", 50));
    assert(!pg::connect_scram(cli, "127.0.0.1", 5432, "", "pw", "d", "n", 1000));
    assert(!pg::connect_scram(cli, "127.0.0.1", 0, "u", "pw", "d", "n", 1000));
    assert(!pg::query_simple(cli, "SELECT 1", rows));
    var empty_p: const u8[:][0] = [];
    assert(!pg::exec_prepared(cli, "s1", "SELECT 1", empty_p[..], rows));
    assert(!pg::close_stmt(cli, "s1"));
    var dtag:   u8      = 0;
    var dframe: u8[>..] = [];
    assert(!pg::read_msg(cli, dtag, dframe));

    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    let port = net::local_port(lst);
    assert(port > 0);
    let tid = thread_spawn(mock_pg_server, lst);

    // 1. Trust connect + Simple Query + Extended Query + Close + ErrorResponse
    assert(pg::connect_trust(cli, "127.0.0.1", port, "postgres", "app", 5000));
    assert(pg::is_connected(cli) && cli.tx_status == 'I');

    assert(pg::query_simple(cli, "SELECT name, age FROM users", rows));
    assert(pg::rows_count(rows) == 2);
    var is_null = false;
    var fval: u8[>..] = [];
    assert(pg::row_field(rows, 0, 0, is_null, fval) && !is_null && fval[..] == "alice");
    assert(pg::row_field(rows, 0, 1, is_null, fval) && is_null && fval.len == 0);
    assert(pg::row_field(rows, 1, 1, is_null, fval) && !is_null && fval[..] == "42");
    assert(!pg::row_field(rows, 5, 0, is_null, fval));
    assert(!pg::row_field(rows, 0, 9, is_null, fval));

    var params: const u8[:][1] = ["alice"];
    assert(pg::exec_prepared(cli, "s1", "SELECT $1", params[..], rows));
    assert(pg::rows_count(rows) == 1 && cli.tx_status == 'T');
    assert(pg::row_field(rows, 0, 0, is_null, fval) && fval[..] == "prepared");

    assert(pg::close_stmt(cli, "s1") && cli.tx_status == 'I');

    assert(!pg::query_simple(cli, "INSERT DUP", rows));
    assert(cli.last_err_code[..] == "23505" && cli.last_err_msg[..] == "duplicate key" && cli.tx_status == 'E');
    pg::close(cli);
    assert(!pg::is_connected(cli));

    // 2. Full RFC 7677 §3 SCRAM-SHA-256 live TCP connect
    assert(pg::connect_scram(cli, "127.0.0.1", port, "user", "pencil", "app", "rOprNGfwEbeRWgbNEkqO", 5000));
    assert(pg::is_connected(cli) && cli.tx_status == 'I');
    pg::close(cli);

    // 3. Startup ErrorResponse handling (trust + scram)
    assert(!pg::connect_trust(cli, "127.0.0.1", port, "bad", "app", 5000));
    assert(cli.last_err_code[..] == "28P01" && cli.last_err_msg[..] == "invalid password");
    assert(!pg::connect_scram(cli, "127.0.0.1", port, "bad", "pw", "app", "n1", 5000));
    assert(cli.last_err_code[..] == "28000" && cli.last_err_msg[..] == "auth rejected");

    thread_wait(tid);
    net::close(lst);
    print("pg_loopback_scram: ok");
}

fn test_secret_and_keyring() {
    var s = secret::SecretBuf { .. };
    assert(secret::is_empty(s));
    assert(!secret::ct_equals(s, "x"));
    assert(!secret::init(s, "", 1));
    assert(!secret::init(s, "abc", 0));

    // Redact on empty secret
    var rbuf: u8[>..] = [];
    secret::redact(s, rbuf);
    assert(rbuf[..] == "***[0B]");

    // Short secret (len=3 -> vis=0)
    assert(secret::init(s, "abc", 1));
    assert(secret::len(s) == 3 && !secret::is_empty(s));
    rbuf.clear();
    secret::redact(s, rbuf, 4);
    assert(rbuf[..] == "***[3B]");

    // Long secret (len=20 -> vis=4)
    assert(secret::init(s, "sk_live_0123456789ab", 2));
    assert(secret::ct_equals(s, "sk_live_0123456789ab"));
    assert(!secret::ct_equals(s, "sk_live_0123456789ac"));
    rbuf.clear();
    secret::redact(s, rbuf, 4);
    assert(rbuf[..] == "sk_l***[20B]");

    // Subkey derivation
    var dk1: u8[>..] = [];
    var dk2: u8[>..] = [];
    assert(!secret::derive_subkey(s, "", 1, dk1));
    assert(secret::derive_subkey(s, "jwt-signing", 1, dk1) && dk1.len == 32);
    assert(secret::derive_subkey(s, "jwt-signing", 2, dk2) && dk2.len == 32);
    assert(dk1[..] != dk2[..]);

    secret::wipe(s);
    assert(secret::is_empty(s) && s.epoch == 0);

    // KeyRing epoch rotation + verification against active & previous epoch
    var kr = secret::KeyRing { .. };
    assert(!secret::keyring_rotate(kr, ""));
    assert(!secret::keyring_verify_mac(kr, 1, "msg", dk1[..]));
    assert(secret::keyring_rotate(kr, "key-v1") && kr.active_epoch == 1);
    let mac1 = crypto::hmac_sha256("key-v1", "payload");
    assert(secret::keyring_verify_mac(kr, 1, "payload", mac1[..]));

    assert(secret::keyring_rotate(kr, "key-v2") && kr.active_epoch == 2 && kr.has_prev);
    let mac2 = crypto::hmac_sha256("key-v2", "payload");
    assert(secret::keyring_verify_mac(kr, 2, "payload", mac2[..]));
    assert(secret::keyring_verify_mac(kr, 1, "payload", mac1[..])); // previous epoch accepted
    assert(!secret::keyring_verify_mac(kr, 0, "payload", mac1[..])); // stale epoch rejected

    assert(secret::keyring_rotate(kr, "key-v3") && kr.active_epoch == 3);
    assert(!secret::keyring_verify_mac(kr, 1, "payload", mac1[..])); // evicted epoch 1 rejected
    assert(secret::keyring_verify_mac(kr, 2, "payload", mac2[..]));
    secret::keyring_wipe_all(kr);
    assert(kr.active_epoch == 0 && !kr.has_prev);
    print("security_secret: ok");
}

fn test_http_health() {
    var reg = health::Registry { .. };
    assert(health::check_count(reg) == 0);
    assert(health::overall_status(reg) == health::STATUS_UP);
    assert(health::http_status(reg, false) == 200);
    assert(!health::set_check(reg, "", health::STATUS_UP));
    assert(!health::set_check(reg, "db", 9));

    assert(health::set_check(reg, "db", health::STATUS_UP, "ok"));
    assert(health::set_check(reg, "cache", health::STATUS_DEGRADED, "high \"latency\"\nretry\\1\r\t"));
    assert(health::check_count(reg) == 2);
    assert(health::overall_status(reg) == health::STATUS_DEGRADED);
    assert(health::http_status(reg, false) == 200);
    assert(health::http_status(reg, true) == 503);

    // Update existing check to DOWN -> both probes 503 (longer, then in-place shorter/equal)
    assert(health::set_check(reg, "db", health::STATUS_DOWN, "timeout"));
    let pool_after_grow = reg.detail_pool.len;
    assert(health::set_check(reg, "db", health::STATUS_DOWN, "down"));
    assert(reg.detail_pool.len == pool_after_grow);
    assert(health::set_check(reg, "db", health::STATUS_DOWN, "timeout"));
    assert(health::check_count(reg) == 2);
    assert(health::overall_status(reg) == health::STATUS_DOWN);
    assert(health::http_status(reg, false) == 503);

    var js: u8[>..] = [];
    health::format_json(reg, js);
    assert(js[..] == "{\"status\":\"down\",\"checks\":[{\"name\":\"db\",\"status\":\"down\",\"detail\":\"timeout\"},{\"name\":\"cache\",\"status\":\"degraded\",\"detail\":\"high \\\"latency\\\"\\nretry\\\\1\\r\\t\"}]}");
    print("http_health: ok");
}

fn test_diag_audit() {
    assert(audit::audit_valid_index(0, 1));
    assert(!audit::audit_valid_index(1, 1));
    var log = audit::AuditLog { .. };
    var head: u8[>..] = [];
    assert(!audit::head_hash_hex(log, head));
    assert(audit::verify_chain(log));
    assert(audit::append(log, 0, "", "login", "auth") == -1);
    assert(audit::append(log, 0, "alice", "", "auth") == -1);

    assert(audit::append(log, 0, "alice", "login", "session/1") == 1);
    assert(audit::append(log, -5, "bob", "delete", "doc/9") == 2);
    assert(audit::append(log, 1700000000, "carol", "rotate", "key/2") == 3);
    assert(audit::entry_count(log) == 3);
    assert(audit::head_hash_hex(log, head) && head.len == 64);
    assert(audit::verify_chain(log));

    var jl: u8[>..] = [];
    audit::export_jsonl(log, jl);
    assert(jl.len > 200);

    // Tamper detection: flip 1 bit in entry 1's timestamp -> verify_chain MUST fail!
    log.timestamps[1] = 999;
    assert(!audit::verify_chain(log));
    log.timestamps[1] = -5;
    assert(audit::verify_chain(log));

    // Sequence tamper detection
    log.seqs[0] = 99;
    assert(!audit::verify_chain(log));
    log.seqs[0] = 1;

    // Truncated hashes detection
    log.hashes.pop_n(1);
    assert(!audit::verify_chain(log));
    print("diag_audit: ok");
}

fn main() {
    test_pg_loopback_client();
    test_secret_and_keyring();
    test_http_health();
    test_diag_audit();
}
