import std;
import net;
import os;

var g_echo_ok: i64 = 0;
var g_timer_ok: i64 = 0;

async fn accept_and_echo(lfd: i64) {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd <= 0 { return; }
    defer net::close(cfd);
    var buf: u8[>..] = [];
    for _ in 4 {
        buf.clear();
        let n = await net::read_async(cfd, buf, 16, 5000);
        if n <= 0 { return; }
        if !(await net::write_all_async(cfd, buf[..], 5000)) { return; }
    }
    g_echo_ok += 1;
}

async fn echo_client(port: i32) {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd <= 0 { return; }
    defer net::close(cfd);
    var buf: u8[>..] = [];
    for _ in 4 {
        if !(await net::write_all_async(cfd, "kreactor", 5000)) { return; }
        buf.clear();
        let n = await net::read_async(cfd, buf, 8, 5000);
        if n != 8 || buf[..] != "kreactor" { return; }
    }
}

async fn timer_task(ms: i64) {
    await delay_ms(ms);
    g_timer_ok += 1;
}

fn main() {
    // 1. 64 concurrent TCP echo connections x 4 round-trips = 256 async RTTs on 1 OS reactor thread.
    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd > 0);
    defer net::close(lfd);
    let port = net::local_port(lfd);
    let conns: i64 = 64;
    task_scope() { scope =>
        for _ in conns {
            let _ = scope.spawn(accept_and_echo(lfd));
            let _ = scope.spawn(echo_client(port));
        }
        scope.join_all();
    }
    assert(g_echo_ok == conns);

    // 2. 300 concurrent timers on 1 OS reactor thread.
    task_scope() { scope =>
        for i in 300 {
            let _ = scope.spawn(timer_task(5 + (i % 15)));
        }
        scope.join_all();
    }
    assert(g_timer_ok == 300);

    print("ok");
}
