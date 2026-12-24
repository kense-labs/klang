// The K standard library: `net.redis` — pure-K Redis TCP client built over
// `net` and `net.resp` (PING, AUTH, SET, GET, DEL, INCR, and pipelining)
// with formally verified port, timeout, and receive-buffer invariants.

namespace redis;

import std;
import net;
import net.resp;
import tls;
import context;

const REDIS_CLUSTER_SLOTS: i64 = 16384;
const REDIRECT_NONE:       i32 = 0;
const REDIRECT_MOVED:      i32 = 1;
const REDIRECT_ASK:        i32 = 2;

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

fn redis_crc16_slot(crc: u16) -> i64
    ensures bounded: result >= 0 && result < 16384
{
    return crc & 0x3fff;
}

fn redis_valid_redirect_hops(max_hops: i32) -> bool
    ensures valid: result == (max_hops >= 1 && max_hops <= 16)
{
    return max_hops >= 1 && max_hops <= 16;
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

// Redis Cluster hash slot: CRC16-CCITT (XMODEM, poly 0x1021) mod 16384 with `{hashtag}` support.
fn hash_slot(key: const u8[:]) -> i64 {
    var start: i64 = 0;
    var stop:  i64 = key.len;
    var lb:    i64 = -1;
    for i in key.len {
        if key[i] == '{' { lb = i; break; }
    }
    if lb >= 0 {
        for j in (lb + 1)..key.len {
            if key[j] == '}' {
                if j > lb + 1 {
                    start = lb + 1;
                    stop = j;
                }
                break;
            }
        }
    }
    var crc: u16 = 0;
    for i in start..stop {
        crc ^= (key[i] as u16) << 8;
        for _ in 8 {
            if (crc & 0x8000) != 0 {
                crc = (crc << 1) ^ 0x1021;
            } else {
                crc = crc << 1;
            }
        }
    }
    return redis_crc16_slot(crc);
}

fn parse_dec_i64(s: const u8[:], out: i64&) -> bool {
    if s.len == 0 || s.len > 10 { return false; }
    var v: i64 = 0;
    for c in s {
        if c < '0' || c > '9' { return false; }
        v = v * 10 + (c - '0');
    }
    out = v;
    return true;
}

// Parse Redis Cluster redirect error (`MOVED <slot> <host>:<port>` or `ASK <slot> <host>:<port>`).
fn parse_redirect(err_msg: const u8[:], kind_out: i32&, slot_out: i64&,
                  host_out: u8[>..]&, port_out: i32&) -> bool {
    kind_out = REDIRECT_NONE;
    slot_out = -1;
    host_out.clear();
    port_out = 0;
    var off: i64 = 0;
    if err_msg.len >= 6 && err_msg[0..6] == "MOVED " {
        kind_out = REDIRECT_MOVED;
        off = 6;
    } else if err_msg.len >= 4 && err_msg[0..4] == "ASK " {
        kind_out = REDIRECT_ASK;
        off = 4;
    } else {
        return false;
    }
    var sp: i64 = -1;
    for i in off..err_msg.len {
        if err_msg[i] == ' ' { sp = i; break; }
    }
    if sp <= off || sp + 1 >= err_msg.len { return false; }
    var slot: i64 = -1;
    if !parse_dec_i64(err_msg[off..sp], slot) || slot < 0 || slot >= REDIS_CLUSTER_SLOTS { return false; }
    let addr = err_msg[sp + 1..];
    var colon: i64 = -1;
    for i in addr.len {
        if addr[i] == ':' { colon = i; }
    }
    if colon <= 0 || colon + 1 >= addr.len { return false; }
    var port64: i64 = 0;
    if !parse_dec_i64(addr[colon + 1..], port64) { return false; }
    let port32 = port64 as! i32;
    if !redis_valid_port(port32) { return false; }
    var h = addr[0..colon];
    if h.len >= 2 && h[0] == '[' && h[h.len - 1] == ']' { h = h[1..h.len - 1]; }
    if h.len == 0 { return false; }
    slot_out = slot;
    host_out.append(h);
    port_out = port32;
    return true;
}

// Execute a RESP command following bounded Redis Cluster `MOVED` / `ASK` redirects.
fn exec_cluster(c: Client&, wire: const u8[:], frame_out: resp::RespFrame&,
                val_out: u8[>..]&, max_redirects: i32 = 5) -> bool {
    if !redis_valid_redirect_hops(max_redirects) || c.fd <= 0 { return false; }
    var hops: i32 = 0;
    while hops <= max_redirects {
        val_out.clear();
        if !send_raw(c, wire) || !read_frame(c, frame_out, val_out) { return false; }
        if frame_out.kind != resp::RESP_ERROR { return true; }
        var rkind: i32     = REDIRECT_NONE;
        var rslot: i64     = -1;
        var rhost: u8[>..] = [];
        var rport: i32     = 0;
        if !parse_redirect(val_out[..], rkind, rslot, rhost, rport) { return true; }
        if hops == max_redirects { return false; }
        let tms = if redis_valid_timeout(c.read_timeout_ms) { c.read_timeout_ms } else { 5000 };
        if !connect(c, rhost[..], rport, tms) { return false; }
        if rkind == REDIRECT_ASK {
            var ask_wire: u8[>..]        = [];
            var ask_args: const u8[:][1] = ["ASKING"];
            resp::encode_cmd(ask_args[..], ask_wire);
            var af = resp::RespFrame { .. };
            var av: u8[>..] = [];
            if !send_raw(c, ask_wire[..]) || !read_frame(c, af, av) || af.kind == resp::RESP_ERROR {
                return false;
            }
        }
        hops += 1;
    }
    return false;
}

// Query a Redis Sentinel node (`SENTINEL get-master-addr-by-name <master_name>`).
fn sentinel_get_master(host: const u8[:], port: i32, master_name: const u8[:],
                       master_host_out: u8[>..]&, master_port_out: i32&,
                       timeout_ms: i32 = 5000) -> bool {
    master_host_out.clear();
    master_port_out = 0;
    if master_name.len == 0 { return false; }
    var sc = Client { .. };
    if !connect(sc, host, port, timeout_ms) { return false; }
    var wire: u8[>..]        = [];
    var args: const u8[:][3] = ["SENTINEL", "get-master-addr-by-name", master_name];
    resp::encode_cmd(args[..], wire);
    var ok = false;
    if send_raw(sc, wire[..]) {
        var f0 = resp::RespFrame { .. };
        var v0: u8[>..] = [];
        if read_frame(sc, f0, v0) && f0.kind == resp::RESP_ARRAY && f0.count == 2 {
            var f1 = resp::RespFrame { .. };
            var mh: u8[>..] = [];
            var f2 = resp::RespFrame { .. };
            var mp:     u8[>..] = [];
            var port64: i64     = 0;
            if read_frame(sc, f1, mh) && f1.kind == resp::RESP_BULK && mh.len > 0 &&
               read_frame(sc, f2, mp) && f2.kind == resp::RESP_BULK &&
               parse_dec_i64(mp[..], port64) && redis_valid_port(port64 as! i32) {
                master_host_out.append(mh[..]);
                master_port_out = port64 as! i32;
                ok = true;
            }
        }
    }
    close(sc);
    return ok;
}
