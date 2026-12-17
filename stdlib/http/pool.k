// The K standard library: `http.pool` — bounded HTTP/1.1 Keep-Alive TCP/TLS
// connection pool with per-host & global capacity conservation, idle TTL eviction,
// LIFO hot-connection reuse, and non-blocking peer-EOF liveness probing.

namespace http_pool;

import std;
import os;
import net;
import tls;
import time;

struct IdleConn {
    is_tls:     bool      = false,
    host_off:   i64       = 0,
    host_len:   i64       = 0,
    port:       i32       = 0,
    sock:       i64       = 0,
    tc:         tls::Conn = tls::Conn { .. },
    expires_ns: i64       = 0,
}

root struct Pool {
    max_total:    i64           = 32,
    max_per_host: i64           = 8,
    idle_ttl_ms:  i64           = 30000,
    host_pool:    u8[>..]       = [],
    conns:        IdleConn[>..] = [],
}

fn close_entry(e: IdleConn&) {
    if e.is_tls && tls::conn_valid(e.tc) { tls::conn_close(e.tc, false); }
    if e.sock > 0 {
        net::close(e.sock);
        e.sock = 0;
    }
}

// Initialize or reconfigure a bounded Keep-Alive connection pool.
fn pool_init(p: Pool&, max_total: i64 = 32, max_per_host: i64 = 8, idle_ttl_ms: i64 = 30000) {
    pool_close_all(p);
    p.max_total = if max_total < 1 { 1 } else { max_total };
    p.max_per_host = if max_per_host < 1 { 1 } else if max_per_host > p.max_total { p.max_total } else { max_per_host };
    p.idle_ttl_ms = if idle_ttl_ms < 1 { 1 } else { idle_ttl_ms };
}

fn pool_len(p: Pool&) -> i64 { return p.conns.len; }

fn entry_matches(p: Pool&, idx: i64, is_tls: bool, host: const u8[:], port: i32) -> bool {
    let e = p.conns[idx];
    return e.is_tls == is_tls && e.port == port && p.host_pool[e.host_off..e.host_off + e.host_len] == host;
}

fn pool_host_len(p: Pool&, is_tls: bool, host: const u8[:], port: i32) -> i64 {
    var cnt: i64 = 0;
    for i in p.conns.len {
        if entry_matches(p, i, is_tls, host, port) { cnt += 1; }
    }
    return cnt;
}

fn remove_at(p: Pool&, idx: i64) {
    let last = p.conns.len - 1;
    if idx != last { p.conns[idx] = p.conns[last]; }
    p.conns.pop();
    if p.conns.len == 0 { p.host_pool.clear(); }
}

// Close and evict all connections whose idle TTL has expired. Returns evicted count.
fn pool_evict_expired(p: Pool&) -> i64 {
    let now = time::monotonic_ns();
    var evicted: i64 = 0;
    var i:       i64 = 0;
    while i < p.conns.len {
        if now >= p.conns[i].expires_ns {
            var e = p.conns[i];
            remove_at(p, i);
            close_entry(e);
            evicted += 1;
        } else {
            i += 1;
        }
    }
    return evicted;
}

// Acquire a live idle connection for `(is_tls, host, port)` in LIFO order.
// Automatically skips & closes expired connections and connections closed by peer (poll_read > 0).
fn pool_acquire(p: Pool&, is_tls: bool, host: const u8[:], port: i32,
                sock_out: i64&, tls_out: tls::Conn&) -> bool {
    let now = time::monotonic_ns();
    var i = p.conns.len;
    while i > 0 {
        i -= 1;
        if !entry_matches(p, i, is_tls, host, port) { continue; }
        var e = p.conns[i];
        remove_at(p, i);
        if now >= e.expires_ns {
            close_entry(e);
            continue;
        }
        // An idle HTTP/1.1 keep-alive connection must have no unread bytes or EOF/RST pending.
        let pr = net::poll_read(e.sock, 0);
        if pr != 0 {
            close_entry(e);
            continue;
        }
        sock_out = e.sock;
        tls_out = e.tc;
        return true;
    }
    return false;
}

// Return an idle connection to the pool. Enforces `max_per_host` and `max_total` conservation;
// if over capacity or invalid, closes the connection cleanly and returns false.
fn pool_release(p: Pool&, is_tls: bool, host: const u8[:], port: i32,
                sock: i64&, tc: tls::Conn&) -> bool {
    let _ = pool_evict_expired(p);
    let invalid = sock <= 0 || host.len == 0 || port <= 0 || port > 65535 || (is_tls && !tls::conn_valid(tc));
    if invalid || p.conns.len >= p.max_total || pool_host_len(p, is_tls, host, port) >= p.max_per_host {
        var tmp = IdleConn { is_tls: is_tls, sock: sock, tc: tc };
        close_entry(tmp);
        sock = 0;
        tc = tls::Conn { .. };
        return false;
    }
    let hoff = p.host_pool.len;
    p.host_pool.append(host);
    p.conns.push(IdleConn {
        is_tls:     is_tls,
        host_off:   hoff,
        host_len:   host.len,
        port:       port,
        sock:       sock,
        tc:         tc,
        expires_ns: time::monotonic_ns() + p.idle_ttl_ms * 1000000,
    });
    sock = 0;
    tc = tls::Conn { .. };
    return true;
}

// Close all idle connections and reset pool storage.
fn pool_close_all(p: Pool&) {
    for i in p.conns.len {
        var e = p.conns[i];
        close_entry(e);
    }
    p.conns.clear();
    p.host_pool.clear();
}
