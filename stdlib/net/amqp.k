// The K standard library: `net.amqp` — pure-K AMQP 0-9-1 (RabbitMQ) wire
// protocol header, method/header/body/heartbeat frame encoder & streaming
// decoder with formally verified frame type, channel, and wire-length bounds.

namespace amqp;

import std;

const FRAME_METHOD:    u8 = 1;
const FRAME_HEADER:    u8 = 2;
const FRAME_BODY:      u8 = 3;
const FRAME_HEARTBEAT: u8 = 8;
const FRAME_END:       u8 = 0xce;

struct Frame {
    ftype:       u8   = 0,
    channel:     u16  = 0,
    payload_off: i64  = 0,
    payload_len: i64  = 0,
    next_pos:    i64  = 0,
    ok:          bool = false,
}

fn amqp_valid_frame_type(t: u8) -> bool
    ensures valid: result == (t == FRAME_METHOD || t == FRAME_HEADER || t == FRAME_BODY || t == FRAME_HEARTBEAT)
{
    return t == FRAME_METHOD || t == FRAME_HEADER || t == FRAME_BODY || t == FRAME_HEARTBEAT;
}

fn amqp_valid_channel(ch: i64, ftype: u8) -> bool
    requires 0 <= ch && ch <= 65535
    ensures ok: result == (ftype != FRAME_HEARTBEAT || ch == 0)
{
    return ftype != FRAME_HEARTBEAT || ch == 0;
}

// AMQP 0-9-1 frame wire length = 1(type) + 2(channel) + 4(size) + payload_len + 1(0xCE).
fn amqp_frame_wire_len(payload_len: i64) -> i64
    requires 0 <= payload_len && payload_len <= 134217728
    ensures exact: result == payload_len + 8 && result >= 8
{
    return payload_len + 8;
}

fn push_be16(v: u16, out: u8[>..]&) {
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn push_be32(v: u32, out: u8[>..]&) {
    out.push(((v >> 24) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn read_be16(buf: const u8[:], pos: i64) -> u16 {
    return ((buf[pos] as! u16) << 8) | buf[pos + 1];
}

fn read_be32(buf: const u8[:], pos: i64) -> u32 {
    return ((buf[pos] as! u32) << 24) | ((buf[pos + 1] as! u32) << 16) |
           ((buf[pos + 2] as! u32) << 8) | buf[pos + 3];
}

fn encode_protocol_header(out: u8[>..]&) {
    out.append("AMQP\x00\x00\x09\x01");
}

fn encode_frame(ftype: u8, channel: u16, payload: const u8[:], out: u8[>..]&) -> bool {
    if !amqp_valid_frame_type(ftype) || !amqp_valid_channel(channel, ftype) || payload.len > 134217728 {
        return false;
    }
    out.push(ftype);
    push_be16(channel, out);
    push_be32(payload.len as! u32, out);
    if payload.len > 0 { out.append(payload); }
    out.push(FRAME_END);
    return true;
}

fn encode_heartbeat(out: u8[>..]&) {
    let _ = encode_frame(FRAME_HEARTBEAT, 0, "", out);
}

fn encode_method(channel: u16, class_id: u16, method_id: u16, args: const u8[:], out: u8[>..]&) -> bool {
    var body: u8[>..] = [];
    push_be16(class_id, body);
    push_be16(method_id, body);
    if args.len > 0 { body.append(args); }
    return encode_frame(FRAME_METHOD, channel, body[..], out);
}

fn decode_frame(buf: const u8[:], pos: i64) -> Frame {
    if pos < 0 || pos + 8 > buf.len { return Frame { .. }; }
    let ft = buf[pos];
    if !amqp_valid_frame_type(ft) { return Frame { .. }; }
    let ch = read_be16(buf, pos + 1);
    if !amqp_valid_channel(ch, ft) { return Frame { .. }; }
    let plen: i64 = read_be32(buf, pos + 3);
    if plen > 134217728 { return Frame { .. }; }
    let wlen = amqp_frame_wire_len(plen);
    if pos + wlen > buf.len { return Frame { .. }; }
    if buf[pos + 7 + plen] != FRAME_END { return Frame { .. }; }
    return Frame {
        ftype:       ft,
        channel:     ch,
        payload_off: pos + 7,
        payload_len: plen,
        next_pos:    pos + wlen,
        ok:          true,
    };
}

fn parse_method_ids(buf: const u8[:], f: Frame, class_out: u16&, method_out: u16&) -> bool {
    if !f.ok || f.ftype != FRAME_METHOD || f.payload_len < 4 { return false; }
    class_out = read_be16(buf, f.payload_off);
    method_out = read_be16(buf, f.payload_off + 2);
    return true;
}
