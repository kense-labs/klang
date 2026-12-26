// Wave 30 E2E & 100%-coverage test for v1.1 middleware & PKI features:
// 1. PostgreSQL wire v3 COPY IN / COPY OUT streaming (`net.pgwire` + `net.pg`)
// 2. Redis Cluster (`hash_slot`, `parse_redirect`, `exec_cluster` MOVED/ASK) & Sentinel (`net.redis`)
// 3. TLS 1.3 OCSP Stapling (`status_request` 0x0005 + `client_handshake_ocsp_async`) & P-256 server key_share fallback (`tls`)

import std;
import net;
import net.pgwire;
import net.pg;
import net.resp;
import net.redis;
import crypto;
import crypto.x509;
import crypto.ocsp;
import time;
import tls;

// ---- Helpers for loopback mock servers ----

fn pg_push_be32(v: u32, out: u8[>..]&) {
    out.push(((v >> 24) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn pg_push_msg(tag: u8, body: const u8[:], out: u8[>..]&) {
    out.push(tag);
    pg_push_be32((4 + body.len) as! u32, out);
    if body.len > 0 { out.append(body); }
}

fn pg_push_ready(out: u8[>..]&) {
    let z: u8[1] = ['I'];
    pg_push_msg(pgwire::PG_MSG_READY, z[..], out);
}

fn pg_push_err(code: const u8[:], msg: const u8[:], out: u8[>..]&) {
    var b: u8[>..] = [];
    b.push('S'); b.append("ERROR"); b.push(0);
    b.push('C'); b.append(code); b.push(0);
    b.push('M'); b.append(msg); b.push(0);
    b.push(0);
    pg_push_msg(pgwire::PG_MSG_ERROR, b[..], out);
}

fn pg_push_copy_resp(tag: u8, fmt: u8, ncols: u16, out: u8[>..]&) {
    var b: u8[>..] = [];
    b.push(fmt);
    b.push(((ncols >> 8) & 0xff) as! u8);
    b.push((ncols & 0xff) as! u8);
    for _ in 0..(ncols as i64) {
        b.push(0);
        b.push(fmt);
    }
    pg_push_msg(tag, b[..], out);
}

fn test_pg_copy_wire_and_e2e() {
    assert(pgwire::pg_valid_copy_format(0));
    assert(pgwire::pg_valid_copy_format(1));
    assert(!pgwire::pg_valid_copy_format(2));
    assert(pgwire::pg_copy_data_len(0) == 4);
    assert(pgwire::pg_copy_data_len(12) == 16);

    var wire: u8[>..] = [];
    pgwire::encode_copy_data("row1\n", wire);
    pgwire::encode_copy_data("", wire);
    pgwire::encode_copy_done(wire);
    pgwire::encode_copy_fail("aborted", wire);
    pgwire::encode_copy_fail("", wire);

    let m0 = pgwire::decode_msg(wire[..], 0);
    assert(m0.ok && m0.tag == pgwire::PG_MSG_COPY_DATA && m0.body_len == 5);
    let m1 = pgwire::decode_msg(wire[..], m0.next_pos);
    assert(m1.ok && m1.tag == pgwire::PG_MSG_COPY_DATA && m1.body_len == 0);
    let m2 = pgwire::decode_msg(wire[..], m1.next_pos);
    assert(m2.ok && m2.tag == pgwire::PG_MSG_COPY_DONE && m2.body_len == 0);
    let m3 = pgwire::decode_msg(wire[..], m2.next_pos);
    assert(m3.ok && m3.tag == pgwire::PG_MSG_COPY_FAIL && m3.body_len == 8);
    let m4 = pgwire::decode_msg(wire[..], m3.next_pos);
    assert(m4.ok && m4.tag == pgwire::PG_MSG_COPY_FAIL && m4.body_len == 1);

    var cr_ok: u8[>..] = [];
    pg_push_copy_resp(pgwire::PG_MSG_COPY_IN, 0, 2, cr_ok);
    let cm = pgwire::decode_msg(cr_ok[..], 0);
    var fmt:   u8  = 9;
    var ncols: i64 = -1;
    assert(pgwire::parse_copy_response(cr_ok[..], cm, fmt, ncols));
    assert(fmt == 0 && ncols == 2);

    var cr_bad_tag: u8[>..] = [];
    pg_push_ready(cr_bad_tag);
    assert(!pgwire::parse_copy_response(cr_bad_tag[..], pgwire::decode_msg(cr_bad_tag[..], 0), fmt, ncols));

    var cr_bad_fmt: u8[>..] = [];
    let bad_fmt_body: u8[3] = [2, 0, 0];
    pg_push_msg(pgwire::PG_MSG_COPY_IN, bad_fmt_body[..], cr_bad_fmt);
    assert(!pgwire::parse_copy_response(cr_bad_fmt[..], pgwire::decode_msg(cr_bad_fmt[..], 0), fmt, ncols));

    var cr_bad_len: u8[>..] = [];
    let bad_len_body: u8[3] = [0, 0, 2];
    pg_push_msg(pgwire::PG_MSG_COPY_OUT, bad_len_body[..], cr_bad_len);
    assert(!pgwire::parse_copy_response(cr_bad_len[..], pgwire::decode_msg(cr_bad_len[..], 0), fmt, ncols));

    var disc = pg::Client { .. };
    assert(!pg::copy_in_start(disc, "COPY t FROM STDIN", fmt, ncols));
    assert(!pg::copy_in_data(disc, "a\n"));
    assert(!pg::copy_in_done(disc));
    assert(!pg::copy_in_fail(disc, "nope"));
    assert(!pg::copy_out_start(disc, "COPY t TO STDOUT", fmt, ncols));
    var chunk: u8[>..] = [];
    var done = false;
    assert(!pg::copy_out_read(disc, chunk, done));

    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd > 0);
    let port = net::local_port(lfd);
    let cfd = net::connect_tcp("127.0.0.1", port, 2000);
    assert(cfd > 0);
    let sfd = net::accept(lfd, 2000);
    assert(sfd > 0);
    let _ = net::set_timeout(cfd, 2000, 2000);
    let _ = net::set_timeout(sfd, 2000, 2000);

    var c = pg::Client { .. };
    c.fd = cfd;

    // COPY IN happy path
    var srv_out: u8[>..] = [];
    pg_push_copy_resp(pgwire::PG_MSG_COPY_IN, 0, 2, srv_out);
    assert(net::write_all(sfd, srv_out[..]));
    assert(pg::copy_in_start(c, "COPY items FROM STDIN", fmt, ncols));
    assert(fmt == 0 && ncols == 2);
    assert(pg::copy_in_data(c, "1\talpha\n"));
    assert(pg::copy_in_data(c, "2\tbeta\n"));

    srv_out.clear();
    pg_push_msg(pgwire::PG_MSG_CMD, "COPY 2\0", srv_out);
    pg_push_ready(srv_out);
    assert(net::write_all(sfd, srv_out[..]));
    assert(pg::copy_in_done(c));
    var srx: u8[>..] = [];
    assert(net::read(sfd, srx, 4096) > 0);

    // COPY IN abort via copy_in_fail
    srv_out.clear();
    pg_push_copy_resp(pgwire::PG_MSG_COPY_IN, 1, 1, srv_out);
    assert(net::write_all(sfd, srv_out[..]));
    assert(pg::copy_in_start(c, "COPY items FROM STDIN BINARY", fmt, ncols));
    assert(fmt == 1 && ncols == 1);
    srv_out.clear();
    pg_push_err("57014", "copy canceled", srv_out);
    pg_push_ready(srv_out);
    assert(net::write_all(sfd, srv_out[..]));
    assert(pg::copy_in_fail(c, "user abort"));
    assert(c.last_err_code[..] == "57014");
    srx.clear();
    let _ = net::read(sfd, srx, 4096);

    // COPY IN start rejected with backend ErrorResponse
    srv_out.clear();
    pg_push_err("42P01", "no such table", srv_out);
    pg_push_ready(srv_out);
    assert(net::write_all(sfd, srv_out[..]));
    assert(!pg::copy_in_start(c, "COPY missing FROM STDIN", fmt, ncols));
    assert(c.last_err_code[..] == "42P01");
    srx.clear();
    let _ = net::read(sfd, srx, 4096);

    // COPY OUT happy path
    srv_out.clear();
    pg_push_copy_resp(pgwire::PG_MSG_COPY_OUT, 0, 2, srv_out);
    pg_push_msg(pgwire::PG_MSG_COPY_DATA, "1\talpha\n", srv_out);
    pg_push_msg(pgwire::PG_MSG_COPY_DATA, "", srv_out);
    pg_push_msg(pgwire::PG_MSG_COPY_DONE, "", srv_out);
    pg_push_msg(pgwire::PG_MSG_CMD, "COPY 1\0", srv_out);
    pg_push_ready(srv_out);
    assert(net::write_all(sfd, srv_out[..]));

    assert(pg::copy_out_start(c, "COPY items TO STDOUT", fmt, ncols));
    assert(fmt == 0 && ncols == 2);
    assert(pg::copy_out_read(c, chunk, done) && !done && chunk[..] == "1\talpha\n");
    assert(pg::copy_out_read(c, chunk, done) && !done && chunk.len == 0);
    assert(pg::copy_out_read(c, chunk, done) && done);
    srx.clear();
    let _ = net::read(sfd, srx, 4096);

    // COPY OUT mid-stream ErrorResponse + unexpected tag
    srv_out.clear();
    pg_push_err("XX000", "disk error", srv_out);
    pg_push_ready(srv_out);
    pg_push_msg(pgwire::PG_MSG_CMD, "UNEXPECTED\0", srv_out);
    assert(net::write_all(sfd, srv_out[..]));
    assert(!pg::copy_out_read(c, chunk, done));
    assert(c.last_err_code[..] == "XX000");
    assert(!pg::copy_out_read(c, chunk, done));

    net::close(sfd);
    net::close(lfd);
    assert(!pg::copy_in_start(c, "COPY eof FROM STDIN", fmt, ncols));
    pg::close(c);
}

// ---- Mock Redis Cluster Node-2 & Sentinel thread ----

struct RedisMockArgs {
    l2:       i64    = 0,
    l_sent:   i64    = 0,
    bounce:   u8[64] = [0; 64],
    bounce_n: i64    = 0,
}

thread_fn mock_redis_cluster_node2(a: RedisMockArgs) {
    // 1. MOVED target: reply "$3\r\nbar\r\n"
    let fd1 = net::accept(a.l2, 3000);
    if fd1 > 0 {
        var rx: u8[>..] = [];
        let _ = net::read(fd1, rx, 512);
        let _ = net::write_all(fd1, "$3\r\nbar\r\n");
        net::close(fd1);
    }
    // 2. ASK target: reply "+OK\r\n" to ASKING, then "$3\r\nbaz\r\n"
    let fd2 = net::accept(a.l2, 3000);
    if fd2 > 0 {
        var rx: u8[>..] = [];
        let _ = net::read(fd2, rx, 512);
        let _ = net::write_all(fd2, "+OK\r\n");
        rx.clear();
        let _ = net::read(fd2, rx, 512);
        let _ = net::write_all(fd2, "$3\r\nbaz\r\n");
        net::close(fd2);
    }
    // 3. ASK target rejecting ASKING
    let fd3 = net::accept(a.l2, 3000);
    if fd3 > 0 {
        var rx: u8[>..] = [];
        let _ = net::read(fd3, rx, 512);
        let _ = net::write_all(fd3, "-ERR no asking\r\n");
        net::close(fd3);
    }
    // 4. Hop cap bounce: reply with MOVED again
    let fd4 = net::accept(a.l2, 3000);
    if fd4 > 0 {
        var rx: u8[>..] = [];
        let _ = net::read(fd4, rx, 512);
        let _ = net::write_all(fd4, a.bounce[0..a.bounce_n]);
        net::close(fd4);
    }
    // 5. Sentinel server: reply *2\r\n$9\r\n127.0.0.1\r\n$4\r\n6379\r\n
    let fd5 = net::accept(a.l_sent, 3000);
    if fd5 > 0 {
        var rx: u8[>..] = [];
        let _ = net::read(fd5, rx, 512);
        let _ = net::write_all(fd5, "*2\r\n$9\r\n127.0.0.1\r\n$4\r\n6379\r\n");
        net::close(fd5);
    }
}

fn test_redis_cluster_and_sentinel() {
    assert(redis::redis_crc16_slot(0xffff) == 16383);
    assert(redis::redis_valid_redirect_hops(1));
    assert(redis::redis_valid_redirect_hops(16));
    assert(!redis::redis_valid_redirect_hops(0));
    assert(!redis::redis_valid_redirect_hops(17));

    assert(redis::hash_slot("123456789") == 12739);
    let s1 = redis::hash_slot("{user1000}.following");
    let s2 = redis::hash_slot("{user1000}.followers");
    let s3 = redis::hash_slot("user1000");
    assert(s1 == s2 && s1 == s3 && s1 >= 0 && s1 < 16384);
    assert(redis::hash_slot("foo{}bar") == redis::hash_slot("foo{}bar"));
    assert(redis::hash_slot("foo{bar") >= 0 && redis::hash_slot("foo{bar") < 16384);

    var rk:  i32     = 0;
    var rsl: i64     = -1;
    var rh:  u8[>..] = [];
    var rp:  i32     = 0;
    assert(redis::parse_redirect("MOVED 3999 127.0.0.1:6381", rk, rsl, rh, rp));
    assert(rk == redis::REDIRECT_MOVED && rsl == 3999 && rh[..] == "127.0.0.1" && rp == 6381);
    assert(redis::parse_redirect("ASK 12182 [::1]:6382", rk, rsl, rh, rp));
    assert(rk == redis::REDIRECT_ASK && rsl == 12182 && rh[..] == "::1" && rp == 6382);

    assert(!redis::parse_redirect("ERR syntax error", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED 3999", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED abc 127.0.0.1:6379", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED 16384 127.0.0.1:6379", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED 10 127.0.0.1", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED 10 127.0.0.1:bad", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED 10 127.0.0.1:70000", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED 10 []:6379", rk, rsl, rh, rp));
    assert(!redis::parse_redirect("MOVED 12345678901 127.0.0.1:6379", rk, rsl, rh, rp));

    let l1 = net::listen_tcp("127.0.0.1", 0);
    let l2 = net::listen_tcp("127.0.0.1", 0);
    let ls = net::listen_tcp("127.0.0.1", 0);
    assert(l1 > 0 && l2 > 0 && ls > 0);
    let p1 = net::local_port(l1);
    let p2 = net::local_port(l2);
    let ps = net::local_port(ls);

    var cmd_wire: u8[>..]        = [];
    var cmd_args: const u8[:][2] = ["GET", "k1"];
    resp::encode_cmd(cmd_args[..], cmd_wire);

    var addr2: u8[>..] = [];
    addr2.append("127.0.0.1:");
    resp::append_dec(p2, addr2);

    var moved_err: u8[>..] = [];
    moved_err.append("-MOVED 100 ");
    moved_err.append(addr2[..]);
    moved_err.append("\r\n");

    var ask_err: u8[>..] = [];
    ask_err.append("-ASK 100 ");
    ask_err.append(addr2[..]);
    ask_err.append("\r\n");

    var margs = RedisMockArgs { l2: l2, l_sent: ls, bounce_n: moved_err.len };
    for i in moved_err.len { margs.bounce[i] = moved_err[i]; }
    let tid = thread_spawn(mock_redis_cluster_node2, margs);

    var c = redis::Client { .. };
    var f0 = resp::RespFrame { .. };
    assert(!redis::exec_cluster(c, cmd_wire[..], f0, rh, 0));

    // 1. MOVED redirect -> "bar"
    assert(redis::connect(c, "127.0.0.1", p1, 2000));
    let s1 = net::accept(l1, 2000);
    assert(net::write_all(s1, moved_err[..]));
    var f = resp::RespFrame { .. };
    var v: u8[>..] = [];
    assert(redis::exec_cluster(c, cmd_wire[..], f, v, 3));
    assert(f.kind == resp::RESP_BULK && v[..] == "bar");
    net::close(s1);
    redis::close(c);

    // 2. ASK redirect -> ASKING -> "baz"
    assert(redis::connect(c, "127.0.0.1", p1, 2000));
    let s2_fd = net::accept(l1, 2000);
    assert(net::write_all(s2_fd, ask_err[..]));
    assert(redis::exec_cluster(c, cmd_wire[..], f, v, 3));
    assert(f.kind == resp::RESP_BULK && v[..] == "baz");
    net::close(s2_fd);
    redis::close(c);

    // 3. ASK redirect rejected on ASKING
    assert(redis::connect(c, "127.0.0.1", p1, 2000));
    let s3_fd = net::accept(l1, 2000);
    assert(net::write_all(s3_fd, ask_err[..]));
    assert(!redis::exec_cluster(c, cmd_wire[..], f, v, 3));
    net::close(s3_fd);
    redis::close(c);

    // 4. Non-redirect error + hop cap exceeded
    assert(redis::connect(c, "127.0.0.1", p1, 2000));
    let s4_fd = net::accept(l1, 2000);
    assert(net::write_all(s4_fd, "-WRONGTYPE op\r\n"));
    assert(redis::exec_cluster(c, cmd_wire[..], f, v, 2));
    assert(f.kind == resp::RESP_ERROR && v[..] == "WRONGTYPE op");
    assert(net::write_all(s4_fd, moved_err[..]));
    assert(!redis::exec_cluster(c, cmd_wire[..], f, v, 1));
    net::close(s4_fd);
    redis::close(c);

    // 5. Redirect to closed port fails cleanly
    let closed_l = net::listen_tcp("127.0.0.1", 0);
    let closed_p = net::local_port(closed_l);
    net::close(closed_l);
    var bad_moved: u8[>..] = [];
    bad_moved.append("-MOVED 100 127.0.0.1:");
    resp::append_dec(closed_p, bad_moved);
    bad_moved.append("\r\n");
    assert(redis::connect(c, "127.0.0.1", p1, 1000));
    let s5_fd = net::accept(l1, 2000);
    assert(net::write_all(s5_fd, bad_moved[..]));
    assert(!redis::exec_cluster(c, cmd_wire[..], f, v, 2));
    net::close(s5_fd);
    redis::close(c);

    // 6. Sentinel get-master-addr-by-name
    var mhost: u8[>..] = [];
    var mport: i32     = 0;
    assert(!redis::sentinel_get_master("127.0.0.1", ps, "", mhost, mport, 1000));
    assert(!redis::sentinel_get_master("127.0.0.1", closed_p, "mymaster", mhost, mport, 500));
    assert(redis::sentinel_get_master("127.0.0.1", ps, "mymaster", mhost, mport, 2000));
    assert(mhost[..] == "127.0.0.1" && mport == 6379);

    thread_wait(tid);
    net::close(l1);
    net::close(l2);
    net::close(ls);
}

// ---- Top-level async tasks for TLS 1.3 OCSP Stapling & P-256 fallback ----

async fn tls_ocsp_srv_task(listen_fd: i64, srv_cert: const u8[:], srv_key: const u8[:],
                           ocsp_blob: const u8[:], do_echo: bool) -> bool {
    let sfd = await net::accept_async(listen_fd, 3000);
    if sfd <= 0 { return false; }
    var sch = tls::Channel { .. };
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    let ok = await tls::server_handshake_async(sfd, srv_cert, srv_key, "", sch, cn, org, 3000, ocsp_blob);
    if ok && do_echo {
        var rx: u8[>..] = [];
        if await tls::receive_async(sfd, sch, rx, 2000) {
            let _ = await tls::send_async(sfd, sch, rx[..], 2000);
        }
    }
    net::close(sfd);
    return ok;
}

async fn tls_ocsp_cli_task(p: i32, ca: const u8[:], expected_ocsp: const u8[:], expect_echo: bool) -> bool {
    let cfd = net::connect_tcp("127.0.0.1", p, 2000);
    if cfd <= 0 { return false; }
    var cch = tls::Channel { .. };
    var got_ocsp: u8[>..] = [];
    let ok = await tls::client_handshake_ocsp_async(
        cfd, "localhost", ca, cch, got_ocsp,
        tls::REVOCATION_OCSP_STAPLED, "", "", "", 0, 3000,
    );
    var res = ok;
    if ok && expect_echo {
        res = got_ocsp[..] == expected_ocsp;
        if res && (await tls::send_async(cfd, cch, "ocsp-ok", 2000)) {
            var reply: u8[>..] = [];
            res = (await tls::receive_async(cfd, cch, reply, 2000)) && reply[..] == "ocsp-ok";
        } else {
            res = false;
        }
    }
    net::close(cfd);
    return res;
}

async fn tls_p256_probe_cli_task(p: i32, ch_msg: const u8[:]) -> bool {
    let cfd = net::connect_tcp("127.0.0.1", p, 2000);
    if cfd <= 0 { return false; }
    var rec: u8[>..] = [];
    rec.push(22); rec.push(0x03); rec.push(0x01);
    rec.push(((ch_msg.len >> 8) & 0xff) as! u8);
    rec.push((ch_msg.len & 0xff) as! u8);
    rec.append(ch_msg);
    if !(await net::write_all_async(cfd, rec[..], 2000)) { net::close(cfd); return false; }
    var sh_rec: u8[>..] = [];
    let got = await net::read_async(cfd, sh_rec, 256, 2000);
    net::close(cfd);
    if got < 49 || sh_rec[0] != 22 || sh_rec[5] != 2 { return false; }
    let sh_len = 4 + ((sh_rec[6] as i64) << 16) + ((sh_rec[7] as i64) << 8) + sh_rec[8];
    if 5 + sh_len > sh_rec.len { return false; }
    var srv_k: u8[>..] = [];
    var srv_g: u16     = 0;
    var srv_c: u16     = 0;
    return tls::parse_server_hello_ex(sh_rec[5..5 + sh_len], srv_k, srv_g, srv_c) &&
           srv_g == 0x0017 && srv_k.len == 65;
}

fn build_p256_only_client_hello(random: const u8[:], pub_p256: const u8[:], out: u8[>..]&) {
    var ext: u8[>..] = [];
    ext.push(0x00); ext.push(0x2b); ext.push(0x00); ext.push(0x03); ext.push(2); ext.push(0x03); ext.push(0x04);
    ext.push(0x00); ext.push(0x0a); ext.push(0x00); ext.push(0x04); ext.push(0x00); ext.push(0x02); ext.push(0x00); ext.push(0x17);
    ext.push(0x00); ext.push(0x0d); ext.push(0x00); ext.push(0x04); ext.push(0x00); ext.push(0x02); ext.push(0x04); ext.push(0x03);
    ext.push(0x00); ext.push(0x33); ext.push(0x00); ext.push(71); ext.push(0x00); ext.push(69);
    ext.push(0x00); ext.push(0x17); ext.push(0x00); ext.push(65);
    ext.append(pub_p256);
    ext.push(0x00); ext.push(0x05); ext.push(0x00); ext.push(0x05);
    ext.push(1); ext.push(0); ext.push(0); ext.push(0); ext.push(0);

    var body: u8[>..] = [];
    body.push(0x03); body.push(0x03);
    body.append(random);
    body.push(0);
    body.push(0x00); body.push(0x02); body.push(0x13); body.push(0x03);
    body.push(1); body.push(0);
    body.push(((ext.len >> 8) & 0xff) as! u8);
    body.push((ext.len & 0xff) as! u8);
    body.append(ext[..]);

    out.push(1);
    out.push(((body.len >> 16) & 0xff) as! u8);
    out.push(((body.len >> 8) & 0xff) as! u8);
    out.push((body.len & 0xff) as! u8);
    out.append(body[..]);
}

fn build_hrr_client_hello(random: const u8[:], sup_grp: u16, x25519_pub: const u8[:], out: u8[>..]&) {
    var ext: u8[>..] = [];
    ext.push(0x00); ext.push(0x2b); ext.push(0x00); ext.push(0x03); ext.push(2); ext.push(0x03); ext.push(0x04);
    ext.push(0x00); ext.push(0x0a); ext.push(0x00); ext.push(0x06); ext.push(0x00); ext.push(0x04);
    ext.push(0x00); ext.push(0x18);
    ext.push(((sup_grp >> 8) & 0xff) as! u8); ext.push((sup_grp & 0xff) as! u8);
    ext.push(0x00); ext.push(0x0d); ext.push(0x00); ext.push(0x04); ext.push(0x00); ext.push(0x02); ext.push(0x04); ext.push(0x03);
    if x25519_pub.len == 32 {
        ext.push(0x00); ext.push(0x33); ext.push(0x00); ext.push(38); ext.push(0x00); ext.push(36);
        ext.push(0x00); ext.push(0x1d); ext.push(0x00); ext.push(32);
        ext.append(x25519_pub);
    } else {
        ext.push(0x00); ext.push(0x33); ext.push(0x00); ext.push(10); ext.push(0x00); ext.push(8);
        ext.push(0x00); ext.push(0x18); ext.push(0x00); ext.push(4);
        ext.push(1); ext.push(2); ext.push(3); ext.push(4);
    }

    var body: u8[>..] = [];
    body.push(0x03); body.push(0x03);
    body.append(random);
    body.push(4); body.push(0xaa); body.push(0xbb); body.push(0xcc); body.push(0xdd);
    body.push(0x00); body.push(0x02); body.push(0x13); body.push(0x03);
    body.push(1); body.push(0);
    body.push(((ext.len >> 8) & 0xff) as! u8);
    body.push((ext.len & 0xff) as! u8);
    body.append(ext[..]);

    out.push(1);
    out.push(((body.len >> 16) & 0xff) as! u8);
    out.push(((body.len >> 8) & 0xff) as! u8);
    out.push((body.len & 0xff) as! u8);
    out.append(body[..]);
}

async fn tls_hrr_probe_cli_task(p: i32, ch1: const u8[:], ch2: const u8[:]) -> bool {
    let cfd = net::connect_tcp("127.0.0.1", p, 2000);
    if cfd <= 0 { return false; }
    var rec1: u8[>..] = [];
    rec1.push(22); rec1.push(0x03); rec1.push(0x01);
    rec1.push(((ch1.len >> 8) & 0xff) as! u8);
    rec1.push((ch1.len & 0xff) as! u8);
    rec1.append(ch1);
    if !(await net::write_all_async(cfd, rec1[..], 2000)) { net::close(cfd); return false; }
    var hrr_rec: u8[>..] = [];
    let got_hrr = await net::read_async(cfd, hrr_rec, 256, 2000);
    if got_hrr < 55 || hrr_rec[0] != 22 || hrr_rec[5] != 2 || hrr_rec[11] != 0xcf || hrr_rec[12] != 0x21 {
        net::close(cfd);
        return false;
    }
    // Send middlebox-compat ChangeCipherSpec + ClientHello2 with X25519 key_share
    var rec2: u8[>..] = [];
    let ccs: u8[6] = [20, 3, 3, 0, 1, 1];
    rec2.append(ccs[..]);
    rec2.push(22); rec2.push(0x03); rec2.push(0x03);
    rec2.push(((ch2.len >> 8) & 0xff) as! u8);
    rec2.push((ch2.len & 0xff) as! u8);
    rec2.append(ch2);
    if !(await net::write_all_async(cfd, rec2[..], 2000)) { net::close(cfd); return false; }
    var sh_rec: u8[>..] = [];
    let got_sh = await net::read_async(cfd, sh_rec, 256, 2000);
    net::close(cfd);
    if got_sh < 55 || sh_rec[0] != 22 || sh_rec[5] != 2 { return false; }
    let sh_len = 4 + ((sh_rec[6] as i64) << 16) + ((sh_rec[7] as i64) << 8) + sh_rec[8];
    if 5 + sh_len > sh_rec.len || sh_len < 90 { return false; }
    // Echoed 4-byte legacy_session_id [0xaa,0xbb,0xcc,0xdd] and key_share group 0x001d (32 bytes)
    let sh = sh_rec[5..5 + sh_len];
    return sh[38] == 4 && sh[39] == 0xaa && sh[42] == 0xdd &&
           sh[54] == 0x00 && sh[55] == 0x33 && sh[58] == 0x00 && sh[59] == 0x1d && sh[61] == 32;
}

fn test_tls_ocsp_stapling_and_p256_fallback() {
    let now = time::now_unix();
    let nb = now - 3600;
    let na = now + 86400 * 30;
    var ca_key:   u8[121] = [0; 121];
    var leaf_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(leaf_key[..]));

    var ca_der:   u8[>..] = [];
    var leaf_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("v11-root-ca", "k-v11", "v11-root-ca", "k-v11",
                                      ca_key[56..121], ca_key[..], true, nb, na, ca_der));
    assert(tls::x509_create_cert_p256_san("localhost", "k-v11", "v11-root-ca", "k-v11",
                                          leaf_key[56..121], ca_key[..], false, nb, na,
                                          "localhost", "127.0.0.1", leaf_der));

    var leaf_parsed = x509::Certificate { .. };
    assert(x509::parse_der(leaf_der[..], leaf_parsed));

    var ocsp_good: u8[>..] = [];
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_GOOD,
        "CN=v11-root-ca", "pk", leaf_parsed.serial[..],
        "20261221000000Z", "20261228000000Z", ocsp_good,
    ));

    assert(tls::tls_ocsp_status_ext_len(100) == 108);
    var cmsg: u8[>..] = [];
    assert(tls::append_certificate_msg_ocsp(cmsg, "", leaf_der[..], ocsp_good[..]));
    var extracted: u8[>..] = [];
    assert(tls::extract_stapled_ocsp(cmsg[8..], extracted));
    assert(extracted[..] == ocsp_good[..]);

    cmsg.clear();
    assert(tls::append_certificate_msg(cmsg, "", leaf_der[..]));
    assert(!tls::extract_stapled_ocsp(cmsg[8..], extracted));
    assert(!tls::extract_stapled_ocsp("tiny", extracted));
    let bad_len_cl: u8[6] = [0, 0, 50, 0, 0, 0];
    assert(!tls::extract_stapled_ocsp(bad_len_cl[..], extracted));
    let bad_ext_cl: u8[7] = [0, 0, 1, 0x30, 0, 10, 0];
    assert(!tls::extract_stapled_ocsp(bad_ext_cl[..], extracted));
    let other_ext_cl: u8[10] = [0, 0, 1, 0x30, 0, 4, 0, 0x12, 0, 0];
    assert(!tls::extract_stapled_ocsp(other_ext_cl[..], extracted));
    let trunc_ext_cl: u8[10] = [0, 0, 1, 0x30, 0, 4, 0, 0x05, 0, 9];
    assert(!tls::extract_stapled_ocsp(trunc_ext_cl[..], extracted));

    var huge_ocsp: u8[>..] = [];
    for _ in 0..65530 { huge_ocsp.push(1); }
    assert(!tls::append_certificate_msg_ocsp(cmsg, "", leaf_der[..], huge_ocsp[..]));

    var p256_sk: u8[32] = [0; 32];
    p256_sk[31] = 7;
    var p256_pk: u8[65] = [0; 65];
    assert(crypto::p256_public_from_secret(p256_sk[..], p256_pk[..]));
    var rnd:     u8[32]  = [0; 32];
    var p256_ch: u8[>..] = [];
    build_p256_only_client_hello(rnd[..], p256_pk[..], p256_ch);

    var sid:    u8[>..] = [];
    var pk_out: u8[>..] = [];
    var grp:    u16     = 0;
    var cipher: u16     = 0;
    var h11 = false;
    var want_ocsp = false;
    assert(tls::parse_client_hello_ex(p256_ch[..], sid, pk_out, grp, cipher, h11, want_ocsp));
    assert(grp == 0x0017 && pk_out.len == 65 && want_ocsp);

    var dummy_x: u8[32] = [0; 32];
    assert(!tls::parse_client_hello(p256_ch[..], sid, dummy_x[..], cipher, h11));
    assert(!tls::parse_client_hello(p256_ch[..], sid, dummy_x[0..16], cipher, h11));

    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd > 0);
    let port = net::local_port(lfd);

    // 1. Live loopback TLS 1.3 with GOOD stapled OCSP
    task_scope(
        tls_ocsp_srv_task(lfd, leaf_der[..], leaf_key[..], ocsp_good[..], true),
        tls_ocsp_cli_task(port, ca_der[..], ocsp_good[..], true),
    ) { sc =>
        assert(sc.join(0));
        assert(sc.join(1));
    }

    // 2. Live loopback TLS 1.3 with MISSING stapled OCSP fails closed
    task_scope(
        tls_ocsp_srv_task(lfd, leaf_der[..], leaf_key[..], "", false),
        tls_ocsp_cli_task(port, ca_der[..], "", false),
    ) { sc =>
        let _ = sc.join(0);
        assert(!sc.join(1));
    }

    // 3. Live loopback TLS 1.3 server secp256r1 (0x0017) fallback
    task_scope(
        tls_ocsp_srv_task(lfd, leaf_der[..], leaf_key[..], "", false),
        tls_p256_probe_cli_task(port, p256_ch[..]),
    ) { sc =>
        let _ = sc.join(0);
        assert(sc.join(1));
    }

    // 4. Live loopback TLS 1.3 HelloRetryRequest (RFC 8446 Section 4.1.4 + Section 4.4.1)
    var x25519_sk: u8[32] = [0; 32];
    x25519_sk[31] = 9;
    var x25519_pk: u8[32] = [0; 32];
    assert(crypto::x25519_public(x25519_sk[..], x25519_pk[..]));
    var hrr_ch1:      u8[>..] = [];
    var hrr_ch1_p256: u8[>..] = [];
    var hrr_ch2:      u8[>..] = [];
    build_hrr_client_hello(rnd[..], 0x001d, "", hrr_ch1);
    build_hrr_client_hello(rnd[..], 0x0017, "", hrr_ch1_p256);
    build_hrr_client_hello(rnd[..], 0x001d, x25519_pk[..], hrr_ch2);

    assert(tls::parse_client_hello_ex(hrr_ch1[..], sid, pk_out, grp, cipher, h11, want_ocsp));
    assert(grp == 0x001d && pk_out.len == 0);
    assert(!tls::parse_client_hello(hrr_ch1[..], sid, dummy_x[..], cipher, h11));
    assert(tls::parse_client_hello_ex(hrr_ch1_p256[..], sid, pk_out, grp, cipher, h11, want_ocsp));
    assert(grp == 0x0017 && pk_out.len == 0);

    task_scope(
        tls_ocsp_srv_task(lfd, leaf_der[..], leaf_key[..], "", false),
        tls_hrr_probe_cli_task(port, hrr_ch1[..], hrr_ch2[..]),
    ) { sc =>
        let _ = sc.join(0);
        assert(sc.join(1));
    }

    net::close(lfd);
}

fn main() {
    test_pg_copy_wire_and_e2e();
    test_redis_cluster_and_sentinel();
    test_tls_ocsp_stapling_and_p256_fallback();
    print("stdlib_wave30_v11_middleware_tls ok");
}
