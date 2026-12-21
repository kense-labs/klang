// The K standard library: `net.mqtt` — pure-K MQTT 3.1.1 / 5.0 wire packet codec
// (variable-byte remaining-length, CONNECT, PUBLISH, PINGREQ, DISCONNECT) with
// formally verified header packing, QoS, and varint length invariants.

namespace mqtt;

import std;

const MQTT_CONNECT:    i32 = 1;
const MQTT_CONNACK:    i32 = 2;
const MQTT_PUBLISH:    i32 = 3;
const MQTT_PUBACK:     i32 = 4;
const MQTT_PINGREQ:    i32 = 12;
const MQTT_PINGRESP:   i32 = 13;
const MQTT_DISCONNECT: i32 = 14;
const MQTT_MAX_REM:    i64 = 268435455; // 128^4 - 1

struct MqttPacket {
    pkt_type: i32  = 0,
    flags:    i32  = 0,
    body_off: i64  = 0,
    body_len: i64  = 0,
    next_pos: i64  = 0,
    ok:       bool = false,
}

struct MqttPublish {
    topic_off:   i64  = 0,
    topic_len:   i64  = 0,
    packet_id:   u16  = 0,
    payload_off: i64  = 0,
    payload_len: i64  = 0,
    qos:         i32  = 0,
    ok:          bool = false,
}

fn mqtt_varint_len(rem_len: i64) -> i64
    requires 0 <= rem_len && rem_len <= 268435455
    ensures bounded: 1 <= result && result <= 4
{
    if rem_len < 128 { return 1; }
    if rem_len < 16384 { return 2; }
    if rem_len < 2097152 { return 3; }
    return 4;
}

fn mqtt_pack_fixed_hdr(pkt_type: i32, flags: i32) -> u8
    requires 1 <= pkt_type && pkt_type <= 15 && 0 <= flags && flags <= 15
    ensures exact: result == pkt_type * 16 + flags
{
    return (pkt_type * 16 + flags) as! u8;
}

fn mqtt_valid_qos(qos: i32) -> bool
    ensures exact: result == (0 <= qos && qos <= 2)
{
    return qos >= 0 && qos <= 2;
}

fn encode_varint(rem_len: i64, out: u8[>..]&) -> bool {
    if rem_len < 0 || rem_len > MQTT_MAX_REM { return false; }
    var x = rem_len;
    while true {
        var b: u8 = (x % 128) as! u8;
        x /= 128;
        if x > 0 { b |= 0x80; }
        out.push(b);
        if x == 0 { return true; }
    }
    return true;
}

fn decode_varint(buf: const u8[:], pos: i64&, val_out: i64&) -> bool {
    var cur = pos;
    var mult: i64 = 1;
    var acc:  i64 = 0;
    var cnt:  i64 = 0;
    while cur < buf.len && cnt < 4 {
        let b = buf[cur];
        cur += 1;
        acc += (b & 0x7f) * mult;
        if (b & 0x80) == 0 {
            pos = cur;
            val_out = acc;
            return true;
        }
        mult *= 128;
        cnt += 1;
    }
    return false;
}

fn push_utf8(s: const u8[:], out: u8[>..]&) {
    out.push(((s.len >> 8) & 0xff) as! u8);
    out.push((s.len & 0xff) as! u8);
    if s.len > 0 { out.append(s); }
}

// Encode an MQTT 3.1.1 CONNECT packet with clean-session flag and keep-alive seconds.
fn encode_connect(client_id: const u8[:], keep_alive: u16, out: u8[>..]&) {
    let rem = 10 + 2 + client_id.len;
    out.push(mqtt_pack_fixed_hdr(MQTT_CONNECT, 0));
    let _ = encode_varint(rem, out);
    push_utf8("MQTT", out);
    out.push(4);    // Protocol Level 4 (MQTT 3.1.1)
    out.push(0x02); // CleanSession = 1
    out.push(((keep_alive >> 8) & 0xff) as! u8);
    out.push((keep_alive & 0xff) as! u8);
    push_utf8(client_id, out);
}

// Encode an MQTT PUBLISH packet (QoS 0, 1, or 2; packet_id emitted when qos > 0).
fn encode_publish(topic: const u8[:], payload: const u8[:], qos: i32, packet_id: u16, out: u8[>..]&) -> bool {
    if !mqtt_valid_qos(qos) { return false; }
    let flags = qos * 2;
    let rem = 2 + topic.len + (if qos > 0 { 2 } else { 0 }) + payload.len;
    out.push(mqtt_pack_fixed_hdr(MQTT_PUBLISH, flags));
    let _ = encode_varint(rem, out);
    push_utf8(topic, out);
    if qos > 0 {
        out.push(((packet_id >> 8) & 0xff) as! u8);
        out.push((packet_id & 0xff) as! u8);
    }
    if payload.len > 0 { out.append(payload); }
    return true;
}

fn encode_pingreq(out: u8[>..]&) {
    out.push(mqtt_pack_fixed_hdr(MQTT_PINGREQ, 0));
    out.push(0);
}

fn encode_disconnect(out: u8[>..]&) {
    out.push(mqtt_pack_fixed_hdr(MQTT_DISCONNECT, 0));
    out.push(0);
}

// Decode fixed header + remaining length of one MQTT packet starting at `pos`.
fn decode_packet(buf: const u8[:], pos: i64) -> MqttPacket {
    if pos < 0 || pos + 2 > buf.len { return MqttPacket { .. }; }
    let hdr = buf[pos];
    let ptype = ((hdr >> 4) & 0x0f) as i32;
    let flags = (hdr & 0x0f) as i32;
    if ptype < 1 || ptype > 14 { return MqttPacket { .. }; }
    var cur = pos + 1;
    var rem: i64 = 0;
    if !decode_varint(buf, cur, rem) { return MqttPacket { .. }; }
    if cur + rem > buf.len { return MqttPacket { .. }; }
    return MqttPacket {
        pkt_type: ptype,
        flags:    flags,
        body_off: cur,
        body_len: rem,
        next_pos: cur + rem,
        ok:       true,
    };
}

// Parse topic, optional packet identifier (QoS > 0), and payload slice from a decoded PUBLISH packet.
fn parse_publish(buf: const u8[:], pkt: MqttPacket) -> MqttPublish {
    if !pkt.ok || pkt.pkt_type != MQTT_PUBLISH || pkt.body_len < 2 {
        return MqttPublish { .. };
    }
    let qos = (pkt.flags >> 1) & 3;
    if !mqtt_valid_qos(qos) { return MqttPublish { .. }; }
    let end = pkt.body_off + pkt.body_len;
    let tlen = (((buf[pkt.body_off] as i64) << 8) | buf[pkt.body_off + 1]);
    var cur = pkt.body_off + 2;
    if cur + tlen > end { return MqttPublish { .. }; }
    let toff = cur;
    cur += tlen;
    var pid: u16 = 0;
    if qos > 0 {
        if cur + 2 > end { return MqttPublish { .. }; }
        pid = (((buf[cur] as u16) << 8) | buf[cur + 1]);
        cur += 2;
    }
    return MqttPublish {
        topic_off:   toff,
        topic_len:   tlen,
        packet_id:   pid,
        payload_off: cur,
        payload_len: end - cur,
        qos:         qos,
        ok:          true,
    };
}
