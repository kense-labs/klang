// The K standard library: `net.pgwire` — pure-K PostgreSQL v3.0 wire protocol
// message framing (Startup, Query, Sync, Terminate, Backend messages, DataRow, ReadyForQuery)
// with formally verified length and transaction-status invariants.

namespace pgwire;

import std;

const PG_PROTO_V3:   u32 = 196608; // (3 << 16) | 0
const PG_MSG_AUTH:   u8  = 'R';
const PG_MSG_QUERY:  u8  = 'Q';
const PG_MSG_SYNC:   u8  = 'S';
const PG_MSG_TERM:   u8  = 'X';
const PG_MSG_ROW:    u8  = 'D';
const PG_MSG_CMD:    u8  = 'C';
const PG_MSG_READY:  u8  = 'Z';
const PG_MSG_ERROR:  u8  = 'E';

struct PgMsg {
    tag:      u8   = 0,
    body_off: i64  = 0,
    body_len: i64  = 0,
    next_pos: i64  = 0,
    ok:       bool = false,
}

fn pg_body_len(frame_len: i64) -> i64
    requires 4 <= frame_len && frame_len <= 1073741824
    ensures exact: result == frame_len - 4 && result >= 0
{
    return frame_len - 4;
}

fn pg_frame_total_len(body_len: i64) -> i64
    requires 0 <= body_len && body_len <= 1073741820
    ensures exact: result == 5 + body_len && result >= 5
{
    return 5 + body_len;
}

fn pg_tx_status_valid(s: u8) -> bool
    ensures exact: result == (s == 'I' || s == 'T' || s == 'E')
{
    return s == 'I' || s == 'T' || s == 'E';
}

fn push_be32(v: u32, out: u8[>..]&) {
    out.push(((v >> 24) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push((v & 0xff) as! u8);
}

fn read_be32(buf: const u8[:], pos: i64) -> u32 {
    return ((buf[pos] as u32) << 24) | ((buf[pos + 1] as u32) << 16) |
           ((buf[pos + 2] as u32) << 8) | buf[pos + 3];
}

fn read_be16(buf: const u8[:], pos: i64) -> u16 {
    return ((buf[pos] as u16) << 8) | buf[pos + 1];
}

// Encode PostgreSQL v3.0 StartupMessage (`user` and `database` parameters).
fn encode_startup(user: const u8[:], database: const u8[:], out: u8[>..]&) {
    let total_len: u32 = (4 + 4 + 5 + user.len + 1 + 9 + database.len + 1 + 1) as! u32;
    push_be32(total_len, out);
    push_be32(PG_PROTO_V3, out);
    out.append("user");
    out.push(0);
    out.append(user);
    out.push(0);
    out.append("database");
    out.push(0);
    out.append(database);
    out.push(0);
    out.push(0);
}

// Encode Simple Query ('Q') message.
fn encode_query(sql: const u8[:], out: u8[>..]&) {
    out.push(PG_MSG_QUERY);
    push_be32((4 + sql.len + 1) as! u32, out);
    out.append(sql);
    out.push(0);
}

fn encode_sync(out: u8[>..]&) {
    out.push(PG_MSG_SYNC);
    push_be32(4, out);
}

fn encode_terminate(out: u8[>..]&) {
    out.push(PG_MSG_TERM);
    push_be32(4, out);
}

// Encode a generic tagged PostgreSQL message (`tag` + 4-byte length + `body`).
fn encode_tagged(tag: u8, body: const u8[:], out: u8[>..]&) {
    out.push(tag);
    push_be32((4 + body.len) as! u32, out);
    if body.len > 0 { out.append(body); }
}

// Decode one tagged PostgreSQL wire message starting at `pos`.
fn decode_msg(buf: const u8[:], pos: i64) -> PgMsg {
    if pos < 0 || pos + 5 > buf.len { return PgMsg { .. }; }
    let tag = buf[pos];
    let flen = read_be32(buf, pos + 1) as i64;
    if flen < 4 || flen > 1073741824 { return PgMsg { .. }; }
    let blen = pg_body_len(flen);
    let need = pg_frame_total_len(blen);
    if pos + need > buf.len { return PgMsg { .. }; }
    return PgMsg {
        tag:      tag,
        body_off: pos + 5,
        body_len: blen,
        next_pos: pos + need,
        ok:       true,
    };
}

// Extract transaction status byte ('I', 'T', or 'E') from a ReadyForQuery ('Z') message.
fn parse_ready_status(buf: const u8[:], msg: PgMsg, status_out: u8&) -> bool {
    if !msg.ok || msg.tag != PG_MSG_READY || msg.body_len != 1 { return false; }
    let s = buf[msg.body_off];
    if !pg_tx_status_valid(s) { return false; }
    status_out = s;
    return true;
}

// Extract column count from a DataRow ('D') message.
fn parse_data_row_cols(buf: const u8[:], msg: PgMsg, cols_out: i64&) -> bool {
    if !msg.ok || msg.tag != PG_MSG_ROW || msg.body_len < 2 { return false; }
    cols_out = read_be16(buf, msg.body_off);
    return true;
}
