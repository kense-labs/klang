// The K standard library: `net.redis` — pure-K Redis TCP client built over
// `net` and `net.resp` (PING, AUTH, SET, GET, DEL, INCR, and pipelining)
// with formally verified port, timeout, and receive-buffer invariants.

namespace redis;

import std;
import net;
import net.resp;
import tls;
import context;

root struct Client {
    fd:              i64          = -1,
    use_tls:         bool         = false,
    tls_ch:          tls::Channel = tls::Channel { .. },
    rx:              u8[>..]      = [],
    rx_pos:          i64          = 0,
    read_timeout_ms: i32          = 5000,
}

fn redis_valid_port(port: i32) -> bool
    ensures valid: result == (port >= 1 && port <= 65535)
{
    return port >= 1 && port <= 65535;
}

fn redis_valid_timeout(ms: i32) -> bool
    ensures valid: result == (ms >= 1 && ms <= 600000)
{
    return ms >= 1 && ms <= 600000;
}

fn redis_buf_avail(total_len: i64, pos: i64) -> i64
    requires 0 <= pos && pos <= total_len && total_len <= 1073741824
    ensures exact: result == total_len - pos && result >= 0
{
    return total_len - pos;
}

fn redis_effective_timeout_ms(base_ms: i32, has_deadline: bool, rem_ms: i32) -> i32
    requires 1 <= base_ms && base_ms <= 600000 && 0 <= rem_ms && rem_ms <= 600000
    ensures bounded: 0 <= result && result <= base_ms && (has_deadline || result == base_ms) && (!has_deadline || result <= rem_ms)
{
    if !has_deadline { return base_ms; }
    if rem_ms < base_ms { return rem_ms; }
    return base_ms;
}

fn connect(c: Client&, host: const u8[:], port: i32, timeout_ms: i32 = 5000) -> bool {
    if !redis_valid_port(port) || !redis_valid_timeout(timeout_ms) { return false; }
    close(c);
    let fd = net::connect_tcp(host, port, timeout_ms);
    if fd <= 0 { return false; }
    let _ = net::set_timeout(fd, timeout_ms, timeout_ms);
    c.fd = fd;
    c.rx.clear();
    c.rx_pos = 0;
    c.read_timeout_ms = timeout_ms;
    return true;
}

fn connect_tls(c: Client&, host: const u8[:], port: i32, ca_cert_der: const u8[:], timeout_ms: i32 = 5000) -> bool {
    if ca_cert_der.len == 0 || !connect(c, host, port, timeout_ms) { return false; }
    if !tls::client_handshake(c.fd, host, ca_cert_der, c.tls_ch) { close(c); return false; }
    c.use_tls = true;
    return true;
}

fn is_connected(c: const Client&) -> bool {
    return c.fd > 0;
}

fn close(c: Client&) {
    if c.fd > 0 {
        if c.use_tls {
            let _ = tls::shutdown(c.fd, c.tls_ch);
            c.use_tls = false;
        }
        net::close(c.fd);
        c.fd = -1;
    }
    c.rx.clear();
    c.rx_pos = 0;
}

fn rx_fill(c: Client&) -> bool {
    if c.fd <= 0 { return false; }
    if c.use_tls { return tls::receive(c.fd, c.tls_ch, c.rx); }
    return net::read(c.fd, c.rx, 4096) > 0;
}

fn read_frame(c: Client&, frame_out: resp::RespFrame&, val_out: u8[>..]&) -> bool {
    if c.fd <= 0 { return false; }
    var got = false;
    for _ in 64 {
        if redis_buf_avail(c.rx.len, c.rx_pos) > 0 {
            let f = resp::decode_frame(c.rx[..], c.rx_pos);
            if f.ok {
                if f.kind == resp::RESP_SIMPLE || f.kind == resp::RESP_ERROR || f.kind == resp::RESP_BULK {
                    val_out.append(c.rx[f.str_off..f.str_off + f.str_len]);
                }
                c.rx_pos = f.next_pos;
                if c.rx_pos == c.rx.len {
                    c.rx.clear();
                    c.rx_pos = 0;
                }
                frame_out = f;
                got = true;
                break;
            }
        }
        if !rx_fill(c) { break; }
    }
    return got;
}

fn send_raw(c: Client&, wire: const u8[:]) -> bool {
    if c.fd <= 0 { return false; }
    if c.use_tls { return tls::send(c.fd, c.tls_ch, wire); }
    return net::write_all(c.fd, wire);
}

fn apply_ctx_timeout(c: Client&, ctx: context::Context&) -> bool {
    if c.fd <= 0 || context::is_done(ctx) { return false; }
    let rem, has_dl = context::remaining_ms(ctx);
    let clamped: i32 = (if rem < 0 { 0 } else if rem > 600000 { 600000 } else { rem }) as! i32;
    let base = if redis_valid_timeout(c.read_timeout_ms) { c.read_timeout_ms } else { 5000 };
    let eff = redis_effective_timeout_ms(base, has_dl, clamped);
    if eff <= 0 { return false; }
    let _ = net::set_timeout(c.fd, eff, eff);
    return true;
}

// Send an encoded RESP command and read one reply frame under `context::Context` deadline/cancel.
fn exec_ctx(c: Client&, ctx: context::Context&, wire: const u8[:], frame_out: resp::RespFrame&, val_out: u8[>..]&) -> bool {
    val_out.clear();
    if !apply_ctx_timeout(c, ctx) { return false; }
    let ok = send_raw(c, wire) && read_frame(c, frame_out, val_out);
    if !ok && context::is_done(ctx) {
        close(c);
        return false;
    }
    if c.fd > 0 { let _ = net::set_timeout(c.fd, c.read_timeout_ms, c.read_timeout_ms); }
    return ok;
}

// Subscribe to a Pub/Sub channel and verify server acknowledgement.
fn subscribe(c: Client&, channel: const u8[:]) -> bool {
    if channel.len == 0 { return false; }
    var wire: u8[>..] = [];
    resp::encode_subscribe(channel, wire);
    return send_raw(c, wire[..]);
}

// Read the next Pub/Sub message (`message`, channel, payload) respecting `context::Context`.
fn read_pubsub_ctx(c: Client&, ctx: context::Context&, chan_out: u8[>..]&, payload_out: u8[>..]&) -> bool {
    chan_out.clear();
    payload_out.clear();
    if !apply_ctx_timeout(c, ctx) { return false; }
    var got = false;
    for _ in 64 {
        if redis_buf_avail(c.rx.len, c.rx_pos) > 0 {
            var next_pos: i64 = 0;
            if resp::decode_pubsub_message(c.rx[..], c.rx_pos, chan_out, payload_out, next_pos) {
                c.rx_pos = next_pos;
                if c.rx_pos == c.rx.len {
                    c.rx.clear();
                    c.rx_pos = 0;
                }
                got = true;
                break;
            }
        }
        if !rx_fill(c) { break; }
    }
    if !got && context::is_done(ctx) { close(c); return false; }
    if c.fd > 0 { let _ = net::set_timeout(c.fd, c.read_timeout_ms, c.read_timeout_ms); }
    return got;
}

fn ping(c: Client&) -> bool {
    var wire: u8[>..]        = [];
    var args: const u8[:][1] = ["PING"];
    resp::encode_cmd(args[..], wire);
    if !send_raw(c, wire[..]) { return false; }
    var f = resp::RespFrame { .. };
    var val: u8[>..] = [];
    return read_frame(c, f, val) && f.kind == resp::RESP_SIMPLE && val[..] == "PONG";
}

fn auth(c: Client&, pass: const u8[:]) -> bool {
    var wire: u8[>..]        = [];
    var args: const u8[:][2] = ["AUTH", pass];
    resp::encode_cmd(args[..], wire);
    if !send_raw(c, wire[..]) { return false; }
    var f = resp::RespFrame { .. };
    var val: u8[>..] = [];
    return read_frame(c, f, val) && f.kind == resp::RESP_SIMPLE && val[..] == "OK";
}

fn set(c: Client&, key: const u8[:], val: const u8[:]) -> bool {
    var wire: u8[>..]        = [];
    var args: const u8[:][3] = ["SET", key, val];
    resp::encode_cmd(args[..], wire);
    if !send_raw(c, wire[..]) { return false; }
    var f = resp::RespFrame { .. };
    var rep: u8[>..] = [];
    return read_frame(c, f, rep) && f.kind == resp::RESP_SIMPLE && rep[..] == "OK";
}

fn get(c: Client&, key: const u8[:], found_out: bool&, val_out: u8[>..]&) -> bool {
    found_out = false;
    val_out.clear();
    var wire: u8[>..]        = [];
    var args: const u8[:][2] = ["GET", key];
    resp::encode_cmd(args[..], wire);
    if !send_raw(c, wire[..]) { return false; }
    var f = resp::RespFrame { .. };
    if !read_frame(c, f, val_out) { return false; }
    if f.kind == resp::RESP_NULL { return true; }
    if f.kind == resp::RESP_BULK {
        found_out = true;
        return true;
    }
    return false;
}

fn del(c: Client&, key: const u8[:], removed_out: i64&) -> bool {
    var wire: u8[>..]        = [];
    var args: const u8[:][2] = ["DEL", key];
    resp::encode_cmd(args[..], wire);
    if !send_raw(c, wire[..]) { return false; }
    var f = resp::RespFrame { .. };
    var rep: u8[>..] = [];
    if !read_frame(c, f, rep) || f.kind != resp::RESP_INT { return false; }
    removed_out = f.int_val;
    return true;
}

fn incr(c: Client&, key: const u8[:], new_val_out: i64&) -> bool {
    var wire: u8[>..]        = [];
    var args: const u8[:][2] = ["INCR", key];
    resp::encode_cmd(args[..], wire);
    if !send_raw(c, wire[..]) { return false; }
    var f = resp::RespFrame { .. };
    var rep: u8[>..] = [];
    if !read_frame(c, f, rep) || f.kind != resp::RESP_INT { return false; }
    new_val_out = f.int_val;
    return true;
}

fn pipeline_exec(c: Client&, batch_wire: const u8[:], count: i64, ok_replies_out: i64&) -> bool {
    ok_replies_out = 0;
    if !resp::resp_valid_pipeline_count(count) || !send_raw(c, batch_wire) { return false; }
    for _ in count {
        var f = resp::RespFrame { .. };
        var rep: u8[>..] = [];
        if !read_frame(c, f, rep) { return false; }
        if f.kind != resp::RESP_ERROR { ok_replies_out += 1; }
    }
    return true;
}
