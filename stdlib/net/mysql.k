// The K standard library: `net.mysql` — pure-K MySQL v10 binary packet wire
// protocol (`InitialHandshakeV10` parser, `COM_PING`/`COM_QUERY`/`COM_QUIT`
// encoders, `OK`/`ERR` packet parser, and MySQL 8 `caching_sha2_password`
// SHA-256 scramble) with formally verified packet-length and command bounds.

namespace mysql;

import std;
import crypto;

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
