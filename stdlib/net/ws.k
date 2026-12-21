// The K standard library: `net.ws`: RFC 6455 WebSocket wire frame codec
// and opening handshake `Sec-WebSocket-Accept` calculator (pure K, zero C deps).

namespace ws;

import std;
import base64;

const OP_CONT:   u8 = 0x0;
const OP_TEXT:   u8 = 0x1;
const OP_BINARY: u8 = 0x2;
const OP_CLOSE:  u8 = 0x8;
const OP_PING:   u8 = 0x9;
const OP_PONG:   u8 = 0xa;

root struct Frame {
    fin:      bool    = true,
    opcode:   u8      = OP_TEXT,
    masked:   bool    = false,
    payload:  u8[>..] = [],
    consumed: i64     = 0,
}

// Encode one RFC 6455 WebSocket frame into `out`.
// Clients MUST set `masked = true` with a fresh 4-byte CSPRNG `mask_key`.
fn encode_frame(opcode: u8, payload: const u8[:], fin: bool, masked: bool,
                mask_key: u8[4], out: u8[>..]&) {
    let b0: u8 = (if fin { 0x80 } else { 0 }) | (opcode & 0x0f);
    out.push(b0);
    let mbit: u8 = if masked { 0x80 } else { 0 };
    if payload.len < 126 {
        out.push(mbit | (payload.len as! u8));
    } else if payload.len <= 65535 {
        out.push(mbit | 126);
        out.push(((payload.len >> 8) & 0xff) as! u8);
        out.push((payload.len & 0xff) as! u8);
    } else {
        out.push(mbit | 127);
        let l64 = payload.len as! u64;
        for i in 8 {
            out.push(((l64 >> (((7 - i) * 8) as u64)) & 0xff) as! u8);
        }
    }
    if masked {
        for i in 4 { out.push(mask_key[i]); }
        for i in payload.len { out.push(payload[i] ^ mask_key[i & 3]); }
    } else {
        out.append(payload);
    }
}

// Encode an RFC 6455 §5.5.1 Close frame with 2-byte big-endian status code and optional UTF-8 reason.
fn encode_close(code: u16, reason: const u8[:], masked: bool, mask_key: u8[4], out: u8[>..]&) {
    var body: u8[>..] = [];
    body.push(((code >> 8) & 0xff) as! u8);
    body.push((code & 0xff) as! u8);
    body.append(reason[..min(reason.len, 123)]);
    encode_frame(OP_CLOSE, body[..], true, masked, mask_key, out);
}

// Decode one RFC 6455 frame from `raw` with hard `max_payload` cap.
// Returns:
//   1  -> complete frame decoded (`frame.consumed` holds exact wire byte length)
//   0  -> incomplete (need more bytes)
//  -1  -> protocol violation (RSV bits set, fragmented/oversized control frame,
//         non-minimal length encoding, or payload > `max_payload`)
fn decode_frame(raw: const u8[:], max_payload: i64, frame: Frame&) -> i32 {
    frame.payload.clear();
    frame.consumed = 0;
    if raw.len < 2 { return 0; }
    let b0 = raw[0];
    let b1 = raw[1];
    if (b0 & 0x70) != 0 { return -1; } // RSV1/RSV2/RSV3 must be 0 without negotiated extensions
    let fin = (b0 & 0x80) != 0;
    let op = b0 & 0x0f;
    let masked = (b1 & 0x80) != 0;
    let is_ctrl = (op & 0x08) != 0;
    if is_ctrl && !fin { return -1; } // RFC 6455 §5.5: control frames must not be fragmented

    let len7: i64 = b1 & 0x7f;
    var off:  i64 = 2;
    var plen: i64 = len7;
    if len7 == 126 {
        if raw.len < 4 { return 0; }
        plen = ((raw[2] as i64) << 8) | raw[3];
        if plen < 126 { return -1; } // Non-minimal encoding
        off = 4;
    } else if len7 == 127 {
        if raw.len < 10 { return 0; }
        if (raw[2] & 0x80) != 0 { return -1; } // RFC 6455: MSB of 64-bit length must be 0
        var v: u64 = 0;
        for i in 8 { v = (v << 8) | raw[2 + i]; }
        if v <= 65535 { return -1; } // Non-minimal encoding
        if v > (max_payload as! u64) { return -1; }
        plen = v as! i64;
        off = 10;
    }
    if is_ctrl && plen > 125 { return -1; }
    if plen > max_payload { return -1; }

    var mkey: u8[4] = [0; 4];
    if masked {
        if raw.len < off + 4 { return 0; }
        for i in 4 { mkey[i] = raw[off + i]; }
        off += 4;
    }
    if raw.len < off + plen { return 0; }
    if masked {
        let start = frame.payload.len;
        frame.payload.resize(start + plen, 0);
        for i in plen { frame.payload[start + i] = raw[off + i] ^ mkey[i & 3]; }
    } else {
        frame.payload.append(raw[off..off + plen]);
    }
    frame.fin = fin;
    frame.opcode = op;
    frame.masked = masked;
    frame.consumed = off + plen;
    return 1;
}

// Minimal RFC 3174 SHA-1 used exclusively for RFC 6455 §1.3 `Sec-WebSocket-Accept`.
fn sha1_ws(msg: const u8[:]) -> u8[20] {
    var h0: u32 = 0x67452301;
    var h1: u32 = 0xefcdab89;
    var h2: u32 = 0x98badcfe;
    var h3: u32 = 0x10325476;
    var h4: u32 = 0xc3d2e1f0;

    var buf: u8[>..] = [];
    buf.append(msg);
    buf.push(0x80);
    while (buf.len % 64) != 56 { buf.push(0); }
    let bits = (msg.len as! u64) * 8;
    for i in 8 { buf.push(((bits >> (((7 - i) * 8) as u64)) & 0xff) as! u8); }

    var w:   u32[80] = [0; 80];
    var off: i64     = 0;
    while off < buf.len {
        for i in 16 {
            let j = off + i * 4;
            w[i] = ((buf[j] as u32) << 24) | ((buf[j + 1] as u32) << 16) |
                   ((buf[j + 2] as u32) << 8) | buf[j + 3];
        }
        for i in 16..80 { w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1); }
        var a = h0; var b = h1; var c = h2; var d = h3; var e = h4;
        for i in 80 {
            var f: u32 = 0;
            var k: u32 = 0;
            if i < 20 { f = (b & c) | ((~b) & d); k = 0x5a827999; }
            else if i < 40 { f = b ^ c ^ d; k = 0x6ed9eba1; }
            else if i < 60 { f = (b & c) | (b & d) | (c & d); k = 0x8f1bbcdc; }
            else { f = b ^ c ^ d; k = 0xca62c1d6; }
            let tmp = rotl(a, 5) + f + e + k + w[i];
            e = d; d = c; c = rotl(b, 30); b = a; a = tmp;
        }
        h0 += a; h1 += b; h2 += c; h3 += d; h4 += e;
        off += 64;
    }
    var out: u8[20] = [0; 20];
    var hs:  u32[5] = [h0, h1, h2, h3, h4];
    for i in 5 {
        out[i * 4] = ((hs[i] >> 24) & 0xff) as! u8;
        out[i * 4 + 1] = ((hs[i] >> 16) & 0xff) as! u8;
        out[i * 4 + 2] = ((hs[i] >> 8) & 0xff) as! u8;
        out[i * 4 + 3] = (hs[i] & 0xff) as! u8;
    }
    return out;
}

// Compute RFC 6455 §1.3 `Sec-WebSocket-Accept = Base64(SHA-1(key + GUID))`.
fn accept_key(sec_ws_key: const u8[:], out: u8[>..]&) {
    var combined: u8[>..] = [];
    combined.append(sec_ws_key);
    combined.append("258EAFA5-E914-47DA-95CA-C5AB0DC85B11");
    let dig = sha1_ws(combined[..]);
    base64::encode(out, dig[..]);
}
