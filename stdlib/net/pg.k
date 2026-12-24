// The K standard library: `net.pg` — pure-K PostgreSQL v3.0 TCP client built
// over `net` and `net.pgwire` (trust & RFC 7677 SCRAM-SHA-256 authentication,
// Simple Query, Extended Query Parse/Bind/Execute/Sync, Close, and SQLSTATE
// error extraction) with formally verified port, timeout, and buffer invariants.

namespace pg;

import std;
import net;
import net.pgwire;
import tls;
import context;
import sql;

root struct Client {
    fd:              i64          = -1,
    use_tls:         bool         = false,
    tls_ch:          tls::Channel = tls::Channel { .. },
    rx:              u8[>..]      = [],
    rx_pos:          i64          = 0,
    read_timeout_ms: i32          = 5000,
    tx_status:       u8           = 'I',
    last_err_code:   u8[>..]      = [],
    last_err_msg:    u8[>..]      = [],
}

root struct ResultRows {
    buf:      u8[>..]  = [],
    msg_offs: i64[>..] = [],
    msg_lens: i64[>..] = [],
}

fn pg_valid_port(port: i32) -> bool
    ensures valid: result == (port >= 1 && port <= 65535)
{
    return port >= 1 && port <= 65535;
}

fn pg_valid_timeout(ms: i32) -> bool
    ensures valid: result == (ms >= 1 && ms <= 600000)
{
    return ms >= 1 && ms <= 600000;
}

fn pg_buf_avail(total_len: i64, pos: i64) -> i64
    requires 0 <= pos && pos <= total_len && total_len <= 1073741824
    ensures exact: result == total_len - pos && result >= 0
{
    return total_len - pos;
}

fn pg_ssl_upgrade_ok(reply_byte: u8) -> bool
    ensures exact: result == (reply_byte == 'S')
{
    return reply_byte == 'S';
}

fn pg_effective_timeout_ms(base_ms: i32, has_deadline: bool, rem_ms: i32) -> i32
    requires 1 <= base_ms && base_ms <= 600000 && 0 <= rem_ms && rem_ms <= 600000
    ensures bounded: 0 <= result && result <= base_ms && (has_deadline || result == base_ms) && (!has_deadline || result <= rem_ms)
{
    if !has_deadline { return base_ms; }
    if rem_ms < base_ms { return rem_ms; }
    return base_ms;
}

fn rows_clear(r: ResultRows&) {
    r.buf.clear();
    r.msg_offs.clear();
    r.msg_lens.clear();
}

fn rows_count(r: const ResultRows&) -> i64 {
    return r.msg_offs.len;
}

fn row_field(r: const ResultRows&, row_idx: i64, col_idx: i64, is_null_out: bool&, val_out: u8[>..]&) -> bool {
    is_null_out = false;
    val_out.clear();
    if row_idx < 0 || row_idx >= r.msg_offs.len { return false; }
    let off = r.msg_offs[row_idx];
    let raw = r.buf[off..off + r.msg_lens[row_idx]];
    let msg = pgwire::decode_msg(raw, 0);
    var foff: i64 = 0;
    var flen: i64 = 0;
    if !pgwire::parse_data_row_field(raw, msg, col_idx, is_null_out, foff, flen) { return false; }
    if !is_null_out && flen > 0 { val_out.append(raw[foff..foff + flen]); }
    return true;
}

fn is_connected(c: const Client&) -> bool {
    return c.fd > 0;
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

fn close(c: Client&) {
    if c.fd > 0 {
        var term: u8[>..] = [];
        pgwire::encode_terminate(term);
        let _ = tx_write(c, term[..]);
        if c.use_tls {
            let _ = tls::shutdown(c.fd, c.tls_ch);
            c.use_tls = false;
        }
        net::close(c.fd);
        c.fd = -1;
    }
    c.rx.clear();
    c.rx_pos = 0;
    c.tx_status = 'I';
}

fn read_msg(c: Client&, tag_out: u8&, frame_out: u8[>..]&) -> bool {
    frame_out.clear();
    if c.fd <= 0 { return false; }
    var got = false;
    for _ in 64 {
        if pg_buf_avail(c.rx.len, c.rx_pos) >= 5 {
            let m = pgwire::decode_msg(c.rx[..], c.rx_pos);
            if m.ok {
                tag_out = m.tag;
                frame_out.append(c.rx[c.rx_pos..m.next_pos]);
                c.rx_pos = m.next_pos;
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

fn record_error(c: Client&, frame: const u8[:]) {
    c.last_err_code.clear();
    c.last_err_msg.clear();
    let msg = pgwire::decode_msg(frame, 0);
    let _ = pgwire::parse_error_field(frame, msg, 'C', c.last_err_code);
    let _ = pgwire::parse_error_field(frame, msg, 'M', c.last_err_msg);
}

fn drain_until_ready(c: Client&, rows: ResultRows&, collect_rows: bool) -> bool {
    var ok = false;
    var saw_err = false;
    var frame: u8[>..] = [];
    for _ in 1024 {
        var tag: u8 = 0;
        if !read_msg(c, tag, frame) { break; }
        if tag == pgwire::PG_MSG_ERROR {
            record_error(c, frame[..]);
            saw_err = true;
        } else if tag == pgwire::PG_MSG_ROW && collect_rows {
            let off = rows.buf.len;
            rows.buf.append(frame[..]);
            rows.msg_offs.push(off);
            rows.msg_lens.push(frame.len);
        } else if tag == pgwire::PG_MSG_READY {
            let msg = pgwire::decode_msg(frame[..], 0);
            var st: u8 = 'I';
            if pgwire::parse_ready_status(frame[..], msg, st) { c.tx_status = st; }
            ok = !saw_err;
            break;
        }
    }
    return ok;
}

fn open_tcp_startup(c: Client&, host: const u8[:], port: i32, user: const u8[:], db: const u8[:], timeout_ms: i32) -> bool {
    if !pg_valid_port(port) || !pg_valid_timeout(timeout_ms) { return false; }
    close(c);
    c.last_err_code.clear();
    c.last_err_msg.clear();
    let fd = net::connect_tcp(host, port, timeout_ms);
    if fd <= 0 { return false; }
    let _ = net::set_timeout(fd, timeout_ms, timeout_ms);
    c.fd = fd;
    c.read_timeout_ms = timeout_ms;
    var startup: u8[>..] = [];
    pgwire::encode_startup(user, db, startup);
    if !net::write_all(c.fd, startup[..]) { close(c); return false; }
    return true;
}

// Connect to PostgreSQL using trust authentication (AuthenticationOk -> ReadyForQuery).
fn connect_trust(c: Client&, host: const u8[:], port: i32, user: const u8[:], db: const u8[:], timeout_ms: i32 = 5000) -> bool {
    if !open_tcp_startup(c, host, port, user, db, timeout_ms) { return false; }
    var tag:   u8      = 0;
    var frame: u8[>..] = [];
    if !read_msg(c, tag, frame) { close(c); return false; }
    if tag == pgwire::PG_MSG_ERROR {
        record_error(c, frame[..]);
        close(c);
        return false;
    }
    let msg = pgwire::decode_msg(frame[..], 0);
    var akind: i64 = -1;
    if !pgwire::parse_auth_kind(frame[..], msg, akind) || akind != pgwire::PG_AUTH_OK { close(c); return false; }
    var dummy = ResultRows { .. };
    if !drain_until_ready(c, dummy, false) { close(c); return false; }
    return true;
}

fn open_tls_startup(c: Client&, host: const u8[:], port: i32, user: const u8[:], db: const u8[:],
                    ca_cert_der: const u8[:], timeout_ms: i32) -> bool {
    if !pg_valid_port(port) || !pg_valid_timeout(timeout_ms) || ca_cert_der.len == 0 { return false; }
    close(c);
    c.last_err_code.clear();
    c.last_err_msg.clear();
    let fd = net::connect_tcp(host, port, timeout_ms);
    if fd <= 0 { return false; }
    let _ = net::set_timeout(fd, timeout_ms, timeout_ms);
    c.fd = fd;
    c.read_timeout_ms = timeout_ms;
    var ssl_req: u8[>..] = [];
    pgwire::encode_ssl_request(ssl_req);
    if !net::write_all(c.fd, ssl_req[..]) { close(c); return false; }
    var rep: u8[>..] = [];
    var accepted = false;
    if net::read(c.fd, rep, 1) != 1 || !pgwire::parse_ssl_reply(rep[..], accepted) || !pg_ssl_upgrade_ok(rep[0]) {
        close(c);
        return false;
    }
    if !tls::client_handshake(c.fd, host, ca_cert_der, c.tls_ch) { close(c); return false; }
    c.use_tls = true;
    var startup: u8[>..] = [];
    pgwire::encode_startup(user, db, startup);
    if !tx_write(c, startup[..]) { close(c); return false; }
    return true;
}

fn complete_scram_auth(c: Client&, password: const u8[:], c_nonce: const u8[:],
                       bare: const u8[:], cfirst: const u8[:]) -> bool {
    var tag:   u8      = 0;
    var frame: u8[>..] = [];
    if !read_msg(c, tag, frame) { close(c); return false; }
    if tag == pgwire::PG_MSG_ERROR {
        record_error(c, frame[..]);
        close(c);
        return false;
    }
    var msg = pgwire::decode_msg(frame[..], 0);
    var akind: i64 = -1;
    if !pgwire::parse_auth_kind(frame[..], msg, akind) || akind != pgwire::PG_AUTH_SASL { close(c); return false; }

    var wire: u8[>..] = [];
    pgwire::encode_sasl_initial("SCRAM-SHA-256", cfirst, wire);
    if !tx_write(c, wire[..]) { close(c); return false; }

    // Read AuthenticationSASLContinue (kind=11)
    if !read_msg(c, tag, frame) { close(c); return false; }
    msg = pgwire::decode_msg(frame[..], 0);
    if !pgwire::parse_auth_kind(frame[..], msg, akind) || akind != pgwire::PG_AUTH_SASL_CONT { close(c); return false; }
    let s_first = frame[msg.body_off + 4..msg.body_off + msg.body_len];
    var r_nonce: u8[>..] = [];
    var salt:    u8[>..] = [];
    var iters:   i64     = 0;
    if !pgwire::scram_parse_server_first(s_first, c_nonce, r_nonce, salt, iters) { close(c); return false; }
    var cfinal:        u8[>..] = [];
    var expected_ssig: u8[>..] = [];
    if !pgwire::scram_client_final(password, bare, s_first, r_nonce[..], salt[..], iters, cfinal, expected_ssig) { close(c); return false; }
    wire.clear();
    pgwire::encode_sasl_response(cfinal[..], wire);
    if !tx_write(c, wire[..]) { close(c); return false; }

    // Read AuthenticationSASLFinal (kind=12) and verify server signature in constant time
    if !read_msg(c, tag, frame) { close(c); return false; }
    msg = pgwire::decode_msg(frame[..], 0);
    if !pgwire::parse_auth_kind(frame[..], msg, akind) || akind != pgwire::PG_AUTH_SASL_FINAL { close(c); return false; }
    let s_final = frame[msg.body_off + 4..msg.body_off + msg.body_len];
    if !pgwire::scram_verify_server_final(s_final, expected_ssig[..]) { close(c); return false; }

    // Expect AuthenticationOk (kind=0) then ReadyForQuery
    if !read_msg(c, tag, frame) { close(c); return false; }
    msg = pgwire::decode_msg(frame[..], 0);
    if !pgwire::parse_auth_kind(frame[..], msg, akind) || akind != pgwire::PG_AUTH_OK { close(c); return false; }
    var dummy = ResultRows { .. };
    if !drain_until_ready(c, dummy, false) { close(c); return false; }
    return true;
}

// Connect to PostgreSQL using RFC 5802 / RFC 7677 SCRAM-SHA-256 authentication.
fn connect_scram(c: Client&, host: const u8[:], port: i32, user: const u8[:], password: const u8[:],
                 db: const u8[:], c_nonce: const u8[:], timeout_ms: i32 = 5000) -> bool {
    var bare:   u8[>..] = [];
    var cfirst: u8[>..] = [];
    if !pgwire::scram_client_first(user, c_nonce, bare, cfirst) { return false; }
    if !open_tcp_startup(c, host, port, user, db, timeout_ms) { return false; }
    return complete_scram_auth(c, password, c_nonce, bare[..], cfirst[..]);
}

// Connect to PostgreSQL with SSLRequest -> pure-K TLS 1.3 upgrade -> SCRAM-SHA-256 authentication.
fn connect_scram_tls(c: Client&, host: const u8[:], port: i32, user: const u8[:], password: const u8[:],
                     db: const u8[:], c_nonce: const u8[:], ca_cert_der: const u8[:],
                     timeout_ms: i32 = 5000) -> bool {
    var bare:   u8[>..] = [];
    var cfirst: u8[>..] = [];
    if !pgwire::scram_client_first(user, c_nonce, bare, cfirst) { return false; }
    if !open_tls_startup(c, host, port, user, db, ca_cert_der, timeout_ms) { return false; }
    return complete_scram_auth(c, password, c_nonce, bare[..], cfirst[..]);
}

fn apply_ctx_timeout(c: Client&, ctx: context::Context&) -> bool {
    if c.fd <= 0 || context::is_done(ctx) { return false; }
    let rem, has_dl = context::remaining_ms(ctx);
    let clamped: i32 = (if rem < 0 { 0 } else if rem > 600000 { 600000 } else { rem }) as! i32;
    let base = if pg_valid_timeout(c.read_timeout_ms) { c.read_timeout_ms } else { 5000 };
    let eff = pg_effective_timeout_ms(base, has_dl, clamped);
    if eff <= 0 { return false; }
    let _ = net::set_timeout(c.fd, eff, eff);
    return true;
}

fn query_simple(c: Client&, sql: const u8[:], rows_out: ResultRows&) -> bool {
    rows_clear(rows_out);
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    pgwire::encode_query(sql, wire);
    if !tx_write(c, wire[..]) { return false; }
    return drain_until_ready(c, rows_out, true);
}

// Execute a query with `context::Context` cancellation/deadline and typed `sql::Params` binding.
// Closes `c` on transport/cancellation failure so half-read frames never poison a pool.
fn query_ctx(c: Client&, ctx: context::Context&, sql_text: const u8[:], params: sql::Params&, rows_out: ResultRows&) -> bool {
    rows_clear(rows_out);
    if !apply_ctx_timeout(c, ctx) { return false; }
    c.last_err_code.clear();
    c.last_err_msg.clear();
    var bound: u8[>..] = [];
    var ok = false;
    if sql::count(params) > 0 {
        if !sql::bind_query(sql_text, params, bound) { return false; }
        ok = query_simple(c, bound[..], rows_out);
    } else {
        ok = query_simple(c, sql_text, rows_out);
    }
    if !ok && (context::is_done(ctx) || c.last_err_code.len == 0) {
        close(c);
        return false;
    }
    if c.fd > 0 { let _ = net::set_timeout(c.fd, c.read_timeout_ms, c.read_timeout_ms); }
    return ok;
}

fn begin_tx(c: Client&, ctx: context::Context&, tx: sql::TxState&) -> bool {
    if sql::status(tx) != sql::TX_IDLE { return false; }
    var empty_p = sql::Params { .. };
    var dummy = ResultRows { .. };
    if !query_ctx(c, ctx, "BEGIN", empty_p, dummy) { return false; }
    return sql::begin(tx);
}

fn commit_tx(c: Client&, ctx: context::Context&, tx: sql::TxState&) -> bool {
    if sql::status(tx) != sql::TX_ACTIVE { return false; }
    var empty_p = sql::Params { .. };
    var dummy = ResultRows { .. };
    if !query_ctx(c, ctx, "COMMIT", empty_p, dummy) { return false; }
    return sql::commit(tx);
}

fn rollback_tx(c: Client&, ctx: context::Context&, tx: sql::TxState&) -> bool {
    if sql::status(tx) != sql::TX_ACTIVE { return false; }
    var empty_p = sql::Params { .. };
    var dummy = ResultRows { .. };
    let ok = query_ctx(c, ctx, "ROLLBACK", empty_p, dummy);
    let _ = sql::rollback(tx);
    return ok;
}

fn exec_prepared(c: Client&, stmt: const u8[:], sql: const u8[:], params: const u8[:][:], rows_out: ResultRows&) -> bool {
    rows_clear(rows_out);
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    pgwire::encode_parse(stmt, sql, wire);
    pgwire::encode_bind_text("", stmt, params, wire);
    pgwire::encode_execute("", 0, wire);
    pgwire::encode_sync(wire);
    if !tx_write(c, wire[..]) { return false; }
    return drain_until_ready(c, rows_out, true);
}

fn close_stmt(c: Client&, stmt: const u8[:]) -> bool {
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    pgwire::encode_close_stmt(stmt, wire);
    pgwire::encode_sync(wire);
    if !tx_write(c, wire[..]) { return false; }
    var dummy = ResultRows { .. };
    return drain_until_ready(c, dummy, false);
}

fn copy_start_common(c: Client&, sql: const u8[:], expect_tag: u8, fmt_out: u8&, cols_out: i64&) -> bool {
    fmt_out = 0;
    cols_out = 0;
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    pgwire::encode_query(sql, wire);
    if !tx_write(c, wire[..]) { return false; }
    var tag:   u8      = 0;
    var frame: u8[>..] = [];
    if !read_msg(c, tag, frame) { return false; }
    if tag == pgwire::PG_MSG_ERROR {
        record_error(c, frame[..]);
        var dummy = ResultRows { .. };
        let _ = drain_until_ready(c, dummy, false);
        return false;
    }
    let msg = pgwire::decode_msg(frame[..], 0);
    return tag == expect_tag && pgwire::parse_copy_response(frame[..], msg, fmt_out, cols_out);
}

// Start a PostgreSQL `COPY ... FROM STDIN` stream; returns overall format (0=text, 1=binary) and column count.
fn copy_in_start(c: Client&, sql: const u8[:], fmt_out: u8&, cols_out: i64&) -> bool {
    return copy_start_common(c, sql, pgwire::PG_MSG_COPY_IN, fmt_out, cols_out);
}

// Send one `CopyData` chunk during an active `COPY ... FROM STDIN` stream.
fn copy_in_data(c: Client&, chunk: const u8[:]) -> bool {
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    pgwire::encode_copy_data(chunk, wire);
    return tx_write(c, wire[..]);
}

// Finish a `COPY ... FROM STDIN` stream with `CopyDone` and wait for `ReadyForQuery`.
fn copy_in_done(c: Client&) -> bool {
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    pgwire::encode_copy_done(wire);
    if !tx_write(c, wire[..]) { return false; }
    var dummy = ResultRows { .. };
    return drain_until_ready(c, dummy, false);
}

// Abort an active `COPY ... FROM STDIN` stream with `CopyFail` and synchronize to `ReadyForQuery`.
fn copy_in_fail(c: Client&, reason: const u8[:]) -> bool {
    if c.fd <= 0 { return false; }
    var wire: u8[>..] = [];
    pgwire::encode_copy_fail(reason, wire);
    if !tx_write(c, wire[..]) { return false; }
    var dummy = ResultRows { .. };
    let _ = drain_until_ready(c, dummy, false);
    return c.last_err_code.len > 0 || c.last_err_msg.len > 0;
}

// Start a PostgreSQL `COPY ... TO STDOUT` stream; returns overall format and column count.
fn copy_out_start(c: Client&, sql: const u8[:], fmt_out: u8&, cols_out: i64&) -> bool {
    return copy_start_common(c, sql, pgwire::PG_MSG_COPY_OUT, fmt_out, cols_out);
}

// Read the next chunk from an active `COPY ... TO STDOUT` stream.
// Sets `done_out = true` and returns `true` when `CopyDone` -> `ReadyForQuery` completes cleanly.
fn copy_out_read(c: Client&, chunk_out: u8[>..]&, done_out: bool&) -> bool {
    chunk_out.clear();
    done_out = false;
    var tag:   u8      = 0;
    var frame: u8[>..] = [];
    if !read_msg(c, tag, frame) { return false; }
    if tag == pgwire::PG_MSG_COPY_DATA {
        let msg = pgwire::decode_msg(frame[..], 0);
        if msg.body_len > 0 { chunk_out.append(frame[msg.body_off..msg.body_off + msg.body_len]); }
        return true;
    }
    if tag == pgwire::PG_MSG_COPY_DONE {
        done_out = true;
        var dummy = ResultRows { .. };
        return drain_until_ready(c, dummy, false);
    }
    if tag == pgwire::PG_MSG_ERROR {
        record_error(c, frame[..]);
        var dummy = ResultRows { .. };
        let _ = drain_until_ready(c, dummy, false);
    }
    return false;
}
