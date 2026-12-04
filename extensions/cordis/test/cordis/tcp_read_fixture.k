// Pure-K TCP read & stream test fixture (replaces extensions/cordis/test/cordis/tcp_read_fixture.cpp).

import std;
import os;
import ffi;
import net;
import cordis_tcp from "../../pkg";

struct Handle { token: u64 = 0 }
struct Buffer { data: u64 = 0, len: i64 = 0 }

const INVALID_SOCK: u64 = 18446744073709551615;

var g_read_active:    u64 = 0;
var g_read_retired:   u64 = 0;
var g_stream_active:  u64 = 0;
var g_stream_retired: u64 = 0;

var g_peer:          u64  = INVALID_SOCK;
var g_receiver:      u64  = INVALID_SOCK;
var g_polls_cell:    u64  = 0;
var g_cancellations: i32  = 0;
var g_drains:        i32  = 0;
var g_finishes:      i32  = 0;
var g_closes:        i32  = 0;
var g_peer_worker:   u64  = 0;
var g_gate:          bool = false;
var g_fin_started:   bool = false;
var g_terminal:      i32  = 0;

fn require(ok: bool, msg: const u8[:]) {
    if ok { return; }
    write_stderr(msg);
    write_stderr("\n");
    flush_stderr();
    exit(1);
}

fn polls_ptr() -> u64 {
    if g_polls_cell == 0 { g_polls_cell = ffi::alloc(8); }
    g_polls_cell
}

fn polls_load() -> i32 {
    ffi::atomic_load_i64(polls_ptr()) as! i32
}

fn polls_inc() {
    let _ = ffi::atomic_add_i64(polls_ptr(), 1);
}

fn polls_reset() {
    ffi::atomic_store_i64(polls_ptr(), 0);
}

fn connected_pair() -> u64, u64 {
    var port: u32 = 0;
    let lfd = net::raw_listen_loopback(0, 1, port);
    require(net::raw_valid(lfd) && port > 0, "cannot create loopback listener");
    let sfd = net::raw_connect_loopback(port as i32);
    require(net::raw_valid(sfd), "cannot connect the loopback peer");
    var rfd: u64 = INVALID_SOCK;
    for attempt in 0..200 {
        var eintr: i32 = 0;
        let pr = net::raw_poll(lfd, 1, 50, eintr);
        if pr > 0 {
            var retry: i32 = 0;
            rfd = net::raw_accept(lfd, retry);
            if net::raw_valid(rfd) { break; }
            if retry == 0 { break; }
        } else if pr < 0 && eintr == 0 {
            break;
        }
    }
    net::raw_close(lfd);
    require(net::raw_valid(rfd), "cannot accept the loopback connection");
    let _ = net::raw_set_nonblock(rfd, false);
    return sfd, rfd;
}

fn loopback_pair() {
    if g_peer != INVALID_SOCK { net::raw_close(g_peer); }
    let s, r = connected_pair();
    g_peer = s;
    g_receiver = r;
}

// Observed wrapper layout (72 bytes):
//   0..63: k_foreign_task_ready
//  64:     inner_task (const k_foreign_task *)
export raw "k_cordis_obs_poll" fn obs_poll(frame: u64, result: u64) -> i32 {
    polls_inc();
    let op = ffi::load_u64(frame + 64);
    cordis_service::call_ft_poll(ffi::load_u64(op + 24), ffi::load_u64(op + 16), result)
}

export raw "k_cordis_obs_cancel" fn obs_cancel(frame: u64) {
    g_cancellations += 1;
    let op = ffi::load_u64(frame + 64);
    let cfp = ffi::load_u64(op + 32);
    if cfp != 0 { cordis_service::call_ft_cancel(cfp, ffi::load_u64(op + 16)); }
}

export raw "k_cordis_obs_drain" fn obs_drain(frame: u64) -> bool {
    g_drains += 1;
    if g_gate { return false; }
    let op = ffi::load_u64(frame + 64);
    cordis_service::call_ft_drain(ffi::load_u64(op + 40), ffi::load_u64(op + 16))
}

export raw "k_cordis_obs_finish" fn obs_finish(frame: u64, state: i32, started: bool) {
    let op = ffi::load_u64(frame + 64);
    ffi::free(frame);
    require(net::raw_open(g_receiver), "the provider closed the socket before finish");
    cordis_service::call_ft_finish(ffi::load_u64(op + 48), ffi::load_u64(op + 16), state, started);
    require(!net::raw_open(g_receiver), "finish left the native socket open");
    g_closes += 1;
    g_finishes += 1;
    g_receiver = INVALID_SOCK;
    g_terminal = state;
    g_fin_started = started;
}

export raw "k_cordis_obs_arm" fn obs_arm(frame: u64, waker: u64) -> bool {
    if g_gate { return false; }
    let op = ffi::load_u64(frame + 64);
    cordis_service::foreign_task_arm(op, waker)
}

fn wrap_observed(inner: u64) -> u64 {
    let box = ffi::alloc(72);
    require(box != 0, "out of memory");
    ffi::store_u32(box, cordis_service::FT_ABI_VERSION);
    ffi::store_u32(box + 4, cordis_service::FT_READY_SIZE);
    ffi::store_u64(box + 8, ffi::load_u64(inner + 8));
    ffi::store_u64(box + 16, box);
    ffi::store_u64(box + 24, c_fn_ptr(obs_poll));
    ffi::store_u64(box + 32, c_fn_ptr(obs_cancel));
    ffi::store_u64(box + 40, c_fn_ptr(obs_drain));
    ffi::store_u64(box + 48, c_fn_ptr(obs_finish));
    ffi::store_u64(box + 56, c_fn_ptr(obs_arm));
    ffi::store_u64(box + 64, inner);
    box
}

export raw "k_cordis_fix_linked_read_entry" fn fix_linked_read_entry() -> u64 {
    cordis_tcp::get_tcp_read_api()
}

export raw "k_cordis_fix_linked_stream_entry" fn fix_linked_stream_entry() -> u64 {
    cordis_tcp::get_tcp_stream_api()
}

extern ptr fn call_tcp_receive(fp: u64, state: u64, sock: u64) -> u64;

fn initialize() {
    if g_read_active != 0 { return; }
    var path: u8[>..] = [];
    require(env("K_CORDIS_TCP_READ_PROVIDER", path) && path.len > 0, "missing TCP receive provider path");
    var h:     u64     = 0;
    var api:   u64     = 0;
    var st:    u64     = 0;
    var sdir:  u8[>..] = [];
    var sfile: u8[>..] = [];
    var emsg:  u8[>..] = [];
    let rc = cordis_service::load_and_start_provider(
        path[..], "", "TCP receive", "k_cordis_tcp_read_v1", "shared", 1, 32, 24,
        h, api, st, sdir, sfile, emsg);
    require(rc == cordis_service::ERR_OK, emsg[..]);
    var empty: u64[>..] = [];
    g_read_active = cordis_service::gen_new("shared", h, api, st, sdir[..], sfile[..], empty[..]);
    require(g_read_active != 0, "out of memory");
}

fn initialize_stream() {
    if g_stream_active != 0 { return; }
    var path: u8[>..] = [];
    require(env("K_CORDIS_TCP_READ_PROVIDER", path) && path.len > 0, "missing TCP stream provider path");
    var h:     u64     = 0;
    var api:   u64     = 0;
    var st:    u64     = 0;
    var sdir:  u8[>..] = [];
    var sfile: u8[>..] = [];
    var emsg:  u8[>..] = [];
    let rc = cordis_service::load_and_start_provider(
        path[..], "", "TCP stream", "k_cordis_tcp_stream_v1", "shared", 1, 64, 24,
        h, api, st, sdir, sfile, emsg);
    require(rc == cordis_service::ERR_OK && cordis_tcp::stream_api_supports(api), emsg[..]);
    var empty: u64[>..] = [];
    g_stream_active = cordis_service::gen_new("shared", h, api, st, sdir[..], sfile[..], empty[..]);
    require(g_stream_active != 0, "out of memory");
}

// ApplicationPeer layout (24 bytes): 0=sending, 8=receiving, 16=transferred (i64)
export raw "k_test_app_pair" fn test_app_pair() -> Handle {
    let s, r = connected_pair();
    let p = ffi::alloc(24);
    require(p != 0, "out of memory");
    ffi::store_u64(p, s);
    ffi::store_u64(p + 8, r);
    ffi::store_i64(p + 16, 0);
    Handle { token: p }
}

export raw "k_test_app_socket" fn test_app_socket(h: Handle) -> Handle {
    require(ffi::load_i64(h.token + 16) == 0, "the application already owns the read socket");
    ffi::store_i64(h.token + 16, 1);
    Handle { token: ffi::load_u64(h.token + 8) }
}

export raw "k_test_app_socket_open" fn test_app_socket_open(h: Handle) -> i32 {
    if net::raw_open(ffi::load_u64(h.token + 8)) { 1 } else { 0 }
}

export raw "k_test_app_send" fn test_app_send(h: Handle, value: i32) {
    let buf = ffi::alloc(1);
    ffi::store_u8(buf, value as! u8);
    var err: i32 = 0;
    let n = net::raw_send(ffi::load_u64(h.token), buf, 1, err);
    ffi::free(buf);
    require(n == 1, "cannot send application payload");
}

export raw "k_test_app_end" fn test_app_end(h: Handle) {
    require(net::raw_shutdown_write(ffi::load_u64(h.token)), "cannot end the application payload");
}

export raw "k_test_app_close" fn test_app_close(h: Handle) {
    if h.token == 0 { return; }
    net::raw_close(ffi::load_u64(h.token));
    if ffi::load_i64(h.token + 16) == 0 {
        net::raw_close(ffi::load_u64(h.token + 8));
    }
    ffi::free(h.token);
}

export raw "k_test_receive" fn test_receive() -> Handle {
    initialize();
    require(g_receiver == INVALID_SOCK, "the test already has a live receive");
    loopback_pair();
    let api = cordis_service::gen_api(g_read_active);
    let st = cordis_service::gen_state(g_read_active);
    let task = call_tcp_receive(ffi::load_u64(api + 24), st, g_receiver);
    require(task != 0, "the provider rejected the loopback socket");
    let pinned = cordis_service::pin_foreign_task(g_read_active, task);
    require(pinned != 0, "cannot pin the TCP receive provider");
    Handle { token: wrap_observed(pinned) }
}

export raw "k_test_send" fn test_send(value: i32) {
    let buf = ffi::alloc(1);
    ffi::store_u8(buf, value as! u8);
    var err: i32 = 0;
    let n = net::raw_send(g_peer, buf, 1, err);
    ffi::free(buf);
    require(n == 1, "cannot send loopback data");
}

export raw "k_test_end_peer" fn test_end_peer() {
    require(net::raw_shutdown_write(g_peer), "cannot end the loopback peer's send side");
}

export raw "k_test_poll_count" fn test_poll_count() -> i32 {
    polls_load()
}

// Wake arg (24 bytes): 0=before(i64), 8=byte(i64), 16=end(i64)
export raw "k_cordis_fix_wake_worker" fn wake_worker(arg: u64) {
    let before = ffi::load_i64(arg) as! i32;
    let byte = ffi::load_i64(arg + 8) as! i32;
    let end = ffi::load_i64(arg + 16) as! i32;
    ffi::free(arg);
    sleep_ms(40);
    require(polls_load() == before, "idle socket kept polling its parked task");
    let buf = ffi::alloc(1);
    ffi::store_u8(buf, byte as! u8);
    var err: i32 = 0;
    let n = net::raw_send(g_peer, buf, 1, err);
    ffi::free(buf);
    require(n == 1, "cannot send loopback data");
    if end != 0 {
        require(net::raw_shutdown_write(g_peer), "cannot end the loopback peer's send side");
    }
}

export raw "k_test_wake_idle_peer" fn test_wake_idle_peer(byte: i32, end: i32) {
    require(g_peer_worker == 0, "the test already has a peer worker");
    let before = polls_load();
    require(before > 0, "the task has not been polled");
    let arg = ffi::alloc(24);
    ffi::store_i64(arg, before);
    ffi::store_i64(arg + 8, byte);
    ffi::store_i64(arg + 16, end);
    g_peer_worker = ffi::thread_spawn_raw(c_fn_ptr(wake_worker), arg);
    require(g_peer_worker != 0, "cannot spawn peer worker");
}

export raw "k_test_reset_peer" fn test_reset_peer() {
    require(net::raw_set_abortive(g_peer), "cannot set abortive TCP close");
    net::raw_close(g_peer);
    g_peer = INVALID_SOCK;
}

export raw "k_test_replace_provider" fn test_replace_provider() {
    if g_read_retired != 0 { cordis_service::gen_weak_release(g_read_retired); }
    g_read_retired = cordis_service::gen_weak_retain(g_read_active);
    var empty:  u64[>..] = [];
    var next_c: u64      = 0;
    var emsg:   u8[>..]  = [];
    let rc = cordis_service::start_static_provider(
        c_fn_ptr(fix_linked_read_entry), "TCP receive", "linked", 1, 32, 24,
        empty[..], next_c, emsg);
    require(rc == cordis_service::ERR_OK, emsg[..]);
    let old = g_read_active;
    g_read_active = next_c;
    cordis_service::gen_release(old);
    require(!cordis_service::gen_weak_expired(g_read_retired), "replacement unloaded an active receive");
    g_gate = true;
}

export raw "k_test_accept_completion" fn test_accept_completion() {
    require(g_gate && g_cancellations == 1 && g_drains > 0, "cancellation did not wait for completion delivery");
    require(net::raw_open(g_receiver) && !cordis_service::gen_weak_expired(g_read_retired),
            "the socket or old generation was reclaimed during drain");
    g_gate = false;
}

export raw "k_test_stream_validate_capacity" fn test_stream_validate_capacity() {
    initialize_stream();
    loopback_pair();
    let inv0 = cordis_tcp::host_stream_open(g_stream_active, g_receiver, 0);
    require(inv0 == 0 && net::raw_open(g_receiver), "invalid capacity transferred the socket");
    let inv1 = cordis_tcp::host_stream_open(g_stream_active, g_receiver, cordis_tcp::TCP_STREAM_MAX_CAPACITY + 1);
    require(inv1 == 0 && net::raw_open(g_receiver), "invalid capacity transferred the socket");
    let r = cordis_tcp::host_stream_open(g_stream_active, g_receiver, 1);
    require(r != 0, "cannot open a stream without starting a pump");
    cordis_tcp::host_stream_close(r);
    require(!net::raw_open(g_receiver), "releasing an unclaimed reader left the socket open");
    net::raw_close(g_peer);
    g_peer = INVALID_SOCK;
    g_receiver = INVALID_SOCK;
}

export raw "k_test_stream_open" fn test_stream_open(capacity: u32) -> Handle {
    initialize_stream();
    require(g_receiver == INVALID_SOCK, "the test already has a live stream");
    loopback_pair();
    let r = cordis_tcp::host_stream_open(g_stream_active, g_receiver, capacity);
    require(r != 0, "the provider rejected the stream");
    Handle { token: r }
}

export raw "k_test_stream_pump" fn test_stream_pump(reader: Handle) -> Handle {
    let t = cordis_tcp::host_stream_pump(reader.token);
    require(t != 0 && cordis_tcp::host_stream_pump(reader.token) == 0, "a stream must accept exactly one pump");
    Handle { token: wrap_observed(t) }
}

export raw "k_test_stream_take" fn test_stream_take(reader: Handle, dst: Buffer) -> cordis_tcp::TcpStreamReadResult {
    cordis_tcp::host_stream_take(reader.token, dst.data, dst.len)
}

export raw "k_test_stream_stats" fn test_stream_stats(reader: Handle) -> cordis_tcp::TcpStreamStats {
    cordis_tcp::host_stream_stats(reader.token)
}

export raw "k_test_stream_close" fn test_stream_close(reader: Handle) {
    cordis_tcp::host_stream_close(reader.token);
}

export raw "k_test_stream_send_pattern" fn test_stream_send_pattern(count: i32) {
    require(count > 0 && count <= 1024, "invalid payload size");
    let buf = ffi::alloc(count);
    for i in 0..count {
        ffi::store_u8(buf + (i as u64), (i % 251) as! u8);
    }
    var sent: i32 = 0;
    while sent < count {
        var err: i32 = 0;
        let w = net::raw_send(g_peer, buf + (sent as u64), count - sent, err);
        require(w > 0, "cannot send a loopback payload");
        sent += w;
    }
    ffi::free(buf);
}

export raw "k_test_stream_replace" fn test_stream_replace() {
    if g_stream_retired != 0 { cordis_service::gen_weak_release(g_stream_retired); }
    g_stream_retired = cordis_service::gen_weak_retain(g_stream_active);
    var empty:  u64[>..] = [];
    var next_c: u64      = 0;
    var emsg:   u8[>..]  = [];
    let rc = cordis_service::start_static_provider(
        c_fn_ptr(fix_linked_stream_entry), "TCP stream", "linked", 1, 64, 24,
        empty[..], next_c, emsg);
    require(rc == cordis_service::ERR_OK, emsg[..]);
    let old = g_stream_active;
    g_stream_active = next_c;
    cordis_service::gen_release(old);
    require(!cordis_service::gen_weak_expired(g_stream_retired), "replacement unloaded an active stream");
    g_gate = true;
}

export raw "k_test_stream_accept_completion" fn test_stream_accept_completion() {
    require(g_gate && g_cancellations == 1 && g_drains > 0, "stream cancellation skipped drain");
    require(net::raw_open(g_receiver) && !cordis_service::gen_weak_expired(g_stream_retired),
            "drain reclaimed the stream's socket or generation");
    g_gate = false;
}

export raw "k_test_stream_pin" fn test_stream_pin(live: i32) {
    require(cordis_service::gen_weak_expired(g_stream_retired) == (live == 0),
            "unexpected lifetime of the retired stream provider");
}

export raw "k_test_check" fn test_check(expected: i32, started: i32, cancelled: i32, unloaded: i32) {
    if g_peer_worker != 0 {
        ffi::thread_join_raw(g_peer_worker);
        g_peer_worker = 0;
    }
    require(g_finishes == 1 && g_closes == 1 && g_receiver == INVALID_SOCK, "receive was not closed exactly once");
    require(g_terminal == expected && g_fin_started == (started != 0), "unexpected terminal status");
    require((polls_load() > 0) == (started != 0) && g_cancellations == cancelled, "unexpected poll or cancel count");
    if unloaded != 0 {
        require(cordis_service::gen_weak_expired(g_read_retired), "the retired generation stayed live after finish");
    }
    polls_reset();
    g_cancellations = 0;
    g_drains = 0;
    g_finishes = 0;
    g_closes = 0;
    if g_peer != INVALID_SOCK {
        net::raw_close(g_peer);
        g_peer = INVALID_SOCK;
    }
}
