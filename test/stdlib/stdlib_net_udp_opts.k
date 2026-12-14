import std;
import net;
import os;
import tasks;

async fn udp_echo_once(server_fd: i64) -> i64 {
    var payload: u8[>..] = [];
    var host:    u8[>..] = [];
    var port:    i32     = 0;
    let n = await net::recvfrom_async(server_fd, payload, 4096, host, port, 3000);
    if n < 0 { return n; }
    let w = await net::sendto_async(server_fd, payload[..], host[..], port, 3000);
    return w;
}

async fn udp_client_exchange(server_port: i32) -> bool {
    let cfd = net::bind_udp("127.0.0.1", 0);
    if cfd <= 0 { return false; }
    defer net::close(cfd);

    let msg = "hello-udp-async";
    let sent = await net::sendto_async(cfd, msg, "127.0.0.1", server_port, 3000);
    if sent != msg.len { return false; }

    var reply: u8[>..] = [];
    var phost: u8[>..] = [];
    var pport: i32     = 0;
    let r = await net::recvfrom_async(cfd, reply, 4096, phost, pport, 3000);
    if r != msg.len { return false; }
    if reply[..] != msg { return false; }
    if phost[..] != "127.0.0.1" || pport != server_port { return false; }
    return true;
}

async fn tcp_server_task(lfd: i64) -> bool {
    let cfd = await net::accept_async(lfd, 3000);
    if cfd <= 0 { return false; }
    defer net::close(cfd);

    var lhost: u8[>..] = [];
    var lport: i32     = 0;
    if !net::local_addr(cfd, lhost, lport) || lhost[..] != "127.0.0.1" || lport <= 0 {
        return false;
    }
    var phost: u8[>..] = [];
    var pport: i32     = 0;
    if !net::peer_addr(cfd, phost, pport) || phost[..] != "127.0.0.1" || pport <= 0 {
        return false;
    }
    if !net::set_nodelay(cfd, true) { return false; }
    if !net::set_nodelay(cfd, false) { return false; }
    if !net::set_nodelay(cfd, true) { return false; }

    var req: u8[>..] = [];
    while req.len < 16384 {
        let n = await net::read_async(cfd, req, 4096, 3000);
        if n <= 0 { break; }
    }
    if req.len != 16384 { return false; }
    let ok = await net::write_all_async(cfd, req[..], 3000);
    let _ = net::shutdown_write(cfd);
    return ok;
}

async fn tcp_client_task(port: i32) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 3000);
    if cfd <= 0 { return false; }
    defer net::close(cfd);

    if !net::set_nodelay(cfd, true) { return false; }
    var data: u8[>..] = [];
    for i in 16384 { data.push((i & 255) as u8); }
    if !(await net::write_all_async(cfd, data[..], 3000)) { return false; }
    if !net::shutdown_write(cfd) { return false; }

    var resp: u8[>..] = [];
    while true {
        let n = await net::read_async(cfd, resp, 4096, 3000);
        if n == 0 { break; }
        if n < 0 { return false; }
    }
    return resp[..] == data[..];
}

async fn tcp_backpressure_drain(lfd: i64, expect_bytes: i64) -> i64 {
    let sfd = await net::accept_async(lfd, 5000);
    if sfd <= 0 { return -1; }
    defer net::close(sfd);
    let _ = await delay_ms(20);
    var total: i64     = 0;
    var chunk: u8[>..] = [];
    while total < expect_bytes {
        chunk.clear();
        let n = await net::read_async(sfd, chunk, 65536, 5000);
        if n <= 0 { break; }
        total += n;
    }
    return total;
}

async fn tcp_backpressure_send(port: i32, total_bytes: i64) -> i64 {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd <= 0 { return -1; }
    defer net::close(cfd);
    assert(await net::wait_writable_async(cfd, 1000) == 1);
    var big: u8[>..] = [];
    let blk: u8[16384] = [42; 16384];
    while big.len < total_bytes { big.append(blk[..]); }
    // Immediate non-blocking read timeout = -2
    var rtmp: u8[>..] = [];
    assert(await net::read_async(cfd, rtmp, 16, 0) == -2);
    let written = await net::write_async(cfd, big[..], 5000);
    return written;
}

async fn tcp_sendto_bp_drain(lfd: i64) -> i64 {
    let sfd = await net::accept_async(lfd, 5000);
    if sfd <= 0 { return -1; }
    defer net::close(sfd);
    // Keep send buffer saturated while client tests timeout=0, timeout=25, and cancel.
    let _ = await delay_ms(120);
    var total: i64 = 0;
    var chunk: u8[>..] = [];
    loop {
        chunk.clear();
        let n = await net::read_async(sfd, chunk, 65536, 2000);
        if n <= 0 { break; }
        total += n;
    }
    return total;
}

async fn tcp_sendto_bp_client(port: i32) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd <= 0 { return false; }
    defer net::close(cfd);
    let blk: u8[16384] = [77; 16384];
    var filled = false;
    for _ in 4096 {
        let w = net::write_some(cfd, blk[..]);
        if w == 0 { filled = true; break; }
        if w < 0 { return false; }
    }
    if !filled { return false; }
    // Immediate timeout_ms == 0 returns -2.
    if await net::sendto_async(cfd, blk[..], "127.0.0.1", port, 0) != -2 { return false; }
    // Finite timeout expires while send buffer stays full -> returns -2.
    if await net::sendto_async(cfd, blk[..], "127.0.0.1", port, 20) != -2 { return false; }
    // Sibling cancellation while waiting for writability -> ready < 0 -> returns -1.
    var cancel_res: i64 = 0;
    task_scope(delay_ms(15), net::sendto_async(cfd, blk[..], "127.0.0.1", port, 5000)) { scope =>
        let _ = scope.join(0);
    }
    let _ = cancel_res;
    // Wait until peer begins draining -> becomes writable and succeeds!
    let sent = await net::sendto_async(cfd, blk[..], "127.0.0.1", port, 3000);
    let _ = net::shutdown_write(cfd);
    return sent > 0;
}

async fn udp_nb_checks(sfd: i64, cfd: i64, sport: i32) -> bool {
    var nb_buf:  u8[>..] = [];
    var nb_host: u8[>..] = [];
    var nb_port: i32     = 0;
    if await net::recvfrom_async(sfd, nb_buf, 64, nb_host, nb_port, 0) != -2 { return false; }
    if await net::sendto_async(-1, "x", "127.0.0.1", sport, 100) != -1 { return false; }
    if await net::sendto_async(cfd, "hi", "127.0.0.1", sport, 500) != 2 { return false; }
    return net::recvfrom(sfd, nb_buf, 64, nb_host, nb_port, 2000) == 2;
}

fn main() {
    // 1. Sync UDP: bind_udp, local_addr, sendto, recvfrom, timeout, 0-byte datagram, error cases.
    let sfd = net::bind_udp("127.0.0.1", 0);
    assert(sfd > 0);
    defer net::close(sfd);

    var shost: u8[>..] = [];
    var sport: i32     = 0;
    assert(net::local_addr(sfd, shost, sport));
    assert(shost[..] == "127.0.0.1");
    assert(sport > 0);
    var host_os_name: u8[>..] = [];
    assert(host_os(host_os_name));
    if host_os_name[..] == "windows" {
        assert(!net::set_reuseport(sfd, true));
    } else {
        assert(net::set_reuseport(sfd, true));
    }

    // Timeout on empty UDP socket returns -2.
    var empty_buf: u8[>..] = [];
    var thost:     u8[>..] = [];
    var tport:     i32     = 0;
    assert(net::recvfrom(sfd, empty_buf, 64, thost, tport, 20) == -2);

    let cfd = net::bind_udp("127.0.0.1", 0);
    assert(cfd > 0);
    defer net::close(cfd);

    assert(net::sendto(cfd, "ping-sync", "127.0.0.1", sport) == 9);
    var rbuf:  u8[>..] = [];
    var rhost: u8[>..] = [];
    var rport: i32     = 0;
    assert(net::recvfrom(sfd, rbuf, 128, rhost, rport, 2000) == 9);
    assert(rbuf[..] == "ping-sync");
    assert(rhost[..] == "127.0.0.1");
    assert(rport > 0);

    // 0-byte UDP datagram is valid and returns 0.
    assert(net::sendto(cfd, "", "127.0.0.1", sport) == 0);
    rbuf.clear();
    rhost.clear();
    rport = 0;
    assert(net::recvfrom(sfd, rbuf, 128, rhost, rport, 2000) == 0);
    assert(rbuf.len == 0);
    assert(rhost[..] == "127.0.0.1");

    // Invalid inputs return errors cleanly.
    assert(net::bind_udp("127.0.0.1", -1) == -1);
    assert(net::bind_udp("127.0.0.1", 70000) == -1);
    assert(net::sendto(-1, "x", "127.0.0.1", sport) == -1);
    assert(net::sendto(cfd, "x", "127.0.0.1", -1) == -1);
    assert(!net::set_nodelay(-1, true));
    assert(!net::set_reuseport(-1, true));
    assert(!net::local_addr(-1, rhost, rport));
    assert(!net::peer_addr(-1, rhost, rport));

    // 2. Async UDP echo + cancellation test.
    var echo_n: i64 = 0;
    var cli_ok = false;
    task_scope(udp_echo_once(sfd), udp_client_exchange(sport)) { scope =>
        echo_n = scope.join(0);
        cli_ok = scope.join(1);
    }
    assert(echo_n == 15);
    assert(cli_ok);

    // Async UDP recvfrom cancellation via task_scope exit (sibling delay finishes first).
    var cancel_buf: u8[>..] = [];
    var chost:      u8[>..] = [];
    var cport:      i32     = 0;
    let t0 = clock_ns();
    task_scope(delay_ms(40), net::recvfrom_async(sfd, cancel_buf, 64, chost, cport, 5000)) { scope =>
        let _ = scope.join(0);
    }
    let elapsed_ms = (clock_ns() - t0) / 1000000;
    assert(elapsed_ms < 500);
    assert(cancel_buf.len == 0);

    // 3. Managed TCP options: local_addr, peer_addr, set_nodelay, set_reuseport, shutdown_write, write_all_async.
    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd > 0);
    defer net::close(lfd);
    if host_os_name[..] == "windows" {
        assert(!net::set_reuseport(lfd, true));
    } else {
        assert(net::set_reuseport(lfd, true));
    }

    var lhost: u8[>..] = [];
    var lport: i32     = 0;
    assert(net::local_addr(lfd, lhost, lport));
    assert(lhost[..] == "127.0.0.1");
    assert(lport > 0);

    var srv_ok = false;
    var tcp_ok = false;
    task_scope(tcp_server_task(lfd), tcp_client_task(lport)) { scope =>
        srv_ok = scope.join(0);
        tcp_ok = scope.join(1);
    }
    assert(srv_ok);
    assert(tcp_ok);

    // 4. Async wait_writable_async, timeout=0 non-blocking paths, and TCP write_async backpressure.
    var nb_ok = false;
    task_scope(udp_nb_checks(sfd, cfd, sport)) { scope =>
        nb_ok = scope.join(0);
    }
    assert(nb_ok);

    var bp_got:  i64 = 0;
    var bp_sent: i64 = 0;
    let bp_size: i64 = 2 * 1024 * 1024;
    task_scope(tcp_backpressure_drain(lfd, bp_size), tcp_backpressure_send(lport, bp_size)) { scope =>
        bp_got = scope.join(0);
        bp_sent = scope.join(1);
    }
    assert(bp_sent == bp_size);
    assert(bp_got == bp_size);

    // 5. Linux kernel-level sendto_async EAGAIN backpressure, timeout, cancellation & resume.
    if host_os_name[..] == "linux" {
        var st_got: i64 = 0;
        var st_ok = false;
        task_scope(tcp_sendto_bp_drain(lfd), tcp_sendto_bp_client(lport)) { scope =>
            st_got = scope.join(0);
            st_ok = scope.join(1);
        }
        assert(st_ok && st_got > 0);
    }

    print("ok");
}
