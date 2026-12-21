// The K standard library: `trace` — pure-K W3C Trace Context Level 2 (`tracestate`)
// codec, structured OpenTelemetry Span builder, bounded SpanBatch, and OTLP/JSON exporter.

namespace trace;

import std;
import context;
import hex;

const MAX_TRACESTATE_ENTRIES: i64 = 32;

const SPAN_STATUS_UNSET: i32 = 0;
const SPAN_STATUS_OK:    i32 = 1;
const SPAN_STATUS_ERROR: i32 = 2;

fn is_ts_key_char(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
           c == '_' || c == '-' || c == '*' || c == '/';
}

// W3C Trace Context §3.3.1.1: simple key `[a-z][a-z0-9_\-*/]{0,255}`
// or multi-tenant key `[a-z0-9][a-z0-9_\-*/]{0,240}@[a-z][a-z0-9_\-*/]{0,13}`.
fn is_valid_ts_key(k: const u8[:]) -> bool {
    if k.len == 0 || k.len > 256 { return false; }
    var at: i64 = -1;
    for i in k.len {
        if k[i] == '@' {
            if at >= 0 { return false; }
            at = i;
        }
    }
    if at < 0 {
        if k[0] < 'a' || k[0] > 'z' { return false; }
        for c in k {
            if !is_ts_key_char(c) { return false; }
        }
        return true;
    }
    let tenant = k[0..at];
    let system = k[at + 1..];
    if tenant.len == 0 || tenant.len > 241 || system.len == 0 || system.len > 14 { return false; }
    if !((tenant[0] >= 'a' && tenant[0] <= 'z') || (tenant[0] >= '0' && tenant[0] <= '9')) { return false; }
    if system[0] < 'a' || system[0] > 'z' { return false; }
    for c in tenant {
        if !is_ts_key_char(c) { return false; }
    }
    for c in system {
        if !is_ts_key_char(c) { return false; }
    }
    return true;
}

// W3C Trace Context §3.3.1.2: 1..256 printable ASCII bytes (0x20..0x7e) excluding `,` and `=`,
// with non-blank final character (0x21..0x7e).
fn is_valid_ts_value(v: const u8[:]) -> bool {
    if v.len == 0 || v.len > 256 { return false; }
    if v[v.len - 1] < 0x21 || v[v.len - 1] > 0x7e { return false; }
    for c in v {
        if c < 0x20 || c > 0x7e || c == ',' || c == '=' { return false; }
    }
    return true;
}

fn trim_ows(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

root struct TraceState {
    pool:   u8[>..]  = [],
    k_offs: i64[>..] = [],
    k_lens: i64[>..] = [],
    v_offs: i64[>..] = [],
    v_lens: i64[>..] = [],
    order:  i64[>..] = [],
    failed: bool     = false,
}

fn ts_clear(ts: TraceState&) {
    ts.pool.clear();
    ts.k_offs.clear();
    ts.k_lens.clear();
    ts.v_offs.clear();
    ts.v_lens.clear();
    ts.order.clear();
    ts.failed = false;
}

fn ts_count(ts: TraceState&) -> i64 {
    return ts.order.len;
}

fn ts_key_at(ts: TraceState&, slot: i64) -> const u8[:] {
    let off = ts.k_offs[slot];
    return ts.pool[off..off + ts.k_lens[slot]];
}

fn ts_val_at(ts: TraceState&, slot: i64) -> const u8[:] {
    let off = ts.v_offs[slot];
    return ts.pool[off..off + ts.v_lens[slot]];
}

fn ts_find_order_idx(ts: TraceState&, key: const u8[:]) -> i64 {
    for i in ts.order.len {
        if ts_key_at(ts, ts.order[i]) == key { return i; }
    }
    return -1;
}

// Parse a W3C `tracestate` header. Rejects invalid keys/values, duplicate keys, or >32 entries.
fn parse_tracestate(header: const u8[:], out: TraceState&) -> bool {
    ts_clear(out);
    var pos: i64 = 0;
    while pos < header.len {
        let comma = find(header[pos..], ",");
        let end = if comma < 0 { header.len } else { pos + comma };
        let item = trim_ows(header[pos..end]);
        pos = if comma < 0 { header.len } else { end + 1 };
        if item.len == 0 { continue; }
        if out.order.len >= MAX_TRACESTATE_ENTRIES {
            ts_clear(out);
            return false;
        }
        let eq = find(item, "=");
        if eq <= 0 || eq + 1 >= item.len {
            ts_clear(out);
            return false;
        }
        let k = item[0..eq];
        let v = item[eq + 1..];
        if !is_valid_ts_key(k) || !is_valid_ts_value(v) || ts_find_order_idx(out, k) >= 0 {
            ts_clear(out);
            return false;
        }
        let slot = out.k_offs.len;
        let ko = out.pool.len;
        out.pool.append(k);
        let vo = out.pool.len;
        out.pool.append(v);
        out.k_offs.push(ko);
        out.k_lens.push(k.len);
        out.v_offs.push(vo);
        out.v_lens.push(v.len);
        out.order.push(slot);
    }
    return true;
}

// Insert or update `(key, value)` and move it to the front of `tracestate` per W3C §3.3.1.4.
// Evicts the oldest (tail) entry if already at 32 members.
fn set(ts: TraceState&, key: const u8[:], value: const u8[:]) -> TraceState& {
    if ts.failed || !is_valid_ts_key(key) || !is_valid_ts_value(value) {
        ts.failed = true;
        return ts;
    }
    let existing = ts_find_order_idx(ts, key);
    if existing >= 0 {
        let slot = ts.order[existing];
        let vo = ts.pool.len;
        ts.pool.append(value);
        ts.v_offs[slot] = vo;
        ts.v_lens[slot] = value.len;
        var i = existing;
        while i > 0 {
            ts.order[i] = ts.order[i - 1];
            i -= 1;
        }
        ts.order[0] = slot;
        return ts;
    }
    let slot = ts.k_offs.len;
    let ko = ts.pool.len;
    ts.pool.append(key);
    let vo = ts.pool.len;
    ts.pool.append(value);
    ts.k_offs.push(ko);
    ts.k_lens.push(key.len);
    ts.v_offs.push(vo);
    ts.v_lens.push(value.len);
    if ts.order.len < MAX_TRACESTATE_ENTRIES {
        ts.order.push(slot);
    }
    var i = ts.order.len - 1;
    while i > 0 {
        ts.order[i] = ts.order[i - 1];
        i -= 1;
    }
    ts.order[0] = slot;
    return ts;
}

// Remove `key` from `tracestate` if present.
fn del(ts: TraceState&, key: const u8[:]) -> TraceState& {
    let idx = ts_find_order_idx(ts, key);
    if idx < 0 { return ts; }
    var i = idx;
    while i + 1 < ts.order.len {
        ts.order[i] = ts.order[i + 1];
        i += 1;
    }
    ts.order.pop();
    return ts;
}

fn get(ts: TraceState&, key: const u8[:], out: u8[>..]&) -> bool {
    let idx = ts_find_order_idx(ts, key);
    if idx < 0 { return false; }
    out.append(ts_val_at(ts, ts.order[idx]));
    return true;
}

fn format_header(ts: TraceState&, out: u8[>..]&) -> bool {
    if ts.failed { return false; }
    for i in ts.order.len {
        if i > 0 { out.push(','); }
        let slot = ts.order[i];
        out.append(ts_key_at(ts, slot));
        out.push('=');
        out.append(ts_val_at(ts, slot));
    }
    return true;
}

// ---------------------------------------------------------------------------
// OpenTelemetry-Compatible Span & Bounded OTLP/JSON Exporter
// ---------------------------------------------------------------------------

fn append_json_str(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for c in s {
        if c == '"' {
            out.append("\\\"");
        } else if c == '\\' {
            out.append("\\\\");
        } else if c == '\n' {
            out.append("\\n");
        } else if c < 0x20 {
            out.push(' ');
        } else {
            out.push(c);
        }
    }
    out.push('"');
}

root struct Span {
    trace_id:   u8[16]  = [0; 16],
    span_id:    u8[8]   = [0; 8],
    parent_id:  u8[8]   = [0; 8],
    has_parent: bool    = false,
    name:       u8[>..] = [],
    start_ns:   i64     = 0,
    end_ns:     i64     = 0,
    status:     i32     = SPAN_STATUS_UNSET,
    status_msg: u8[>..] = [],
    attrs_json: u8[>..] = [],
    attr_count: i64     = 0,
}

fn start_span(sp: Span&, tc: const context::TraceContext&, name: const u8[:], start_ns: i64) -> Span& {
    sp.trace_id = tc.trace_id;
    sp.span_id = tc.span_id;
    sp.parent_id = [0; 8];
    sp.has_parent = false;
    sp.name.clear();
    sp.name.append(name);
    sp.start_ns = start_ns;
    sp.end_ns = start_ns;
    sp.status = SPAN_STATUS_UNSET;
    sp.status_msg.clear();
    sp.attrs_json.clear();
    sp.attr_count = 0;
    return sp;
}

fn with_parent(sp: Span&, parent_span_id: const u8[8]&) -> Span& {
    sp.parent_id = parent_span_id;
    sp.has_parent = true;
    return sp;
}

fn attr_str(sp: Span&, key: const u8[:], val: const u8[:]) -> Span& {
    if sp.attr_count > 0 { sp.attrs_json.push(','); }
    sp.attrs_json.append("{\"key\":");
    append_json_str(sp.attrs_json, key);
    sp.attrs_json.append(",\"value\":{\"stringValue\":");
    append_json_str(sp.attrs_json, val);
    sp.attrs_json.append("}}");
    sp.attr_count += 1;
    return sp;
}

fn attr_i64(sp: Span&, key: const u8[:], val: i64) -> Span& {
    if sp.attr_count > 0 { sp.attrs_json.push(','); }
    sp.attrs_json.append("{\"key\":");
    append_json_str(sp.attrs_json, key);
    format(sp.attrs_json, ",\"value\":{\"intValue\":\"", val, "\"}}");
    sp.attr_count += 1;
    return sp;
}

fn attr_bool(sp: Span&, key: const u8[:], val: bool) -> Span& {
    if sp.attr_count > 0 { sp.attrs_json.push(','); }
    sp.attrs_json.append("{\"key\":");
    append_json_str(sp.attrs_json, key);
    sp.attrs_json.append(",\"value\":{\"boolValue\":");
    sp.attrs_json.append(if val { "true" } else { "false" });
    sp.attrs_json.append("}}");
    sp.attr_count += 1;
    return sp;
}

fn set_status(sp: Span&, code: i32, msg: const u8[:]) -> Span& {
    sp.status = code;
    sp.status_msg.clear();
    sp.status_msg.append(msg);
    return sp;
}

fn end_span(sp: Span&, end_ns: i64) -> Span& {
    sp.end_ns = if end_ns >= sp.start_ns { end_ns } else { sp.start_ns };
    return sp;
}

fn duration_ns(sp: Span&) -> i64 {
    return if sp.end_ns >= sp.start_ns { sp.end_ns - sp.start_ns } else { 0 };
}

fn format_span_json(sp: Span&, out: u8[>..]&) {
    var tid_hex: u8[>..] = [];
    var sid_hex: u8[>..] = [];
    hex::encode(tid_hex, sp.trace_id[..]);
    hex::encode(sid_hex, sp.span_id[..]);
    out.append("{\"traceId\":\"");
    out.append(tid_hex[..]);
    out.append("\",\"spanId\":\"");
    out.append(sid_hex[..]);
    out.push('"');
    if sp.has_parent {
        var pid_hex: u8[>..] = [];
        hex::encode(pid_hex, sp.parent_id[..]);
        out.append(",\"parentSpanId\":\"");
        out.append(pid_hex[..]);
        out.push('"');
    }
    out.append(",\"name\":");
    append_json_str(out, sp.name[..]);
    format(out, ",\"startTimeUnixNano\":\"", sp.start_ns, "\",\"endTimeUnixNano\":\"", sp.end_ns,
           "\",\"attributes\":[", sp.attrs_json[..], "],\"status\":{\"code\":", sp.status);
    if sp.status_msg.len > 0 {
        out.append(",\"message\":");
        append_json_str(out, sp.status_msg[..]);
    }
    out.append("}}");
}

root struct SpanBatch {
    cap:        i64     = 0,
    count:      i64     = 0,
    dropped:    i64     = 0,
    spans_json: u8[>..] = [],
}

fn batch_init(b: SpanBatch&, cap: i64) -> SpanBatch& {
    b.cap = if cap > 0 { cap } else { 0 };
    b.count = 0;
    b.dropped = 0;
    b.spans_json.clear();
    return b;
}

fn record(b: SpanBatch&, sp: Span&) -> bool {
    if b.count >= b.cap {
        b.dropped += 1;
        return false;
    }
    if b.count > 0 { b.spans_json.push(','); }
    format_span_json(sp, b.spans_json);
    b.count += 1;
    return true;
}

fn export_otlp_json(b: SpanBatch&, service_name: const u8[:], out: u8[>..]&) {
    out.append("{\"resourceSpans\":[{\"resource\":{\"attributes\":[{\"key\":\"service.name\",\"value\":{\"stringValue\":");
    append_json_str(out, service_name);
    out.append("}}]},\"scopeSpans\":[{\"scope\":{\"name\":\"klang.trace\"},\"spans\":[");
    out.append(b.spans_json[..]);
    out.append("]}]}]}");
}
