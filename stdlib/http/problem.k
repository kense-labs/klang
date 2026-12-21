// The K standard library: `http.problem` — pure-K RFC 9457 Problem Details for
// HTTP APIs (`application/problem+json`) builder and JSON serializer with
// formally verified HTTP status-code invariants.

namespace problem;

import std;

root struct ProblemDetail {
    type_uri: u8[>..]  = [],
    title:    u8[>..]  = [],
    status:   i64      = 500,
    detail:   u8[>..]  = [],
    instance: u8[>..]  = [],
    ext_pool: u8[>..]  = [],
    ek_offs:  i64[>..] = [],
    ek_lens:  i64[>..] = [],
    ev_offs:  i64[>..] = [],
    ev_lens:  i64[>..] = [],
}

fn problem_valid_status(status: i64) -> bool
    ensures valid: result == (status >= 100 && status <= 599)
{
    return status >= 100 && status <= 599;
}

fn problem_is_error_status(status: i64) -> bool
    ensures valid: result == (status >= 400 && status <= 599)
{
    return status >= 400 && status <= 599;
}

fn problem_clamp_status(status: i64) -> i64
    ensures bounded: 100 <= result && result <= 599 && (!(status >= 100 && status <= 599) || result == status)
{
    if status < 100 { return 100; }
    if status > 599 { return 599; }
    return status;
}

fn content_type() -> const u8[:] {
    return "application/problem+json";
}

fn init(p: ProblemDetail&, type_uri: const u8[:], title: const u8[:], status: i64) {
    p.type_uri.clear();
    p.title.clear();
    p.detail.clear();
    p.instance.clear();
    p.ext_pool.clear();
    p.ek_offs.clear();
    p.ek_lens.clear();
    p.ev_offs.clear();
    p.ev_lens.clear();
    p.type_uri.append(if type_uri.len > 0 { type_uri } else { "about:blank" });
    p.title.append(title);
    p.status = problem_clamp_status(status);
}

fn set_detail(p: ProblemDetail&, detail: const u8[:]) {
    p.detail.clear();
    p.detail.append(detail);
}

fn set_instance(p: ProblemDetail&, instance: const u8[:]) {
    p.instance.clear();
    p.instance.append(instance);
}

fn add_ext(p: ProblemDetail&, key: const u8[:], val: const u8[:]) {
    let ko = p.ext_pool.len;
    p.ext_pool.append(key);
    let vo = p.ext_pool.len;
    p.ext_pool.append(val);
    p.ek_offs.push(ko);
    p.ek_lens.push(key.len);
    p.ev_offs.push(vo);
    p.ev_lens.push(val.len);
}

fn append_json_str(s: const u8[:], out: u8[>..]&) {
    out.push('"');
    for c in s {
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else { out.push(c); }
    }
    out.push('"');
}

fn to_json(p: const ProblemDetail&, out: u8[>..]&) {
    out.append("{\"type\":");
    append_json_str(p.type_uri[..], out);
    out.append(",\"title\":");
    append_json_str(p.title[..], out);
    out.append(",\"status\":");
    format(out, p.status);
    if p.detail.len > 0 {
        out.append(",\"detail\":");
        append_json_str(p.detail[..], out);
    }
    if p.instance.len > 0 {
        out.append(",\"instance\":");
        append_json_str(p.instance[..], out);
    }
    for i in p.ek_offs.len {
        out.push(',');
        let ko = p.ek_offs[i];
        let vo = p.ev_offs[i];
        append_json_str(p.ext_pool[ko..ko + p.ek_lens[i]], out);
        out.push(':');
        append_json_str(p.ext_pool[vo..vo + p.ev_lens[i]], out);
    }
    out.push('}');
}
