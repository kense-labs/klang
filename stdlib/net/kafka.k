// The K standard library: `net.kafka` — pure-K Apache Kafka binary wire
// protocol request/response framing, string encoding, Produce/Fetch headers,
// and CRC-32C batch integrity checks with formally verified length invariants.

namespace kafka;

import std;
import hash;

const API_PRODUCE:      i16 = 0;
const API_FETCH:        i16 = 1;
const API_LIST_OFFSETS: i16 = 2;
const API_METADATA:     i16 = 3;
const API_API_VERSIONS: i16 = 18;

struct ResponseFrame {
    correlation_id: i32  = 0,
    body_off:       i64  = 0,
    body_len:       i64  = 0,
    next_pos:       i64  = 0,
    ok:             bool = false,
}

fn kafka_valid_api_key(k: i16) -> bool
    ensures valid: result == (0 <= k && k <= 75)
{
    return 0 <= k && k <= 75;
}

fn kafka_valid_corr_id(cid: i32) -> bool
    ensures valid: result == (cid >= 0)
{
    return cid >= 0;
}

// Length-prefixed Kafka wire frame = 4-byte size prefix + body_len.
fn kafka_frame_total_len(body_len: i64) -> i64
    requires 4 <= body_len && body_len <= 104857600
    ensures exact: result == body_len + 4 && result >= 8
{
    return body_len + 4;
}

fn push_be16(v: i16, out: u8[>..]&) {
    let u = v as! u16;
    out.push(((u >> 8) & 0xff) as! u8);
    out.push((u & 0xff) as! u8);
}

fn push_be32(v: u32, out: u8[>..]&) {
    out.push(((v >> 24) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn read_be32(buf: const u8[:], pos: i64) -> u32 {
    return ((buf[pos] as! u32) << 24) | ((buf[pos + 1] as! u32) << 16) |
           ((buf[pos + 2] as! u32) << 8) | buf[pos + 3];
}

fn push_kafka_str(s: const u8[:], out: u8[>..]&) {
    push_be16(s.len as! i16, out);
    if s.len > 0 { out.append(s); }
}

// Encode a length-prefixed Kafka RequestMessage (Header v1: api_key, api_ver, corr_id, client_id, payload).
fn encode_request(api_key: i16, api_version: i16, corr_id: i32, client_id: const u8[:],
                  payload: const u8[:], out: u8[>..]&) -> bool {
    if !kafka_valid_api_key(api_key) || !kafka_valid_corr_id(corr_id) || client_id.len > 32767 {
        return false;
    }
    var body: u8[>..] = [];
    push_be16(api_key, body);
    push_be16(api_version, body);
    push_be32(corr_id as! u32, body);
    push_kafka_str(client_id, body);
    if payload.len > 0 { body.append(payload); }
    if body.len > 104857600 { return false; }
    push_be32(body.len as! u32, out);
    out.append(body[..]);
    return true;
}

// Encode a minimal ApiVersions (key=18, v0) request frame.
fn encode_api_versions_req(corr_id: i32, client_id: const u8[:], out: u8[>..]&) -> bool {
    return encode_request(API_API_VERSIONS, 0, corr_id, client_id, "", out);
}

// Encode a Metadata (key=3, v0) request for a single topic name.
fn encode_metadata_req(corr_id: i32, client_id: const u8[:], topic: const u8[:], out: u8[>..]&) -> bool {
    if topic.len == 0 || topic.len > 32767 { return false; }
    var pl: u8[>..] = [];
    push_be32(1, pl); // 1 topic
    push_kafka_str(topic, pl);
    return encode_request(API_METADATA, 0, corr_id, client_id, pl[..], out);
}

// Decode a length-prefixed Kafka ResponseMessage (4B size + 4B correlation_id + body).
fn decode_response(buf: const u8[:], pos: i64) -> ResponseFrame {
    if pos < 0 || pos + 8 > buf.len { return ResponseFrame { .. }; }
    let sz: i64 = read_be32(buf, pos);
    if sz < 4 || sz > 104857600 { return ResponseFrame { .. }; }
    let total = kafka_frame_total_len(sz);
    if pos + total > buf.len { return ResponseFrame { .. }; }
    let cid = read_be32(buf, pos + 4) as! i32;
    if !kafka_valid_corr_id(cid) { return ResponseFrame { .. }; }
    return ResponseFrame {
        correlation_id: cid,
        body_off:       pos + 8,
        body_len:       sz - 4,
        next_pos:       pos + total,
        ok:             true,
    };
}

// Compute/verify CRC-32C checksum used by Kafka v2 RecordBatch headers.
fn batch_crc32c(batch_tail: const u8[:]) -> u32 {
    return hash::crc32c(batch_tail);
}

fn verify_batch_crc32c(expected_crc: u32, batch_tail: const u8[:]) -> bool {
    return hash::crc32c(batch_tail) == expected_crc;
}
