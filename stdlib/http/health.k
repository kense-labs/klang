// The K standard library: `http.health` — pure-K Kubernetes / cloud-native
// liveness, readiness, and dependency health probe registry with JSON output
// and formally verified semilattice aggregation and HTTP status mapping.

namespace health;

import std;

const STATUS_UP:       i64 = 0;
const STATUS_DEGRADED: i64 = 1;
const STATUS_DOWN:     i64 = 2;

root struct Registry {
    name_pool:   u8[>..]  = [],
    name_offs:   i64[>..] = [],
    name_lens:   i64[>..] = [],
    detail_pool: u8[>..]  = [],
    detail_offs: i64[>..] = [],
    detail_lens: i64[>..] = [],
    statuses:    i64[>..] = [],
}

fn health_valid_status(s: i64) -> bool
    ensures valid: result == (STATUS_UP <= s && s <= STATUS_DOWN)
{
    return STATUS_UP <= s && s <= STATUS_DOWN;
}

// Worst-case join semilattice: UP < DEGRADED < DOWN.
fn health_aggregate(a: i64, b: i64) -> i64
    requires STATUS_UP <= a && a <= STATUS_DOWN
    requires STATUS_UP <= b && b <= STATUS_DOWN
    ensures worst: result >= a && result >= b && (result == a || result == b)
{
    if a >= b { return a; }
    return b;
}

fn health_http_code(status: i64, fail_on_degraded: bool) -> i32
    requires STATUS_UP <= status && status <= STATUS_DOWN
    ensures valid_code: result == 200 || result == 503
{
    if status == STATUS_DOWN { return 503; }
    if status == STATUS_DEGRADED && fail_on_degraded { return 503; }
    return 200;
}

fn status_label(s: i64) -> const u8[:] {
    if s == STATUS_UP { return "up"; }
    if s == STATUS_DEGRADED { return "degraded"; }
    return "down";
}

fn find_check(r: const Registry&, name: const u8[:]) -> i64 {
    for i in r.name_offs.len {
        let o = r.name_offs[i];
        if r.name_pool[o..o + r.name_lens[i]] == name { return i; }
    }
    return -1;
}

fn set_check(r: Registry&, name: const u8[:], status: i64, detail: const u8[:] = "") -> bool {
    if name.len == 0 || !health_valid_status(status) { return false; }
    let idx = find_check(r, name);
    if idx >= 0 {
        r.statuses[idx] = status;
        if detail.len <= r.detail_lens[idx] {
            let doff = r.detail_offs[idx];
            for j in detail.len { r.detail_pool[doff + j] = detail[j]; }
            r.detail_lens[idx] = detail.len;
            return true;
        }
        let doff = r.detail_pool.len;
        if detail.len > 0 { r.detail_pool.append(detail); }
        r.detail_offs[idx] = doff;
        r.detail_lens[idx] = detail.len;
        return true;
    }
    let doff = r.detail_pool.len;
    if detail.len > 0 { r.detail_pool.append(detail); }
    let noff = r.name_pool.len;
    r.name_pool.append(name);
    r.name_offs.push(noff);
    r.name_lens.push(name.len);
    r.detail_offs.push(doff);
    r.detail_lens.push(detail.len);
    r.statuses.push(status);
    return true;
}

fn check_count(r: const Registry&) -> i64 {
    return r.statuses.len;
}

fn overall_status(r: const Registry&) -> i64 {
    var acc = STATUS_UP;
    for i in r.statuses.len {
        let s = r.statuses[i];
        if health_valid_status(s) {
            acc = health_aggregate(acc, s);
        }
    }
    return acc;
}

fn http_status(r: const Registry&, fail_on_degraded: bool = false) -> i32 {
    return health_http_code(overall_status(r), fail_on_degraded);
}

fn append_json_escaped(src: const u8[:], out: u8[>..]&) {
    out.push('"');
    for c in src {
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else { out.push(c); }
    }
    out.push('"');
}

fn format_json(r: const Registry&, out: u8[>..]&) {
    let ov = overall_status(r);
    out.append("{\"status\":\"");
    out.append(status_label(ov));
    out.append("\",\"checks\":[");
    for i in r.statuses.len {
        if i > 0 { out.push(','); }
        out.append("{\"name\":");
        let no = r.name_offs[i];
        append_json_escaped(r.name_pool[no..no + r.name_lens[i]], out);
        out.append(",\"status\":\"");
        out.append(status_label(r.statuses[i]));
        out.append("\",\"detail\":");
        let doff = r.detail_offs[i];
        append_json_escaped(r.detail_pool[doff..doff + r.detail_lens[i]], out);
        out.push('}');
    }
    out.append("]}");
}
