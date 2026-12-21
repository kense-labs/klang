// The K standard library: `net.redis` — pure-K Redis TCP client built over
// `net` and `net.resp` (PING, AUTH, SET, GET, DEL, INCR, and pipelining)
// with formally verified port, timeout, and receive-buffer invariants.

namespace redis;

import std;
import net;
import net.resp;

root struct Client {
    fd:              i64     = -1,
    rx:              u8[>..] = [],
    rx_pos:          i64     = 0,
    read_timeout_ms: i32     = 5000,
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

fn is_connected(c: const Client&) -> bool {
    return c.fd > 0;
}

fn close(c: Client&) {
    if c.fd > 0 {
        net::close(c.fd);
        c.fd = -1;
    }
    c.rx.clear();
    c.rx_pos = 0;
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
        let n = net::read(c.fd, c.rx, 4096);
        if n <= 0 { break; }
    }
    return got;
}

fn send_raw(c: Client&, wire: const u8[:]) -> bool {
    if c.fd <= 0 { return false; }
    return net::write_all(c.fd, wire);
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
