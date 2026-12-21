// Pure-K Cordis reference inference gateway loopback transport
// (replaces extensions/cordis/src/gateway_net.cpp).

namespace cordis_gateway_net;

import std;
import os;
import ffi;
import net;
import .cordis_service;

const GW_OK:              i32 = 0;
const GW_DATA:            i32 = 1;
const GW_DONE:            i32 = 2;
const GW_BAD_REQUEST:     i32 = 3;
const GW_DEADLINE:        i32 = 4;
const GW_BUSY:            i32 = 5;
const GW_INFERENCE_ERROR: i32 = 6;
const GW_CLOSED:          i32 = 7;

const ACCEPT_TICK_MS: i32 = 25;

struct GwListener { token: u64 = 0 }
struct GwConnection { token: u64 = 0 }
struct GwBuffer { data: u64 = 0, len: i64 = 0 }

// Connection layout (16 bytes):
//   0: socket (u64)
//   8: deadline_ns (i64)

// Listener layout (80 bytes):
//   0: socket (u64)
//   8: port (u32), 12: capacity (u32)
//  16: peak_pending (u32), 20: stopped (i32)
//  24: budget_ns (i64)
//  32: mutex (u64)
//  40: cond (u64)
//  48: ring_ptr (u64, capacity * 8)
//  56: ring_head (u32), 60: ring_len (u32)
//  64: closing (i64, atomic)
//  72: acceptor (u64)

fn send_control(fd: u64, tag: u8) {
    let frame = ffi::alloc(5);
    if frame == 0 { return; }
    ffi::store_u8(frame, tag);
    var err: i32 = 0;
    let _ = net::raw_send(fd, frame, 5, err);
    ffi::free(frame);
}

fn conn_destroy(c: u64) {
    if c == 0 { return; }
    net::raw_close(ffi::load_u64(c));
    ffi::free(c);
}

fn transfer(conn: u64, out_ptr: u64, in_ptr: u64, size: i64) -> i32 {
    if size < 0 || (size > 0 && in_ptr == 0 && out_ptr == 0) { return GW_CLOSED; }
    let fd = ffi::load_u64(conn);
    let deadline = ffi::load_i64(conn + 8);
    var off: i64 = 0;
    while off < size {
        let left = deadline - clock_ns();
        if left <= 0 {
            return if in_ptr != 0 && off > 0 { GW_CLOSED } else { GW_DEADLINE };
        }
        let rem = size - off;
        let chunk: i32 = if rem > 2147483647 { 2147483647 } else { rem as! i32 };
        var err: i32 = 0;
        let n = if in_ptr != 0 {
            net::raw_send(fd, in_ptr + (off as u64), chunk, err)
        } else {
            net::raw_recv(fd, out_ptr + (off as u64), chunk, false, err)
        };
        if n > 0 {
            off += n;
            continue;
        }
        if n == 0 {
            return if in_ptr != 0 || off == 0 { GW_CLOSED } else { GW_BAD_REQUEST };
        }
        if n == -3 { continue; } // EINTR
        if n != -2 { return GW_CLOSED; }
        let rem_ns = deadline - clock_ns();
        if rem_ns <= 0 { continue; }
        let wait_ms64 = (rem_ns + 999999) / 1000000;
        let wait_ms: i32 = if wait_ms64 > 2147483647 { 2147483647 } else { wait_ms64 as! i32 };
        var eintr: i32 = 0;
        let ready = net::raw_poll(fd, if in_ptr != 0 { 2 } else { 1 }, wait_ms, eintr);
        if ready < 0 && eintr == 0 { return GW_CLOSED; }
    }
    GW_OK
}

fn expire_pending(lst: u64, now: i64) {
    let cap = ffi::load_u32(lst + 12);
    let ring = ffi::load_u64(lst + 48);
    while ffi::load_u32(lst + 60) > 0 {
        let head = ffi::load_u32(lst + 56);
        let front = ffi::load_u64(ring + (head as u64) * 8);
        if ffi::load_i64(front + 8) > now { break; }
        send_control(ffi::load_u64(front), GW_DEADLINE as! u8);
        conn_destroy(front);
        ffi::store_u32(lst + 56, (head + 1) % cap);
        ffi::store_u32(lst + 60, ffi::load_u32(lst + 60) - 1);
    }
}

export raw "k_cordis_gw_acceptor" fn gw_acceptor(lst: u64) {
    let sock = ffi::load_u64(lst);
    let cap = ffi::load_u32(lst + 12);
    let budget = ffi::load_i64(lst + 24);
    let mu = ffi::load_u64(lst + 32);
    let cv = ffi::load_u64(lst + 40);
    let ring = ffi::load_u64(lst + 48);

    while ffi::atomic_load_i64(lst + 64) == 0 {
        var wait_ms: i32 = ACCEPT_TICK_MS;
        ffi::mutex_lock(mu);
        let now = clock_ns();
        expire_pending(lst, now);
        if ffi::load_u32(lst + 60) > 0 {
            let head = ffi::load_u32(lst + 56);
            let front = ffi::load_u64(ring + (head as u64) * 8);
            let left = ffi::load_i64(front + 8) - now;
            let ms64 = if left <= 0 { 0 } else { (left + 999999) / 1000000 };
            if ms64 < wait_ms { wait_ms = ms64 as! i32; }
        }
        ffi::mutex_unlock(mu);

        var eintr: i32 = 0;
        var ready: i32 = 0;
        if cordis_service::fault_inject("cordis.gateway.poll_eintr") {
            ready = -1;
            eintr = 1;
        } else if cordis_service::fault_inject("cordis.gateway.poll_err") {
            ready = -1;
            eintr = 0;
        } else {
            ready = net::raw_poll(sock, 1, wait_ms, eintr);
        }
        if ready == 0 { continue; }
        if ready < 0 {
            if eintr != 0 { continue; }
            break;
        }

        var retry: i32 = 0;
        var cfd:   u64 = 0;
        var accepted = false;
        if cordis_service::fault_inject("cordis.gateway.accept_retry") {
            retry = 1;
        } else if cordis_service::fault_inject("cordis.gateway.accept_err") {
            retry = 0;
        } else {
            cfd = net::raw_accept(sock, retry);
            accepted = net::raw_valid(cfd);
        }
        if !accepted {
            if retry != 0 { continue; }
            break;
        }
        let deadline = clock_ns() + budget;
        if !net::raw_set_nonblock(cfd, true) || !net::raw_set_nodelay(cfd, true) {
            net::raw_close(cfd);
            continue;
        }
        ffi::mutex_lock(mu);
        expire_pending(lst, clock_ns());
        let plen = ffi::load_u32(lst + 60);
        if plen >= cap {
            send_control(cfd, GW_BUSY as! u8);
            net::raw_close(cfd);
            ffi::mutex_unlock(mu);
            continue;
        }
        let conn = ffi::alloc(16);
        if conn == 0 {
            net::raw_close(cfd);
            ffi::mutex_unlock(mu);
            continue;
        }
        ffi::store_u64(conn, cfd);
        ffi::store_i64(conn + 8, deadline);
        let head = ffi::load_u32(lst + 56);
        let tail = (head + plen) % cap;
        ffi::store_u64(ring + (tail as u64) * 8, conn);
        let nlen = plen + 1;
        ffi::store_u32(lst + 60, nlen);
        if nlen > ffi::load_u32(lst + 16) {
            ffi::store_u32(lst + 16, nlen);
        }
        ffi::cond_signal(cv);
        ffi::mutex_unlock(mu);
    }

    ffi::mutex_lock(mu);
    ffi::store_i32(lst + 20, 1);
    ffi::cond_broadcast(cv);
    ffi::mutex_unlock(mu);
}

export raw "k_gateway_listen_v1" fn gw_listen_v1(port: u32, capacity: u32, budget_ms: u32) -> GwListener {
    if port > 65535 || capacity == 0 || capacity > 1024 || budget_ms == 0 || budget_ms > 3600000 {
        return GwListener {};
    }
    var bound_port: u32 = 0;
    let fd = net::raw_listen_loopback(port as i32, capacity as i32, bound_port);
    if !net::raw_valid(fd) { return GwListener {}; }
    let lst = ffi::alloc(80);
    let mu = ffi::mutex_new();
    let cv = ffi::cond_new();
    let ring = ffi::alloc((capacity as i64) * 8);
    if lst == 0 || mu == 0 || cv == 0 || ring == 0 {
        if ring != 0 { ffi::free(ring); }
        if cv != 0 { ffi::cond_free(cv); }
        if mu != 0 { ffi::mutex_free(mu); }
        ffi::free(lst);
        net::raw_close(fd);
        return GwListener {};
    }
    ffi::store_u64(lst, fd);
    ffi::store_u32(lst + 8, bound_port);
    ffi::store_u32(lst + 12, capacity);
    ffi::store_i64(lst + 24, (budget_ms as i64) * 1000000);
    ffi::store_u64(lst + 32, mu);
    ffi::store_u64(lst + 40, cv);
    ffi::store_u64(lst + 48, ring);
    let th = ffi::thread_spawn_raw(c_fn_ptr(gw_acceptor), lst);
    if th == 0 {
        ffi::free(ring);
        ffi::cond_free(cv);
        ffi::mutex_free(mu);
        ffi::free(lst);
        net::raw_close(fd);
        return GwListener {};
    }
    ffi::store_u64(lst + 72, th);
    GwListener { token: lst }
}

export raw "k_gateway_port_v1" fn gw_port_v1(listener: GwListener) -> u32 {
    if listener.token == 0 { 0 } else { ffi::load_u32(listener.token + 8) }
}

export raw "k_gateway_accept_v1" fn gw_accept_v1(listener: GwListener) -> GwConnection {
    let lst = listener.token;
    if lst == 0 { return GwConnection {}; }
    let mu = ffi::load_u64(lst + 32);
    let cv = ffi::load_u64(lst + 40);
    let cap = ffi::load_u32(lst + 12);
    let ring = ffi::load_u64(lst + 48);
    ffi::mutex_lock(mu);
    while ffi::load_i32(lst + 20) == 0 && ffi::load_u32(lst + 60) == 0 {
        ffi::cond_wait(cv, mu);
    }
    let plen = ffi::load_u32(lst + 60);
    if plen == 0 {
        ffi::mutex_unlock(mu);
        return GwConnection {};
    }
    let head = ffi::load_u32(lst + 56);
    let front = ffi::load_u64(ring + (head as u64) * 8);
    ffi::store_u32(lst + 56, (head + 1) % cap);
    ffi::store_u32(lst + 60, plen - 1);
    ffi::mutex_unlock(mu);
    GwConnection { token: front }
}

export raw "k_gateway_peak_pending_v1" fn gw_peak_pending_v1(listener: GwListener) -> u32 {
    let lst = listener.token;
    if lst == 0 { return 0; }
    let mu = ffi::load_u64(lst + 32);
    ffi::mutex_lock(mu);
    let pk = ffi::load_u32(lst + 16);
    ffi::mutex_unlock(mu);
    pk
}

export raw "k_gateway_close_listener_v1" fn gw_close_listener_v1(listener: GwListener) {
    let lst = listener.token;
    if lst == 0 { return; }
    ffi::atomic_store_i64(lst + 64, 1);
    let th = ffi::load_u64(lst + 72);
    if th != 0 { ffi::thread_join_raw(th); }
    let cap = ffi::load_u32(lst + 12);
    let ring = ffi::load_u64(lst + 48);
    var head = ffi::load_u32(lst + 56);
    var plen = ffi::load_u32(lst + 60);
    while plen > 0 {
        conn_destroy(ffi::load_u64(ring + (head as u64) * 8));
        head = (head + 1) % cap;
        plen -= 1;
    }
    net::raw_close(ffi::load_u64(lst));
    ffi::free(ring);
    ffi::cond_free(ffi::load_u64(lst + 40));
    ffi::mutex_free(ffi::load_u64(lst + 32));
    ffi::free(lst);
}

export raw "k_gateway_connected_v1" fn gw_connected_v1(conn: GwConnection) -> i32 {
    if conn.token != 0 { 1 } else { 0 }
}

export raw "k_gateway_peer_status_v1" fn gw_peer_status_v1(conn: GwConnection) -> i32 {
    let p = conn.token;
    if p == 0 { return GW_CLOSED; }
    if clock_ns() >= ffi::load_i64(p + 8) { return GW_DEADLINE; }
    let tmp = ffi::alloc(1);
    if tmp == 0 { return GW_CLOSED; }
    var err: i32 = 0;
    let n = net::raw_recv(ffi::load_u64(p), tmp, 1, true, err);
    ffi::free(tmp);
    if n > 0 { return GW_BAD_REQUEST; }
    if n == 0 { return GW_CLOSED; }
    if n == -2 || n == -3 { GW_OK } else { GW_CLOSED }
}

export raw "k_gateway_read_v1" fn gw_read_v1(conn: GwConnection, bytes: GwBuffer) -> i32 {
    if conn.token == 0 { return GW_CLOSED; }
    transfer(conn.token, bytes.data, 0, bytes.len)
}

export raw "k_gateway_write_v1" fn gw_write_v1(conn: GwConnection, bytes: GwBuffer) -> i32 {
    if conn.token == 0 { return GW_CLOSED; }
    transfer(conn.token, 0, bytes.data, bytes.len)
}

export raw "k_gateway_finish_v1" fn gw_finish_v1(conn: GwConnection, status: u8) {
    let p = conn.token;
    if p == 0 || status < GW_DONE || status > GW_INFERENCE_ERROR { return; }
    if status != GW_DEADLINE {
        let frame = ffi::alloc(5);
        if frame != 0 {
            ffi::store_u8(frame, status);
            let rc = transfer(p, 0, frame, 5);
            ffi::free(frame);
            if rc != GW_DEADLINE { return; }
        }
    }
    send_control(ffi::load_u64(p), GW_DEADLINE as! u8);
}

export raw "k_gateway_close_connection_v1" fn gw_close_connection_v1(conn: GwConnection) {
    conn_destroy(conn.token);
}
