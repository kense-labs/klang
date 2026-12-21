// The K standard library: `net.resp` — pure-K Redis RESP2 / RESP3 wire protocol
// encoder and streaming frame parser with formally verified framing invariants.

namespace resp;

import std;

const RESP_SIMPLE: i32 = 1; // +OK\r\n
const RESP_ERROR:  i32 = 2; // -ERR ...\r\n
const RESP_INT:    i32 = 3; // :42\r\n
const RESP_BULK:   i32 = 4; // $3\r\nfoo\r\n
const RESP_NULL:   i32 = 5; // $-1\r\n or _\r\n
const RESP_ARRAY:  i32 = 6; // *2\r\n...
const RESP_BOOL:   i32 = 7; // #t\r\n / #f\r\n (RESP3)

struct RespFrame {
    kind:     i32  = 0,
    str_off:  i64  = 0,
    str_len:  i64  = 0,
    int_val:  i64  = 0,
    bool_val: bool = false,
    count:    i64  = 0,
    next_pos: i64  = 0,
    ok:       bool = false,
}

fn resp_kind_valid(k: i32) -> bool
    ensures valid: result == (k >= RESP_SIMPLE && k <= RESP_BOOL)
{
    return k >= RESP_SIMPLE && k <= RESP_BOOL;
}

fn resp_frame_remaining(pos: i64, total: i64) -> i64
    requires 0 <= pos && pos <= total
    ensures rem: result == total - pos && result >= 0
{
    return total - pos;
}

fn resp_valid_array_count(n: i64, max_elems: i64) -> bool
    requires max_elems >= 0
    ensures ok: result == (0 <= n && n <= max_elems)
{
    return n >= 0 && n <= max_elems;
}

fn append_dec(v: i64, out: u8[>..]&) {
    if v == 0 {
        out.push('0');
        return;
    }
    var x = v;
    if x < 0 {
        out.push('-');
        x = -x;
    }
    var tmp: u8[20] = [0; 20];
    var n:   i64    = 0;
    while x > 0 {
        tmp[n] = ('0' + ((x % 10) as! u8));
        x /= 10;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(tmp[n]);
    }
}

fn encode_simple(s: const u8[:], out: u8[>..]&) {
    out.push('+');
    out.append(s);
    out.append("\r\n");
}

fn encode_error(s: const u8[:], out: u8[>..]&) {
    out.push('-');
    out.append(s);
    out.append("\r\n");
}

fn encode_int(v: i64, out: u8[>..]&) {
    out.push(':');
    append_dec(v, out);
    out.append("\r\n");
}

fn encode_bulk(s: const u8[:], out: u8[>..]&) {
    out.push('$');
    append_dec(s.len, out);
    out.append("\r\n");
    if s.len > 0 { out.append(s); }
    out.append("\r\n");
}

fn encode_null_bulk(out: u8[>..]&) {
    out.append("$-1\r\n");
}

fn encode_bool(v: bool, out: u8[>..]&) {
    out.push('#');
    out.push(if v { 't' } else { 'f' });
    out.append("\r\n");
}

fn encode_array_hdr(count: i64, out: u8[>..]&) {
    out.push('*');
    append_dec(count, out);
    out.append("\r\n");
}

fn find_crlf(buf: const u8[:], pos: i64) -> i64 {
    var i = pos;
    while i + 1 < buf.len {
        if buf[i] == '\r' && buf[i + 1] == '\n' { return i; }
        i += 1;
    }
    return -1;
}

fn parse_i64_line(buf: const u8[:], start: i64, end: i64, out: i64&) -> bool {
    if start >= end { return false; }
    var i = start;
    var neg = false;
    if buf[i] == '-' {
        neg = true;
        i += 1;
        if i >= end { return false; }
    }
    var acc: i64 = 0;
    while i < end {
        let c = buf[i];
        if c < '0' || c > '9' { return false; }
        acc = acc * 10 + (c - '0');
        i += 1;
    }
    out = if neg { -acc } else { acc };
    return true;
}

// Decode one RESP2/RESP3 frame starting at `pos` in `buf`.
fn decode_frame(buf: const u8[:], pos: i64) -> RespFrame {
    if pos < 0 || pos >= buf.len { return RespFrame { .. }; }
    let tag = buf[pos];
    let eol = find_crlf(buf, pos + 1);
    if eol < 0 { return RespFrame { .. }; }
    let next = eol + 2;

    if tag == '+' || tag == '-' {
        let k = if tag == '+' { RESP_SIMPLE } else { RESP_ERROR };
        return RespFrame {
            kind:     k,
            str_off:  pos + 1,
            str_len:  eol - (pos + 1),
            next_pos: next,
            ok:       true,
        };
    }
    if tag == ':' {
        var v: i64 = 0;
        if !parse_i64_line(buf, pos + 1, eol, v) { return RespFrame { .. }; }
        return RespFrame { kind: RESP_INT, int_val: v, next_pos: next, ok: true };
    }
    if tag == '_' {
        if eol != pos + 1 { return RespFrame { .. }; }
        return RespFrame { kind: RESP_NULL, next_pos: next, ok: true };
    }
    if tag == '#' {
        if eol != pos + 2 || (buf[pos + 1] != 't' && buf[pos + 1] != 'f') {
            return RespFrame { .. };
        }
        return RespFrame {
            kind:     RESP_BOOL,
            bool_val: buf[pos + 1] == 't',
            next_pos: next,
            ok:       true,
        };
    }
    if tag == '$' {
        var n: i64 = 0;
        if !parse_i64_line(buf, pos + 1, eol, n) { return RespFrame { .. }; }
        if n == -1 { return RespFrame { kind: RESP_NULL, next_pos: next, ok: true }; }
        if n < 0 || resp_frame_remaining(next, buf.len) < n + 2 { return RespFrame { .. }; }
        if buf[next + n] != '\r' || buf[next + n + 1] != '\n' { return RespFrame { .. }; }
        return RespFrame {
            kind:     RESP_BULK,
            str_off:  next,
            str_len:  n,
            next_pos: next + n + 2,
            ok:       true,
        };
    }
    if tag == '*' {
        var cnt: i64 = 0;
        if !parse_i64_line(buf, pos + 1, eol, cnt) { return RespFrame { .. }; }
        if cnt == -1 { return RespFrame { kind: RESP_NULL, next_pos: next, ok: true }; }
        if !resp_valid_array_count(cnt, 1000000) { return RespFrame { .. }; }
        return RespFrame { kind: RESP_ARRAY, count: cnt, next_pos: next, ok: true };
    }
    return RespFrame { .. };
}
