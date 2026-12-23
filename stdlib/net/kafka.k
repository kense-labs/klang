// The K standard library: `net.kafka` — pure-K Apache Kafka binary wire
// protocol request/response framing, string encoding, Produce/Fetch headers,
// and CRC-32C batch integrity checks with formally verified length invariants.

namespace kafka;

import std;
import hash;
import net;
import context;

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

root struct Client {
    fd:              i64     = -1,
    rx:              u8[>..] = [],
    rx_pos:          i64     = 0,
    read_timeout_ms: i32     = 5000,
    next_corr_id:    i32     = 1,
}

fn kafka_valid_port(port: i32) -> bool
    ensures valid: result == (1 <= port && port <= 65535)
{
    return 1 <= port && port <= 65535;
}

fn kafka_valid_timeout(ms: i32) -> bool
    ensures valid: result == (1 <= ms && ms <= 600000)
{
    return 1 <= ms && ms <= 600000;
}

fn kafka_next_corr_id(cur: i32) -> i32
    requires 0 <= cur && cur < 2147483647
    ensures monotonic: result == cur + 1 && result >= 1
{
    return cur + 1;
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

fn push_be64(v: i64, out: u8[>..]&) {
    let u = v as! u64;
    push_be32(((u >> 32) & 0xffffffff) as! u32, out);
    push_be32((u & 0xffffffff) as! u32, out);
}

// Encode a Produce v0 request (single topic/partition with raw MessageSet payload).
fn encode_produce_v0_req(corr_id: i32, client_id: const u8[:], topic: const u8[:], partition: i32,
                         acks: i16, timeout_ms: i32, record_bytes: const u8[:], out: u8[>..]&) -> bool {
    if topic.len == 0 || topic.len > 32767 || partition < 0 || timeout_ms < 0 { return false; }
    var pl: u8[>..] = [];
    push_be16(acks, pl);
    push_be32(timeout_ms as! u32, pl);
    push_be32(1, pl); // 1 topic
    push_kafka_str(topic, pl);
    push_be32(1, pl); // 1 partition
    push_be32(partition as! u32, pl);
    push_be32(record_bytes.len as! u32, pl);
    if record_bytes.len > 0 { pl.append(record_bytes); }
    return encode_request(API_PRODUCE, 0, corr_id, client_id, pl[..], out);
}

// Encode a Fetch v0 request (single topic/partition starting at `fetch_offset`).
fn encode_fetch_v0_req(corr_id: i32, client_id: const u8[:], topic: const u8[:], partition: i32,
                       fetch_offset: i64, max_bytes: i32, max_wait_ms: i32, out: u8[>..]&) -> bool {
    if topic.len == 0 || topic.len > 32767 || partition < 0 || fetch_offset < 0 || max_bytes <= 0 || max_wait_ms < 0 {
        return false;
    }
    var pl: u8[>..] = [];
    push_be32(0xffffffff, pl); // replica_id = -1 (normal consumer)
    push_be32(max_wait_ms as! u32, pl);
    push_be32(1, pl);          // min_bytes = 1
    push_be32(1, pl);          // 1 topic
    push_kafka_str(topic, pl);
    push_be32(1, pl);          // 1 partition
    push_be32(partition as! u32, pl);
    push_be64(fetch_offset, pl);
    push_be32(max_bytes as! u32, pl);
    return encode_request(API_FETCH, 0, corr_id, client_id, pl[..], out);
}

fn is_connected(c: const Client&) -> bool { return c.fd > 0; }

fn close(c: Client&) {
    if c.fd > 0 {
        net::close(c.fd);
        c.fd = -1;
    }
    c.rx.clear();
    c.rx_pos = 0;
}

fn connect(c: Client&, host: const u8[:], port: i32, timeout_ms: i32 = 5000) -> bool {
    if !kafka_valid_port(port) || !kafka_valid_timeout(timeout_ms) { return false; }
    close(c);
    let fd = net::connect_tcp(host, port, timeout_ms);
    if fd <= 0 { return false; }
    let _ = net::set_timeout(fd, timeout_ms, timeout_ms);
    c.fd = fd;
    c.read_timeout_ms = timeout_ms;
    c.next_corr_id = 1;
    return true;
}

// Send an encoded Kafka request and read one ResponseFrame under `context::Context` deadline/cancel.
fn request_ctx(c: Client&, ctx: context::Context&, req_wire: const u8[:],
               resp_out: ResponseFrame&, body_out: u8[>..]&) -> bool {
    body_out.clear();
    resp_out = ResponseFrame { .. };
    if c.fd <= 0 || req_wire.len < 8 || context::is_done(ctx) { return false; }
    let rem, has_dl = context::remaining_ms(ctx);
    var eff = c.read_timeout_ms;
    if has_dl {
        if rem <= 0 { return false; }
        let base64: i64 = c.read_timeout_ms;
        eff = (if rem < base64 { rem } else { base64 }) as! i32;
    }
    let _ = net::set_timeout(c.fd, eff, eff);
    if !net::write_all(c.fd, req_wire) { close(c); return false; }
    var got = false;
    for _ in 64 {
        if c.rx.len - c.rx_pos >= 8 {
            let rf = decode_response(c.rx[..], c.rx_pos);
            if rf.ok {
                if rf.body_len > 0 { body_out.append(c.rx[rf.body_off..rf.body_off + rf.body_len]); }
                c.rx_pos = rf.next_pos;
                if c.rx_pos == c.rx.len { c.rx.clear(); c.rx_pos = 0; }
                resp_out = rf;
                got = true;
                break;
            }
        }
        if net::read(c.fd, c.rx, 4096) <= 0 { break; }
    }
    if !got { close(c); return false; }
    let _ = net::set_timeout(c.fd, c.read_timeout_ms, c.read_timeout_ms);
    return true;
}

fn alloc_corr_id(c: Client&) -> i32 {
    if c.next_corr_id < 0 || c.next_corr_id >= 2147483647 { c.next_corr_id = 1; }
    let cid = c.next_corr_id;
    c.next_corr_id = kafka_next_corr_id(cid);
    return cid;
}

fn api_versions_ctx(c: Client&, ctx: context::Context&, client_id: const u8[:], body_out: u8[>..]&) -> bool {
    if context::is_done(ctx) { return false; }
    let cid = alloc_corr_id(c);
    var wire: u8[>..] = [];
    if !encode_api_versions_req(cid, client_id, wire) { return false; }
    var rf = ResponseFrame { .. };
    return request_ctx(c, ctx, wire[..], rf, body_out) && rf.correlation_id == cid;
}

fn metadata_ctx(c: Client&, ctx: context::Context&, client_id: const u8[:], topic: const u8[:], body_out: u8[>..]&) -> bool {
    if context::is_done(ctx) { return false; }
    let cid = alloc_corr_id(c);
    var wire: u8[>..] = [];
    if !encode_metadata_req(cid, client_id, topic, wire) { return false; }
    var rf = ResponseFrame { .. };
    return request_ctx(c, ctx, wire[..], rf, body_out) && rf.correlation_id == cid;
}
