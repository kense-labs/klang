// no-jit — uses thread_spawn for live loopback TCP MySQL 8 mock server
// Wave 26 E2E test (209 pure-K stdlib modules / 86 verified):
// live TCP `net.mysql` client (HandshakeV10 -> HandshakeResponse41 -> OK/ERR,
// PING, QUERY, QUIT), `net.pool_mgr`, `http.webhook`, and `diag.watchdog`.

import std;
import net;
import net.mysql;
import net.pool_mgr;
import http.webhook;
import diag.watchdog;

fn build_handshake_v10_pkt(out: u8[>..]&) {
    var pl: u8[>..] = [];
    pl.push(10);
    pl.append("8.0.36"); pl.push(0);
    pl.push(7); pl.push(0); pl.push(0); pl.push(0);
    pl.append("12345678");
    pl.push(0);
    for _ in 18 { pl.push(0); }
    pl.append("abcdefghijkl"); pl.push(0);
    pl.append("caching_sha2_password"); pl.push(0);
    out.clear();
    let _ = mysql::encode_packet(0, pl[..], out);
}

fn build_ok_pkt(seq: u8, out: u8[>..]&) {
    var pl: u8[7] = [mysql::PKT_OK, 0, 0, 2, 0, 0, 0];
    out.clear();
    let _ = mysql::encode_packet(seq, pl[..], out);
}

fn build_err_pkt(seq: u8, lo: u8, hi: u8, state_and_msg: const u8[:], out: u8[>..]&) {
    var pl: u8[>..] = [];
    pl.push(mysql::PKT_ERR);
    pl.push(lo); pl.push(hi);
    pl.append(state_and_msg);
    out.clear();
    let _ = mysql::encode_packet(seq, pl[..], out);
}

thread_fn mock_mysql_server(lst: i64) {
    var rx: u8[>..] = [];
    var tx: u8[>..] = [];

    // Conn 0: HandshakeV10 -> Auth OK -> COM_PING OK -> COM_QUERY OK -> COM_QUERY ERR -> COM_QUIT
    let s0 = net::accept(lst, 5000);
    if s0 > 0 {
        build_handshake_v10_pkt(tx);
        let _ = net::write_all(s0, tx[..]);

        rx.clear();
        let _ = net::read(s0, rx, 4096); // HandshakeResponse41
        // Exercise MySQL 8.4 caching_sha2_password AuthMoreData 0x01 0x03 (fast-auth ok) -> OK
        var fast_ok: u8[2] = [0x01, 0x03];
        tx.clear();
        let _ = mysql::encode_packet(2, fast_ok[..], tx);
        let _ = net::write_all(s0, tx[..]);
        build_ok_pkt(3, tx);
        let _ = net::write_all(s0, tx[..]);

        rx.clear();
        let _ = net::read(s0, rx, 4096); // COM_PING
        build_ok_pkt(1, tx);
        let _ = net::write_all(s0, tx[..]);

        rx.clear();
        let _ = net::read(s0, rx, 4096); // COM_QUERY #1 (OK)
        build_ok_pkt(1, tx);
        let _ = net::write_all(s0, tx[..]);

        rx.clear();
        let _ = net::read(s0, rx, 4096); // COM_QUERY #2 (ERR 1046)
        build_err_pkt(1, 0x16, 0x04, "#3D000No database selected", tx);
        let _ = net::write_all(s0, tx[..]);

        rx.clear();
        let _ = net::read(s0, rx, 4096); // COM_QUIT
        net::close(s0);
    }

    // Conn 1: HandshakeV10 -> Auth ERR 1045 (Access denied)
    let s1 = net::accept(lst, 5000);
    if s1 > 0 {
        build_handshake_v10_pkt(tx);
        let _ = net::write_all(s1, tx[..]);

        rx.clear();
        let _ = net::read(s1, rx, 4096); // HandshakeResponse41
        build_err_pkt(2, 0x15, 0x04, "#28000Access denied", tx);
        let _ = net::write_all(s1, tx[..]);
        net::close(s1);
    }
}

fn test_mysql_loopback_client() {
    var cli = mysql::Client { .. };
    var reply: u8[>..] = [];
    assert(!mysql::is_connected(cli));
    assert(!mysql::connect(cli, "127.0.0.1", 0, "root", "pw", "app", 1000));
    assert(!mysql::connect(cli, "127.0.0.1", 3306, "root", "pw", "app", 0));
    assert(!mysql::connect(cli, "127.0.0.1", 1, "root", "pw", "app", 50));
    assert(!mysql::ping(cli));
    assert(!mysql::query(cli, "SELECT 1", reply));
    assert(!mysql::read_packet(cli, reply));
    var tmp: u8[>..] = [];
    assert(!mysql::encode_handshake_resp41("", "", "", "", tmp));

    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    let port = net::local_port(lst);
    let tid = thread_spawn(mock_mysql_server, lst);

    // 1. Live connect + ping + query OK + query ERR + close
    assert(mysql::connect(cli, "127.0.0.1", port, "root", "secret", "app", 5000));
    assert(mysql::is_connected(cli) && cli.server_ver[..] == "8.0.36");
    assert(mysql::ping(cli));
    assert(mysql::query(cli, "SELECT 1", reply) && reply[0] == mysql::PKT_OK);
    assert(!mysql::query(cli, "SELECT * FROM nope", reply));
    assert(cli.last_err_code == 1046 && cli.last_err_state[..] == "3D000");
    mysql::close(cli);
    assert(!mysql::is_connected(cli));

    // 2. Auth rejection (ERR 1045)
    assert(!mysql::connect(cli, "127.0.0.1", port, "bad", "wrong", "", 5000));
    assert(!mysql::is_connected(cli) && cli.last_err_code == 1045 && cli.last_err_state[..] == "28000");

    thread_wait(tid);
    net::close(lst);
    print("mysql_loopback: ok");
}

fn test_pool_mgr() {
    let p_def = pool_mgr::init(0, 5); // fallback to 16/8
    assert(p_def.max_conns == 16 && p_def.max_idle == 8);

    var p = pool_mgr::init(2, 1);
    assert(pool_mgr::utilization_bps(p) == 0);
    assert(!pool_mgr::release(p, true)); // nothing active
    assert(pool_mgr::evict_idle(p, 1) == 0);

    assert(pool_mgr::try_acquire(p) == 2); // new conn #1
    assert(pool_mgr::utilization_bps(p) == 5000);
    assert(pool_mgr::try_acquire(p) == 2); // new conn #2
    assert(pool_mgr::utilization_bps(p) == 10000);
    assert(pool_mgr::try_acquire(p) == 0); // full!

    assert(pool_mgr::release(p, true));     // parked in idle (idle=1)
    assert(!pool_mgr::release(p, true));    // max_idle=1 reached -> closed!
    assert(pool_mgr::try_acquire(p) == 1);  // reused from idle!
    assert(!pool_mgr::release(p, false));   // unhealthy -> closed!

    assert(pool_mgr::try_acquire(p) == 2);
    assert(pool_mgr::release(p, true));
    assert(pool_mgr::evict_idle(p, 5) == 1 && p.idle == 0);
    print("net_pool_mgr: ok");
}

fn test_webhook() {
    var hdr: u8[>..] = [];
    assert(!webhook::sign_header("", 1700000000, "{}", hdr));
    assert(!webhook::sign_header("whsec_123", -1, "{}", hdr));

    // Exercise ts==0 branch in append_dec
    assert(webhook::sign_header("whsec_123", 0, "ping", hdr));
    assert(webhook::verify_header("whsec_123", hdr[..], "ping", 0, 300));

    let payload = "{\"event\":\"invoice.paid\",\"id\":\"inv_42\"}";
    assert(webhook::sign_header("whsec_prod_key", 1700000100, payload, hdr));
    assert(webhook::verify_header("whsec_prod_key", hdr[..], payload, 1700000200, 300));

    // Anti-replay expiry, payload tamper, wrong secret, malformed header
    assert(!webhook::verify_header("whsec_prod_key", hdr[..], payload, 1700000900, 300));
    assert(!webhook::verify_header("whsec_prod_key", hdr[..], "{\"tampered\":1}", 1700000200, 300));
    assert(!webhook::verify_header("wrong_secret", hdr[..], payload, 1700000200, 300));
    assert(!webhook::verify_header("", hdr[..], payload, 1700000200, 300));
    assert(!webhook::verify_header("whsec_prod_key", "t=abc,v1=00", payload, 1700000200, 300));
    assert(!webhook::verify_header("whsec_prod_key", "v1=short", payload, 1700000200, 300));
    assert(!webhook::verify_header("whsec_prod_key", "t=,v1=00", payload, 1700000200, 300));
    print("http_webhook: ok");
}

fn test_watchdog() {
    assert(watchdog::wd_remaining_ms(1000, 800, 500) == 300);
    assert(watchdog::wd_remaining_ms(2000, 800, 500) == 0);

    var wd = watchdog::Watchdog { .. };
    assert(!watchdog::register(wd, "", 1000, 0));
    assert(!watchdog::register(wd, "w1", 0, 0));
    assert(!watchdog::heartbeat(wd, "missing", 100));
    assert(!watchdog::heartbeat(wd, "w1", -1));
    assert(watchdog::expired_count(wd, -1) == 0);

    assert(watchdog::register(wd, "reactor", 500, 1000));
    assert(watchdog::register(wd, "pg-pool", 1000, 1000));
    assert(watchdog::register(wd, "reactor", 600, 1100)); // update in place
    assert(watchdog::task_count(wd) == 2);
    assert(watchdog::expired_count(wd, 1600) == 0);

    assert(watchdog::heartbeat(wd, "reactor", 1600));
    assert(watchdog::expired_count(wd, 2100) == 1); // pg-pool expired (2100 > 2000), reactor alive (2100 <= 2200)
    print("diag_watchdog: ok");
}

fn main() {
    test_mysql_loopback_client();
    test_pool_mgr();
    test_webhook();
    test_watchdog();
}
