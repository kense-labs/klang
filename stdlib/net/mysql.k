// The K standard library: `net.mysql` — pure-K MySQL v10 binary packet wire
// protocol (`InitialHandshakeV10` parser, `COM_PING`/`COM_QUERY`/`COM_QUIT`
// encoders, `OK`/`ERR` packet parser, and MySQL 8 `caching_sha2_password`
// SHA-256 scramble) with formally verified packet-length and command bounds.

namespace mysql;

import std;
import crypto;
import net;
import tls;
import context;
import sql;

const CMD_QUIT:  u8 = 0x01;
const CMD_PING:  u8 = 0x0e;
const CMD_QUERY: u8 = 0x03;

const PKT_OK:  u8 = 0x00;
const PKT_EOF: u8 = 0xfe;
const PKT_ERR: u8 = 0xff;

const MAX_PACKET_PAYLOAD: i64 = 16777215; // 2^24 - 1

struct Packet {
    seq_id:      u8   = 0,
    payload_off: i64  = 0,
    payload_len: i64  = 0,
    next_pos:    i64  = 0,
    ok:          bool = false,
}

root struct HandshakeV10 {
    proto_ver:   u8      = 0,
    server_ver:  u8[>..] = [],
    conn_id:     u32     = 0,
    scramble:    u8[>..] = [],
    plugin_name: u8[>..] = [],
}

root struct ErrPacket {
    code:     u16     = 0,
    sqlstate: u8[>..] = [],
    message:  u8[>..] = [],
}

root struct Client {
    fd:              i64          = -1,
    use_tls:         bool         = false,
    tls_ch:          tls::Channel = tls::Channel { .. },
    rx:              u8[>..]      = [],
    rx_pos:          i64          = 0,
    read_timeout_ms: i32          = 5000,
    server_ver:      u8[>..]      = [],
    last_err_code:   u16          = 0,
    last_err_state:  u8[>..]      = [],
    last_err_msg:    u8[>..]      = [],
}

fn mysql_valid_port(port: i32) -> bool
    ensures valid: result == (1 <= port && port <= 65535)
{
    return 1 <= port && port <= 65535;
}

fn mysql_valid_timeout(ms: i32) -> bool
    ensures valid: result == (1 <= ms && ms <= 600000)
{
    return 1 <= ms && ms <= 600000;
}

fn mysql_valid_payload_len(n: i64) -> bool
    ensures valid: result == (0 <= n && n <= MAX_PACKET_PAYLOAD)
{
    return 0 <= n && n <= MAX_PACKET_PAYLOAD;
}

// MySQL packet wire length = 3B LE length + 1B seq_id + payload_len.
fn mysql_packet_wire_len(payload_len: i64) -> i64
    requires 0 <= payload_len && payload_len <= MAX_PACKET_PAYLOAD
    ensures exact: result == payload_len + 4 && result >= 4
{
    return payload_len + 4;
}

fn mysql_valid_cmd(cmd: u8) -> bool
    ensures valid: result == (cmd == CMD_QUIT || cmd == CMD_QUERY || cmd == CMD_PING)
{
    return cmd == CMD_QUIT || cmd == CMD_QUERY || cmd == CMD_PING;
}

fn mysql_effective_timeout_ms(base_ms: i32, has_deadline: bool, rem_ms: i32) -> i32
    requires 1 <= base_ms && base_ms <= 600000 && 0 <= rem_ms && rem_ms <= 600000
    ensures bounded: 0 <= result && result <= base_ms && (has_deadline || result == base_ms) && (!has_deadline || result <= rem_ms)
{
    if !has_deadline { return base_ms; }
    if rem_ms < base_ms { return rem_ms; }
    return base_ms;
}

fn read_le16(buf: const u8[:], pos: i64) -> u16 {
    return buf[pos] | ((buf[pos + 1] as! u16) << 8);
}

fn read_le24(buf: const u8[:], pos: i64) -> i64 {
    return buf[pos] | ((buf[pos + 1] as! i64) << 8) | ((buf[pos + 2] as! i64) << 16);
}

fn read_le32(buf: const u8[:], pos: i64) -> u32 {
    return buf[pos] | ((buf[pos + 1] as! u32) << 8) |
           ((buf[pos + 2] as! u32) << 16) | ((buf[pos + 3] as! u32) << 24);
}

fn encode_packet(seq_id: u8, payload: const u8[:], out: u8[>..]&) -> bool {
    if !mysql_valid_payload_len(payload.len) { return false; }
    let n = payload.len as! u32;
    out.push((n & 0xff) as! u8);
    out.push(((n >> 8) & 0xff) as! u8);
    out.push(((n >> 16) & 0xff) as! u8);
    out.push(seq_id);
    if payload.len > 0 { out.append(payload); }
    return true;
}

fn encode_cmd(cmd: u8, arg: const u8[:], out: u8[>..]&) -> bool {
    if !mysql_valid_cmd(cmd) || arg.len >= MAX_PACKET_PAYLOAD { return false; }
    var pl: u8[>..] = [];
    pl.push(cmd);
    if arg.len > 0 { pl.append(arg); }
    return encode_packet(0, pl[..], out);
}

fn decode_packet(buf: const u8[:], pos: i64) -> Packet {
    if pos < 0 || pos + 4 > buf.len { return Packet { .. }; }
    let plen = read_le24(buf, pos);
    let wlen = mysql_packet_wire_len(plen);
    if pos + wlen > buf.len { return Packet { .. }; }
    return Packet {
        seq_id:      buf[pos + 3],
        payload_off: pos + 4,
        payload_len: plen,
        next_pos:    pos + wlen,
        ok:          true,
    };
}

// Parse MySQL InitialHandshakeV10 packet payload (protocol version 10).
fn parse_handshake_v10(payload: const u8[:], out: HandshakeV10&) -> bool {
    out.proto_ver = 0;
    out.server_ver.clear();
    out.conn_id = 0;
    out.scramble.clear();
    out.plugin_name.clear();
    if payload.len < 24 || payload[0] != 10 { return false; }
    out.proto_ver = 10;
    var p: i64 = 1;
    while p < payload.len && payload[p] != 0 { p += 1; }
    if p >= payload.len { return false; }
    out.server_ver.append(payload[1..p]);
    p += 1; // skip NUL
    if p + 4 + 8 + 1 + 2 + 1 + 2 + 2 + 1 + 10 > payload.len { return false; }
    out.conn_id = read_le32(payload, p);
    p += 4;
    out.scramble.append(payload[p..p + 8]); // auth-plugin-data-part-1
    p += 8 + 1;                             // skip filler 0x00
    p += 2 + 1 + 2 + 2 + 1 + 10;            // cap_lo, charset, status, cap_hi, auth_len, reserved
    if p + 12 <= payload.len {
        out.scramble.append(payload[p..p + 12]); // auth-plugin-data-part-2 (12 bytes)
        p += 13;                                 // skip trailing NUL of part-2
        if p < payload.len {
            let pstart = p;
            while p < payload.len && payload[p] != 0 { p += 1; }
            out.plugin_name.append(payload[pstart..p]);
        }
    }
    return true;
}

// Parse MySQL ERR_Packet (0xFF + u16 error_code + optional '#' + 5B SQLSTATE + message).
fn parse_err_packet(payload: const u8[:], out: ErrPacket&) -> bool {
    out.code = 0;
    out.sqlstate.clear();
    out.message.clear();
    if payload.len < 3 || payload[0] != PKT_ERR { return false; }
    out.code = read_le16(payload, 1);
    var p: i64 = 3;
    if p + 6 <= payload.len && payload[p] == '#' {
        out.sqlstate.append(payload[p + 1..p + 6]);
        p += 6;
    }
    if p < payload.len { out.message.append(payload[p..]); }
    return true;
}

// MySQL 8.0+ `caching_sha2_password` scramble:
// XOR(SHA256(password), SHA256(SHA256(SHA256(password)) || nonce20)).
fn caching_sha2_scramble(password: const u8[:], nonce: const u8[:], out32: u8[>..]&) -> bool {
    if nonce.len == 0 { return false; }
    let h1 = crypto::sha256(password);
    let h2 = crypto::sha256(h1[..]);
    var combo: u8[>..] = [];
    combo.append(h2[..]);
    combo.append(nonce);
    let h3 = crypto::sha256(combo[..]);
    out32.clear();
    for i in 32 { out32.push(h1[i] ^ h3[i]); }
    return true;
}

// Encode a MySQL SSLRequest packet (seq_id=1, CLIENT_SSL 0x00000800 set).
fn encode_ssl_request(has_db: bool, out: u8[>..]&) -> bool {
    var pl: u8[>..] = [];
    let cap_b0: u8 = if has_db { 0x08 } else { 0x00 };
    pl.push(cap_b0); pl.push(0x8a); pl.push(0x08); pl.push(0x00);
    pl.push(0x00); pl.push(0x00); pl.push(0x00); pl.push(0x01);
    pl.push(0x2d);
    for _ in 23 { pl.push(0); }
    return encode_packet(1, pl[..], out);
}

fn encode_handshake_resp41_ex(seq_id: u8, use_ssl: bool, user: const u8[:], auth_resp: const u8[:],
                              db: const u8[:], plugin: const u8[:], out: u8[>..]&) -> bool {
    if user.len == 0 || auth_resp.len > 255 { return false; }
    var pl: u8[>..] = [];
    let cap_b0: u8 = if db.len > 0 { 0x08 } else { 0x00 };
    let cap_b1: u8 = if use_ssl { 0x8a } else { 0x82 };
    pl.push(cap_b0); pl.push(cap_b1); pl.push(0x08); pl.push(0x00);
    pl.push(0x00); pl.push(0x00); pl.push(0x00); pl.push(0x01);
    pl.push(0x2d);
    for _ in 23 { pl.push(0); }
    pl.append(user); pl.push(0);
    pl.push(auth_resp.len as! u8);
    if auth_resp.len > 0 { pl.append(auth_resp); }
    if db.len > 0 { pl.append(db); pl.push(0); }
    if plugin.len > 0 { pl.append(plugin); pl.push(0); }
    return encode_packet(seq_id, pl[..], out);
}

// Encode a MySQL HandshakeResponse41 packet (CLIENT_PROTOCOL_41 | CLIENT_SECURE_CONNECTION | CLIENT_PLUGIN_AUTH).
fn encode_handshake_resp41(user: const u8[:], auth_resp: const u8[:], db: const u8[:], plugin: const u8[:], out: u8[>..]&) -> bool {
    return encode_handshake_resp41_ex(1, false, user, auth_resp, db, plugin, out);
}

fn tx_write(c: Client&, data: const u8[:]) -> bool {
    if c.fd <= 0 { return false; }
    if c.use_tls { return tls::send(c.fd, c.tls_ch, data); }
    return net::write_all(c.fd, data);
}

fn rx_fill(c: Client&) -> bool {
    if c.fd <= 0 { return false; }
    if c.use_tls { return tls::receive(c.fd, c.tls_ch, c.rx); }
    return net::read(c.fd, c.rx, 4096) > 0;
}

fn is_connected(c: const Client&) -> bool {
    return c.fd > 0;
}

fn close(c: Client&) {
    if c.fd > 0 {
        var quit: u8[>..] = [];
        let _ = encode_cmd(CMD_QUIT, "", quit);
        let _ = tx_write(c, quit[..]);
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

fn read_packet(c: Client&, payload_out: u8[>..]&) -> bool {
    payload_out.clear();
    if c.fd <= 0 { return false; }
    var got = false;
    for _ in 64 {
        if c.rx.len - c.rx_pos >= 4 {
            let p = decode_packet(c.rx[..], c.rx_pos);
            if p.ok {
                if p.payload_len > 0 {
                    payload_out.append(c.rx[p.payload_off..p.payload_off + p.payload_len]);
                }
                c.rx_pos = p.next_pos;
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
    return got;
}

fn connect_inner(c: Client&, host: const u8[:], port: i32, user: const u8[:], password: const u8[:],
                 db: const u8[:], ca_cert_der: const u8[:], use_tls: bool, timeout_ms: i32) -> bool {
    if !mysql_valid_port(port) || !mysql_valid_timeout(timeout_ms) || user.len == 0 { return false; }
    if use_tls && ca_cert_der.len == 0 { return false; }
    close(c);
    c.server_ver.clear();
    c.last_err_code = 0;
    c.last_err_state.clear();
    c.last_err_msg.clear();
    let fd = net::connect_tcp(host, port, timeout_ms);
    if fd <= 0 { return false; }
    let _ = net::set_timeout(fd, timeout_ms, timeout_ms);
    c.fd = fd;
    c.read_timeout_ms = timeout_ms;

    var pkt: u8[>..] = [];
    if !read_packet(c, pkt) { close(c); return false; }
    var hs = HandshakeV10 { .. };
    if !parse_handshake_v10(pkt[..], hs) { close(c); return false; }
    c.server_ver.append(hs.server_ver[..]);

    var resp_seq: u8 = 1;
    if use_tls {
        var ssl_req: u8[>..] = [];
        let _ = encode_ssl_request(db.len > 0, ssl_req);
        if !net::write_all(c.fd, ssl_req[..]) { close(c); return false; }
        if !tls::client_handshake(c.fd, host, ca_cert_der, c.tls_ch) { close(c); return false; }
        c.use_tls = true;
        resp_seq = 2;
    }

    var auth_resp: u8[>..] = [];
    if password.len > 0 && hs.scramble.len > 0 {
        if !caching_sha2_scramble(password, hs.scramble[..], auth_resp) { close(c); return false; }
    }
    var wire: u8[>..] = [];
    if !encode_handshake_resp41_ex(resp_seq, use_tls, user, auth_resp[..], db, hs.plugin_name[..], wire) { close(c); return false; }
    if !tx_write(c, wire[..]) { close(c); return false; }

    if !read_packet(c, pkt) { close(c); return false; }
    // MySQL 8.x caching_sha2_password AuthMoreData (0x01):
    //   0x01 0x03 = fast auth succeeded -> followed immediately by OK_Packet (0x00)
    //   0x01 0x04 = full auth required -> over TLS, send NUL-terminated password then read OK_Packet
    if pkt.len >= 2 && pkt[0] == 0x01 {
        if pkt[1] == 0x03 {
            if !read_packet(c, pkt) { close(c); return false; }
        } else if pkt[1] == 0x04 && use_tls {
            var pw_pl: u8[>..] = [];
            pw_pl.append(password);
            pw_pl.push(0);
            var pw_wire: u8[>..] = [];
            let pw_ok = encode_packet(resp_seq + 2, pw_pl[..], pw_wire) && tx_write(c, pw_wire[..]);
            secure_zero(pw_pl[..]);
            secure_zero(pw_wire[..]);
            if !pw_ok { close(c); return false; }
            if !read_packet(c, pkt) { close(c); return false; }
        }
    }
    if pkt.len > 0 && pkt[0] == PKT_OK { return true; }
    if pkt.len > 0 && pkt[0] == PKT_ERR {
        var ep = ErrPacket { .. };
        if parse_err_packet(pkt[..], ep) {
            c.last_err_code = ep.code;
            c.last_err_state.clear(); c.last_err_state.append(ep.sqlstate[..]);
            c.last_err_msg.clear(); c.last_err_msg.append(ep.message[..]);
        }
    }
    close(c);
    return false;
}

// Connect to a MySQL 8 server over TCP using InitialHandshakeV10 + caching_sha2_password.
fn connect(c: Client&, host: const u8[:], port: i32, user: const u8[:], password: const u8[:],
           db: const u8[:], timeout_ms: i32 = 5000) -> bool {
    return connect_inner(c, host, port, user, password, db, "", false, timeout_ms);
}

// Connect to a MySQL 8 server upgrading via SSLRequest to pure-K TLS 1.3.
fn connect_tls(c: Client&, host: const u8[:], port: i32, user: const u8[:], password: const u8[:],
               db: const u8[:], ca_cert_der: const u8[:], timeout_ms: i32 = 5000) -> bool {
    return connect_inner(c, host, port, user, password, db, ca_cert_der, true, timeout_ms);
}

fn ping(c: Client&) -> bool {
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    let _ = encode_cmd(CMD_PING, "", wire);
    if !tx_write(c, wire[..]) { return false; }
    var pkt: u8[>..] = [];
    if !read_packet(c, pkt) { return false; }
    return pkt.len > 0 && pkt[0] == PKT_OK;
}

// Execute a COM_QUERY statement and return the raw first reply packet (OK/ERR/Resultset header).
fn query(c: Client&, sql: const u8[:], reply_out: u8[>..]&) -> bool {
    reply_out.clear();
    if c.fd <= 0 || sql.len == 0 { return false; }
    var wire: u8[>..] = [];
    if !encode_cmd(CMD_QUERY, sql, wire) || !tx_write(c, wire[..]) { return false; }
    if !read_packet(c, reply_out) { return false; }
    if reply_out.len > 0 && reply_out[0] == PKT_ERR {
        var ep = ErrPacket { .. };
        if parse_err_packet(reply_out[..], ep) {
            c.last_err_code = ep.code;
            c.last_err_state.clear(); c.last_err_state.append(ep.sqlstate[..]);
            c.last_err_msg.clear(); c.last_err_msg.append(ep.message[..]);
        }
        return false;
    }
    return reply_out.len > 0;
}

// Execute a COM_QUERY with `context::Context` cancellation/deadline and typed `sql::Params`.
fn query_ctx(c: Client&, ctx: context::Context&, sql_text: const u8[:], params: sql::Params&, reply_out: u8[>..]&) -> bool {
    reply_out.clear();
    if c.fd <= 0 || context::is_done(ctx) { return false; }
    let rem, has_dl = context::remaining_ms(ctx);
    let clamped: i32 = (if rem < 0 { 0 } else if rem > 600000 { 600000 } else { rem }) as! i32;
    let base = if mysql_valid_timeout(c.read_timeout_ms) { c.read_timeout_ms } else { 5000 };
    let eff = mysql_effective_timeout_ms(base, has_dl, clamped);
    if eff <= 0 { return false; }
    let _ = net::set_timeout(c.fd, eff, eff);
    c.last_err_code = 0;
    var bound: u8[>..] = [];
    var ok = false;
    if sql::count(params) > 0 {
        if !sql::bind_query(sql_text, params, bound) { return false; }
        ok = query(c, bound[..], reply_out);
    } else {
        ok = query(c, sql_text, reply_out);
    }
    if !ok && (context::is_done(ctx) || c.last_err_code == 0) {
        close(c);
        return false;
    }
    if c.fd > 0 { let _ = net::set_timeout(c.fd, c.read_timeout_ms, c.read_timeout_ms); }
    return ok;
}
