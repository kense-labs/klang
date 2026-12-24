// The K standard library: `net.pgwire` — pure-K PostgreSQL v3.0 wire protocol
// message framing (Startup, Query, Sync, Terminate, Backend messages, DataRow, ReadyForQuery)
// with formally verified length and transaction-status invariants.

namespace pgwire;

import std;
import crypto;
import base64;

const PG_PROTO_V3:         u32 = 196608;   // (3 << 16) | 0
const PG_SSL_REQUEST_CODE: u32 = 80877103; // (1234 << 16) | 5679
const PG_MSG_AUTH:         u8  = 'R';
const PG_MSG_QUERY:        u8  = 'Q';
const PG_MSG_PARSE:        u8  = 'P';
const PG_MSG_BIND:         u8  = 'B';
const PG_MSG_EXEC:         u8  = 'E';
const PG_MSG_CLOSE:        u8  = 'C';
const PG_MSG_PASSWD:       u8  = 'p';
const PG_MSG_SYNC:         u8  = 'S';
const PG_MSG_TERM:         u8  = 'X';
const PG_MSG_ROW:          u8  = 'D';
const PG_MSG_CMD:          u8  = 'C';
const PG_MSG_READY:        u8  = 'Z';
const PG_MSG_ERROR:        u8  = 'E';
const PG_MSG_COPY_DATA:    u8  = 'd';
const PG_MSG_COPY_DONE:    u8  = 'c';
const PG_MSG_COPY_FAIL:    u8  = 'f';
const PG_MSG_COPY_IN:      u8  = 'G';
const PG_MSG_COPY_OUT:     u8  = 'H';

const PG_AUTH_OK:         i64 = 0;
const PG_AUTH_CLEARTEXT:  i64 = 3;
const PG_AUTH_MD5:        i64 = 5;
const PG_AUTH_SASL:       i64 = 10;
const PG_AUTH_SASL_CONT:  i64 = 11;
const PG_AUTH_SASL_FINAL: i64 = 12;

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

fn pg_valid_scram_iters(iters: i64) -> bool
    ensures valid: result == (iters >= 4096 && iters <= 1000000)
{
    return iters >= 4096 && iters <= 1000000;
}

fn pg_valid_auth_kind(kind: i64) -> bool
    ensures valid: result == (kind == PG_AUTH_OK || kind == PG_AUTH_CLEARTEXT || kind == PG_AUTH_MD5 || kind == PG_AUTH_SASL || kind == PG_AUTH_SASL_CONT || kind == PG_AUTH_SASL_FINAL)
{
    return kind == PG_AUTH_OK || kind == PG_AUTH_CLEARTEXT || kind == PG_AUTH_MD5 ||
           kind == PG_AUTH_SASL || kind == PG_AUTH_SASL_CONT || kind == PG_AUTH_SASL_FINAL;
}

fn pg_field_slice_ok(pos: i64, flen: i64, end_pos: i64) -> bool
    requires 0 <= pos && pos <= end_pos && end_pos <= 1073741824 && 0 <= flen && flen <= 1073741824
    ensures exact: result == (pos + flen <= end_pos)
{
    return pos + flen <= end_pos;
}

fn pg_valid_copy_format(fmt: u8) -> bool
    ensures valid: result == (fmt == 0 || fmt == 1)
{
    return fmt == 0 || fmt == 1;
}

fn pg_copy_data_len(chunk_len: i64) -> i64
    requires 0 <= chunk_len && chunk_len <= 1073741820
    ensures exact: result == 4 + chunk_len && result >= 4
{
    return 4 + chunk_len;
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

// Encode PostgreSQL SSLRequest startup packet (8 bytes).
fn encode_ssl_request(out: u8[>..]&) {
    push_be32(8, out);
    push_be32(PG_SSL_REQUEST_CODE, out);
}

fn parse_ssl_reply(raw: const u8[:], accepted_out: bool&) -> bool {
    if raw.len < 1 || (raw[0] != 'S' && raw[0] != 'N') { return false; }
    accepted_out = raw[0] == 'S';
    return true;
}

// Extended Query Protocol: Parse ('P'), Bind ('B'), Execute ('E'), Close ('C').
fn encode_parse(stmt: const u8[:], sql: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    body.append(stmt);
    body.push(0);
    body.append(sql);
    body.push(0);
    push_be16(0, body); // 0 pre-specified parameter OIDs
    encode_tagged(PG_MSG_PARSE, body[..], out);
}

fn encode_bind_text(portal: const u8[:], stmt: const u8[:], params: const u8[:][:], out: u8[>..]&) {
    var body: u8[>..] = [];
    body.append(portal);
    body.push(0);
    body.append(stmt);
    body.push(0);
    push_be16(0, body); // default text parameter formats
    push_be16(params.len as! u16, body);
    for i in params.len {
        push_be32(params[i].len as! u32, body);
        if params[i].len > 0 { body.append(params[i]); }
    }
    push_be16(0, body); // default text result formats
    encode_tagged(PG_MSG_BIND, body[..], out);
}

fn encode_execute(portal: const u8[:], max_rows: u32, out: u8[>..]&) {
    var body: u8[>..] = [];
    body.append(portal);
    body.push(0);
    push_be32(max_rows, body);
    encode_tagged(PG_MSG_EXEC, body[..], out);
}

fn encode_close_stmt(stmt: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    body.push('S');
    body.append(stmt);
    body.push(0);
    encode_tagged(PG_MSG_CLOSE, body[..], out);
}

fn encode_sasl_initial(mech: const u8[:], client_first: const u8[:], out: u8[>..]&) {
    var body: u8[>..] = [];
    body.append(mech);
    body.push(0);
    push_be32(client_first.len as! u32, body);
    body.append(client_first);
    encode_tagged(PG_MSG_PASSWD, body[..], out);
}

fn encode_sasl_response(client_final: const u8[:], out: u8[>..]&) {
    encode_tagged(PG_MSG_PASSWD, client_final, out);
}

fn parse_auth_kind(buf: const u8[:], msg: PgMsg, kind_out: i64&) -> bool {
    if !msg.ok || msg.tag != PG_MSG_AUTH || msg.body_len < 4 { return false; }
    let k: i64 = read_be32(buf, msg.body_off);
    if !pg_valid_auth_kind(k) { return false; }
    kind_out = k;
    return true;
}

// Extract a field (`'S'` severity, `'C'` SQLSTATE, `'M'` message) from an ErrorResponse ('E').
fn parse_error_field(buf: const u8[:], msg: PgMsg, field_code: u8, out: u8[>..]&) -> bool {
    if !msg.ok || msg.tag != PG_MSG_ERROR { return false; }
    var pos = msg.body_off;
    let end = msg.body_off + msg.body_len;
    while pos < end {
        let code = buf[pos];
        pos += 1;
        if code == 0 { break; }
        let start = pos;
        while pos < end && buf[pos] != 0 { pos += 1; }
        if code == field_code {
            out.append(buf[start..pos]);
            return true;
        }
        if pos < end { pos += 1; }
    }
    return false;
}

// Extract column `target_col` from a DataRow ('D') message (handles SQL NULL length == -1).
fn parse_data_row_field(buf: const u8[:], msg: PgMsg, target_col: i64, is_null_out: bool&, off_out: i64&, len_out: i64&) -> bool {
    var ncols: i64 = 0;
    if !parse_data_row_cols(buf, msg, ncols) { return false; }
    if target_col < 0 || target_col >= ncols { return false; }
    var pos = msg.body_off + 2;
    let end = msg.body_off + msg.body_len;
    var ok_found = false;
    for col in ncols {
        if pos + 4 > end { return false; }
        let raw_len = read_be32(buf, pos);
        pos += 4;
        if raw_len == 0xFFFFFFFF {
            if col == target_col {
                is_null_out = true;
                off_out = pos;
                len_out = 0;
                ok_found = true;
                break;
            }
        } else {
            let flen: i64 = raw_len;
            if flen > 1073741824 || !pg_field_slice_ok(pos, flen, end) { return false; }
            if col == target_col {
                is_null_out = false;
                off_out = pos;
                len_out = flen;
                ok_found = true;
                break;
            }
            pos += flen;
        }
    }
    return ok_found;
}

// ---------------------------------------------------------------------------
// RFC 5802 / RFC 7677 SCRAM-SHA-256 Authentication
// ---------------------------------------------------------------------------

fn scram_client_first(user: const u8[:], c_nonce: const u8[:], bare_out: u8[>..]&, msg_out: u8[>..]&) -> bool {
    if user.len == 0 || c_nonce.len == 0 { return false; }
    bare_out.clear();
    msg_out.clear();
    bare_out.append("n=");
    for c in user {
        if c == '=' { bare_out.append("=3D"); }
        else if c == ',' { bare_out.append("=2C"); }
        else { bare_out.push(c); }
    }
    bare_out.append(",r=");
    bare_out.append(c_nonce);
    msg_out.append("n,,");
    msg_out.append(bare_out[..]);
    return true;
}

fn scram_parse_server_first(msg: const u8[:], c_nonce: const u8[:], r_nonce_out: u8[>..]&, salt_out: u8[>..]&, iters_out: i64&) -> bool {
    r_nonce_out.clear();
    salt_out.clear();
    var has_r = false;
    var has_s = false;
    var has_i = false;
    var pos: i64 = 0;
    while pos < msg.len {
        var end = pos;
        while end < msg.len && msg[end] != ',' { end += 1; }
        let part = msg[pos..end];
        pos = if end < msg.len { end + 1 } else { msg.len };
        if part.len < 3 || part[1] != '=' { return false; }
        let k = part[0];
        let v = part[2..];
        if k == 'r' {
            if v.len < c_nonce.len || v[0..c_nonce.len] != c_nonce { return false; }
            r_nonce_out.append(v);
            has_r = true;
        } else if k == 's' {
            if !base64::decode_strict(salt_out, v) || salt_out.len == 0 { return false; }
            has_s = true;
        } else if k == 'i' {
            var acc: i64 = 0;
            for c in v {
                if c < '0' || c > '9' { return false; }
                acc = acc * 10 + (c - '0');
                if acc > 1000000 { return false; }
            }
            if !pg_valid_scram_iters(acc) { return false; }
            iters_out = acc;
            has_i = true;
        }
    }
    return has_r && has_s && has_i;
}

fn scram_client_final(password: const u8[:], c_first_bare: const u8[:], s_first: const u8[:],
                      r_nonce: const u8[:], salt: const u8[:], iters: i64,
                      client_final_out: u8[>..]&, expected_server_sig_b64_out: u8[>..]&) -> bool {
    if !pg_valid_scram_iters(iters) || salt.len == 0 { return false; }
    var salted_pw: u8[>..] = [];
    if !crypto::pbkdf2_hmac_sha256(password, salt, iters, 32, salted_pw) { return false; }
    let client_key = crypto::hmac_sha256(salted_pw[..], "Client Key");
    let stored_key = crypto::sha256(client_key[..]);
    let server_key = crypto::hmac_sha256(salted_pw[..], "Server Key");

    var without_proof: u8[>..] = [];
    without_proof.append("c=biws,r="); // base64("n,,") == "biws"
    without_proof.append(r_nonce);

    var auth_msg: u8[>..] = [];
    auth_msg.append(c_first_bare);
    auth_msg.push(',');
    auth_msg.append(s_first);
    auth_msg.push(',');
    auth_msg.append(without_proof[..]);

    let client_sig = crypto::hmac_sha256(stored_key[..], auth_msg[..]);
    var proof: u8[32] = [0; 32];
    for i in 32 { proof[i] = client_key[i] ^ client_sig[i]; }
    let server_sig = crypto::hmac_sha256(server_key[..], auth_msg[..]);

    client_final_out.clear();
    client_final_out.append(without_proof[..]);
    client_final_out.append(",p=");
    base64::encode(client_final_out, proof[..]);

    expected_server_sig_b64_out.clear();
    base64::encode(expected_server_sig_b64_out, server_sig[..]);
    return true;
}

fn scram_verify_server_final(server_final: const u8[:], expected_server_sig_b64: const u8[:]) -> bool {
    if server_final.len < 3 || server_final[0] != 'v' || server_final[1] != '=' { return false; }
    return ct_eq(server_final[2..], expected_server_sig_b64);
}

// Encode PostgreSQL v3.0 CopyData ('d') message.
fn encode_copy_data(chunk: const u8[:], out: u8[>..]&) {
    out.push(PG_MSG_COPY_DATA);
    push_be32(pg_copy_data_len(chunk.len) as! u32, out);
    if chunk.len > 0 { out.append(chunk); }
}

// Encode PostgreSQL v3.0 CopyDone ('c') message.
fn encode_copy_done(out: u8[>..]&) {
    out.push(PG_MSG_COPY_DONE);
    push_be32(4, out);
}

// Encode PostgreSQL v3.0 CopyFail ('f') message with NUL-terminated reason.
fn encode_copy_fail(reason: const u8[:], out: u8[>..]&) {
    out.push(PG_MSG_COPY_FAIL);
    push_be32((4 + reason.len + 1) as! u32, out);
    if reason.len > 0 { out.append(reason); }
    out.push(0);
}

// Parse CopyInResponse ('G') or CopyOutResponse ('H') overall format and column count.
fn parse_copy_response(buf: const u8[:], msg: PgMsg, fmt_out: u8&, cols_out: i64&) -> bool {
    if !msg.ok || (msg.tag != PG_MSG_COPY_IN && msg.tag != PG_MSG_COPY_OUT) || msg.body_len < 3 {
        return false;
    }
    let fmt = buf[msg.body_off];
    if !pg_valid_copy_format(fmt) { return false; }
    let ncols = read_be16(buf, msg.body_off + 1) as i64;
    if 3 + ncols * 2 != msg.body_len { return false; }
    fmt_out = fmt;
    cols_out = ncols;
    return true;
}
