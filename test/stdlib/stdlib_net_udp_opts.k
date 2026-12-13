import std;
import net;
import os;
import tasks;

async fn udp_echo_once(server_fd: i64) -> i64 {
    var payload: u8[>..] = [];
    var host: u8[>..] = [];
    var port: i32 = 0;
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
    var pport: i32 = 0;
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
    var lport: i32 = 0;
    if !net::local_addr(cfd, lhost, lport) || lhost[..] != "127.0.0.1" || lport <= 0 {
        return false;
    }
    var phost: u8[>..] = [];
    var pport: i32 = 0;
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

fn main() {
    // 1. Sync UDP: bind_udp, local_addr, sendto, recvfrom, timeout, 0-byte datagram, error cases.
    let sfd = net::bind_udp("127.0.0.1", 0);
    assert(sfd > 0);
    defer net::close(sfd);

    var shost: u8[>..] = [];
    var sport: i32 = 0;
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
    var thost: u8[>..] = [];
    var tport: i32 = 0;
    assert(net::recvfrom(sfd, empty_buf, 64, thost, tport, 20) == -2);

    let cfd = net::bind_udp("127.0.0.1", 0);
    assert(cfd > 0);
    defer net::close(cfd);

    assert(net::sendto(cfd, "ping-sync", "127.0.0.1", sport) == 9);
    var rbuf: u8[>..] = [];
    var rhost: u8[>..] = [];
    var rport: i32 = 0;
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
    var chost: u8[>..] = [];
    var cport: i32 = 0;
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
    var lport: i32 = 0;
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

    print("ok");
}
