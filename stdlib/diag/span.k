// The K standard library: `diag.span` — pure-K OpenTelemetry OTLP/JSON
// distributed tracing span recorder (`SpanLog`, `record_span`, `export_otlp_json`)
// with formally verified W3C ID-length, status-code, and duration invariants.

namespace span;

import std;

const STATUS_UNSET: i64 = 0;
const STATUS_OK:    i64 = 1;
const STATUS_ERROR: i64 = 2;

root struct SpanLog {
    service_name: u8[>..]  = [],
    str_pool:     u8[>..]  = [],
    trace_offs:   i64[>..] = [],
    span_offs:    i64[>..] = [],
    parent_offs:  i64[>..] = [],
    parent_lens:  i64[>..] = [],
    name_offs:    i64[>..] = [],
    name_lens:    i64[>..] = [],
    start_ns:     i64[>..] = [],
    end_ns:       i64[>..] = [],
    statuses:     i64[>..] = [],
}

fn span_valid_status(s: i64) -> bool
    ensures valid: result == (STATUS_UNSET <= s && s <= STATUS_ERROR)
{
    return STATUS_UNSET <= s && s <= STATUS_ERROR;
}

fn span_valid_ids(trace_len: i64, span_len: i64, parent_len: i64) -> bool
    ensures valid: result == (trace_len == 32 && span_len == 16 && (parent_len == 0 || parent_len == 16))
{
    return trace_len == 32 && span_len == 16 && (parent_len == 0 || parent_len == 16);
}

fn span_duration_ns(start: i64, end: i64) -> i64
    requires 0 <= start && start <= end && end <= 4000000000000000000
    ensures non_neg: result == end - start && result >= 0
{
    return end - start;
}

fn init(log: SpanLog&, service: const u8[:]) -> bool {
    if service.len == 0 { return false; }
    log.service_name.clear(); log.service_name.append(service);
    log.str_pool.clear();
    log.trace_offs.clear(); log.span_offs.clear();
    log.parent_offs.clear(); log.parent_lens.clear();
    log.name_offs.clear(); log.name_lens.clear();
    log.start_ns.clear(); log.end_ns.clear();
    log.statuses.clear();
    return true;
}

fn record_span(log: SpanLog&, trace_id32: const u8[:], span_id16: const u8[:], parent_id: const u8[:],
               name: const u8[:], start_ns: i64, end_ns: i64, status: i64 = STATUS_OK) -> bool {
    if !span_valid_ids(trace_id32.len, span_id16.len, parent_id.len) || name.len == 0 || !span_valid_status(status) {
        return false;
    }
    if start_ns < 0 || end_ns < start_ns || end_ns > 4000000000000000000 { return false; }
    let toff = log.str_pool.len; log.str_pool.append(trace_id32);
    let soff = log.str_pool.len; log.str_pool.append(span_id16);
    let poff = log.str_pool.len;
    if parent_id.len > 0 { log.str_pool.append(parent_id); }
    let noff = log.str_pool.len; log.str_pool.append(name);

    log.trace_offs.push(toff);
    log.span_offs.push(soff);
    log.parent_offs.push(poff);
    log.parent_lens.push(parent_id.len);
    log.name_offs.push(noff);
    log.name_lens.push(name.len);
    log.start_ns.push(start_ns);
    log.end_ns.push(end_ns);
    log.statuses.push(status);
    return true;
}

fn span_count(log: const SpanLog&) -> i64 {
    return log.statuses.len;
}

fn append_u64_dec(v: i64, out: u8[>..]&) {
    var n = v;
    if n == 0 { out.push('0'); return; }
    var tmp: u8[24] = [0; 24];
    var k:   i64    = 0;
    while n > 0 {
        tmp[k] = ('0' + (n % 10)) as! u8;
        n /= 10;
        k += 1;
    }
    while k > 0 { k -= 1; out.push(tmp[k]); }
}

fn append_json_str(src: const u8[:], out: u8[>..]&) {
    out.push('"');
    for c in src {
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else { out.push(c); }
    }
    out.push('"');
}

// Export recorded spans as an OpenTelemetry OTLP/JSON `resourceSpans` payload.
fn export_otlp_json(log: const SpanLog&, out: u8[>..]&) {
    out.append("{\"resourceSpans\":[{\"resource\":{\"attributes\":[{\"key\":\"service.name\",\"value\":{\"stringValue\":");
    append_json_str(log.service_name[..], out);
    out.append("}}]},\"scopeSpans\":[{\"spans\":[");
    for i in log.statuses.len {
        if i > 0 { out.push(','); }
        let to = log.trace_offs[i];
        let so = log.span_offs[i];
        let no = log.name_offs[i];
        out.append("{\"traceId\":\"");
        out.append(log.str_pool[to..to + 32]);
        out.append("\",\"spanId\":\"");
        out.append(log.str_pool[so..so + 16]);
        if log.parent_lens[i] == 16 {
            let po = log.parent_offs[i];
            out.append("\",\"parentSpanId\":\"");
            out.append(log.str_pool[po..po + 16]);
        }
        out.append("\",\"name\":");
        append_json_str(log.str_pool[no..no + log.name_lens[i]], out);
        out.append(",\"startTimeUnixNano\":\"");
        append_u64_dec(log.start_ns[i], out);
        out.append("\",\"endTimeUnixNano\":\"");
        append_u64_dec(log.end_ns[i], out);
        out.append("\",\"status\":{\"code\":");
        append_u64_dec(log.statuses[i], out);
        out.append("}}");
    }
    out.append("]}]}]}");
}
