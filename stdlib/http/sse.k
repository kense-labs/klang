// The K standard library: `http.sse`: W3C Server-Sent Events (EventSource)
// incremental chunked stream parser and injection-safe server-side encoder.

namespace sse;

import std;

struct Event {
    event_off: i64 = 0,
    event_len: i64 = 0,
    data_off:  i64 = 0,
    data_len:  i64 = 0,
    id_off:    i64 = 0,
    id_len:    i64 = 0,
    retry_ms:  i64 = -1,
}

root struct Parser {
    line_buf:  u8[>..]    = [],
    cur_event: u8[>..]    = [],
    cur_data:  u8[>..]    = [],
    cur_id:    u8[>..]    = [],
    cur_retry: i64        = -1,
    has_data:  bool       = false,
    saw_cr:    bool       = false,
    events:    Event[>..] = [],
    arena:     u8[>..]    = [],
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn dispatch_event(p: Parser&) {
    if !p.has_data {
        p.cur_event.resize(0);
        p.cur_retry = -1;
        return;
    }
    let eoff = p.arena.len;
    if p.cur_event.len > 0 { p.arena.append(p.cur_event[..]); }
    let doff = p.arena.len;
    if p.cur_data.len > 0 { p.arena.append(p.cur_data[..]); }
    let ioff = p.arena.len;
    if p.cur_id.len > 0 { p.arena.append(p.cur_id[..]); }

    p.events.push(Event {
        event_off: eoff,
        event_len: p.cur_event.len,
        data_off:  doff,
        data_len:  p.cur_data.len,
        id_off:    ioff,
        id_len:    p.cur_id.len,
        retry_ms:  p.cur_retry,
    });
    p.cur_event.resize(0);
    p.cur_data.resize(0);
    p.cur_retry = -1;
    p.has_data = false;
}

fn process_line(p: Parser&, line: const u8[:]) {
    if line.len == 0 {
        dispatch_event(p);
        return;
    }
    // Comment line starting with ':'.
    if line[0] == ':' { return; }

    var colon: i64 = -1;
    for i in line.len {
        if line[i] == ':' {
            colon = i;
            break;
        }
    }
    let field = if colon >= 0 { line[0..colon] } else { line };
    var vstart: i64 = if colon >= 0 { colon + 1 } else { line.len };
    if vstart < line.len && line[vstart] == ' ' { vstart += 1; }
    let val = line[vstart..];

    if bytes_eq(field, "data") {
        if p.has_data { p.cur_data.push('\n'); }
        if val.len > 0 { p.cur_data.append(val); }
        p.has_data = true;
    } else if bytes_eq(field, "event") {
        p.cur_event.resize(0);
        if val.len > 0 { p.cur_event.append(val); }
    } else if bytes_eq(field, "id") {
        // WHATWG SSE spec: ignore `id` field containing NUL.
        for i in val.len {
            if val[i] == 0 { return; }
        }
        p.cur_id.resize(0);
        if val.len > 0 { p.cur_id.append(val); }
    } else if bytes_eq(field, "retry") {
        if val.len == 0 { return; }
        var acc: i64 = 0;
        for i in val.len {
            let c = val[i];
            if c < '0' || c > '9' { return; }
            acc = acc * 10 + (c - '0');
        }
        p.cur_retry = acc;
    }
}

// Feed an arbitrary byte chunk into the SSE parser (supports \r\n, \n, and \r across chunks).
fn feed(p: Parser&, chunk: const u8[:]) {
    for i in chunk.len {
        let c = chunk[i];
        if p.saw_cr {
            p.saw_cr = false;
            if c == '\n' { continue; }
        }
        if c == '\r' || c == '\n' {
            if c == '\r' { p.saw_cr = true; }
            var line_copy: u8[>..] = [];
            if p.line_buf.len > 0 { line_copy.append(p.line_buf[..]); }
            p.line_buf.resize(0);
            process_line(p, line_copy[..]);
        } else {
            p.line_buf.push(c);
        }
    }
}

// Flush any pending line / buffered event at end-of-stream.
fn finish(p: Parser&) {
    if p.line_buf.len > 0 {
        var line_copy: u8[>..] = [];
        line_copy.append(p.line_buf[..]);
        p.line_buf.resize(0);
        process_line(p, line_copy[..]);
    }
    dispatch_event(p);
}

fn event_count(p: const Parser&) -> i64 { return p.events.len; }

// Event type name (defaults to "message" per W3C SSE spec when unspecified).
fn event_type(p: const Parser&, idx: i64) -> const u8[:] {
    let e = p.events[idx];
    if e.event_len == 0 { return "message"; }
    return p.arena[e.event_off..e.event_off + e.event_len];
}

fn event_data(p: const Parser&, idx: i64) -> const u8[:] {
    let e = p.events[idx];
    return p.arena[e.data_off..e.data_off + e.data_len];
}

fn event_id(p: const Parser&, idx: i64) -> const u8[:] {
    let e = p.events[idx];
    return p.arena[e.id_off..e.id_off + e.id_len];
}

fn event_retry(p: const Parser&, idx: i64) -> i64 { return p.events[idx].retry_ms; }

// Clear already-consumed events while preserving parser state (last id / partial line).
fn clear_events(p: Parser&) {
    p.events.resize(0);
    p.arena.resize(0);
}

fn append_sanitized_line(s: const u8[:], out: u8[>..]&) {
    for i in s.len {
        let c = s[i];
        if c != '\r' && c != '\n' && c != 0 { out.push(c); }
    }
}

fn append_i64_dec(v: i64, out: u8[>..]&) {
    if v == 0 {
        out.push('0');
        return;
    }
    var buf: u8[20] = [0; 20];
    var n:   i64    = 0;
    var x = v;
    while x > 0 {
        buf[n] = ('0' + ((x % 10) as! u8));
        x /= 10;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(buf[n]);
    }
}

// Format one SSE frame into `out`, splitting multi-line `data` into `data:` lines
// and stripping CR/LF/NUL from `event_name` and `id` to prevent frame injection.
fn format_event(event_name: const u8[:], data: const u8[:], id: const u8[:],
                retry_ms: i64, out: u8[>..]&) {
    if event_name.len > 0 {
        out.append("event: ");
        append_sanitized_line(event_name, out);
        out.push('\n');
    }
    if id.len > 0 {
        out.append("id: ");
        append_sanitized_line(id, out);
        out.push('\n');
    }
    if retry_ms >= 0 {
        out.append("retry: ");
        append_i64_dec(retry_ms, out);
        out.push('\n');
    }
    var pos: i64 = 0;
    while true {
        out.append("data: ");
        var line_end = pos;
        while line_end < data.len && data[line_end] != '\n' && data[line_end] != '\r' {
            line_end += 1;
        }
        if line_end > pos { out.append(data[pos..line_end]); }
        out.push('\n');
        if line_end >= data.len { break; }
        pos = line_end + 1;
        if data[line_end] == '\r' && pos < data.len && data[pos] == '\n' { pos += 1; }
    }
    out.push('\n');
}
