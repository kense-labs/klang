// The K standard library: `http.cors` — pure-K Fetch-specification CORS
// policy validator, preflight/request evaluator, and HTTP response header formatter.
// Prevents wildcard `*` + credentials misconfigurations and origin-prefix spoofing.

namespace cors;

import std;

root struct CorsPolicy {
    allow_any_origin:  bool     = false,
    allow_credentials: bool     = false,
    has_err:           bool     = false,
    max_age_sec:       i64      = 0,
    pool:              u8[>..]  = [],
    origin_offs:       i64[>..] = [],
    origin_lens:       i64[>..] = [],
    method_offs:       i64[>..] = [],
    method_lens:       i64[>..] = [],
    header_offs:       i64[>..] = [],
    header_lens:       i64[>..] = [],
    expose_offs:       i64[>..] = [],
    expose_lens:       i64[>..] = [],
}

root struct CorsDecision {
    allowed:           bool    = false,
    is_preflight:      bool    = false,
    allow_credentials: bool    = false,
    vary_origin:       bool    = false,
    max_age_sec:       i64     = 0,
    allow_origin:      u8[>..] = [],
    allow_methods:     u8[>..] = [],
    allow_headers:     u8[>..] = [],
    expose_headers:    u8[>..] = [],
}

fn has_ctl(s: const u8[:]) -> bool {
    for i in s.len {
        if s[i] == '\r' || s[i] == '\n' || s[i] == 0 { return true; }
    }
    return false;
}

fn ascii_lo(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if ascii_lo(a[i]) != ascii_lo(b[i]) { return false; }
    }
    return true;
}

fn policy_init(p: CorsPolicy&, allow_any_origin: bool = false,
               allow_credentials: bool = false, max_age_sec: i64 = 0) {
    p.allow_any_origin = allow_any_origin;
    p.allow_credentials = allow_credentials;
    p.has_err = false;
    p.max_age_sec = max_age_sec;
    p.pool.clear();
    p.origin_offs.clear();
    p.origin_lens.clear();
    p.method_offs.clear();
    p.method_lens.clear();
    p.header_offs.clear();
    p.header_lens.clear();
    p.expose_offs.clear();
    p.expose_lens.clear();
}

fn push_item(pool: u8[>..]&, offs: i64[>..]&, lens: i64[>..]&, val: const u8[:]) -> bool {
    if val.len == 0 || has_ctl(val) { return false; }
    let off = pool.len;
    pool.append(val);
    offs.push(off);
    lens.push(val.len);
    return true;
}

fn add_origin(p: CorsPolicy&, origin: const u8[:]) -> bool {
    return push_item(p.pool, p.origin_offs, p.origin_lens, origin);
}

fn add_method(p: CorsPolicy&, method: const u8[:]) -> bool {
    return push_item(p.pool, p.method_offs, p.method_lens, method);
}

fn add_header(p: CorsPolicy&, hdr: const u8[:]) -> bool {
    return push_item(p.pool, p.header_offs, p.header_lens, hdr);
}

fn add_expose_header(p: CorsPolicy&, hdr: const u8[:]) -> bool {
    return push_item(p.pool, p.expose_offs, p.expose_lens, hdr);
}

// Validate policy safety: forbids wildcard origin `*` combined with `allow_credentials = true`
// and rejects policies whose fluent builder recorded an invalid entry (`has_err`).
fn policy_validate(p: CorsPolicy&) -> bool {
    if p.has_err { return false; }
    if p.allow_any_origin && p.allow_credentials { return false; }
    if p.max_age_sec < 0 { return false; }
    return true;
}

fn origin_allowed(p: CorsPolicy&, origin: const u8[:]) -> bool {
    for i in p.origin_offs.len {
        let off = p.origin_offs[i];
        if p.pool[off..off + p.origin_lens[i]] == origin { return true; }
    }
    return false;
}

fn method_allowed(p: CorsPolicy&, method: const u8[:]) -> bool {
    for i in p.method_offs.len {
        let off = p.method_offs[i];
        if p.pool[off..off + p.method_lens[i]] == method { return true; }
    }
    return false;
}

fn single_header_allowed(p: CorsPolicy&, hdr: const u8[:]) -> bool {
    for i in p.header_offs.len {
        let off = p.header_offs[i];
        if eq_ci(p.pool[off..off + p.header_lens[i]], hdr) { return true; }
    }
    return false;
}

fn all_req_headers_allowed(p: CorsPolicy&, req_headers: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < req_headers.len {
        while i < req_headers.len && (req_headers[i] == ' ' || req_headers[i] == '\t' || req_headers[i] == ',') {
            i += 1;
        }
        let start = i;
        while i < req_headers.len && req_headers[i] != ',' { i += 1; }
        var end = i;
        while end > start && (req_headers[end - 1] == ' ' || req_headers[end - 1] == '\t') {
            end -= 1;
        }
        if end > start && !single_header_allowed(p, req_headers[start..end]) { return false; }
    }
    return true;
}

fn join_items(pool: u8[>..]&, offs: i64[>..]&, lens: i64[>..]&, out: u8[>..]&) {
    out.clear();
    for i in offs.len {
        if i > 0 { out.append(", "); }
        let off = offs[i];
        out.append(pool[off..off + lens[i]]);
    }
}

fn decision_clear(d: CorsDecision&) {
    d.allowed = false;
    d.is_preflight = false;
    d.allow_credentials = false;
    d.vary_origin = false;
    d.max_age_sec = 0;
    d.allow_origin.clear();
    d.allow_methods.clear();
    d.allow_headers.clear();
    d.expose_headers.clear();
}

// Evaluate an incoming CORS request (simple or preflight) against `p`.
// Returns `true` iff the request passes policy checks; fills `out` with headers to emit.
fn evaluate(p: CorsPolicy&, origin: const u8[:], req_method: const u8[:],
            req_headers: const u8[:], is_preflight: bool, out: CorsDecision&) -> bool {
    decision_clear(out);
    if !policy_validate(p) || origin.len == 0 || has_ctl(origin) { return false; }

    var matched = false;
    if p.allow_any_origin {
        matched = true;
        out.allow_origin.append("*");
    } else if origin_allowed(p, origin) {
        matched = true;
        out.allow_origin.append(origin);
        out.vary_origin = true;
    }
    if !matched { return false; }

    if is_preflight {
        if req_method.len == 0 || !method_allowed(p, req_method) {
            decision_clear(out);
            return false;
        }
        if req_headers.len > 0 && !all_req_headers_allowed(p, req_headers) {
            decision_clear(out);
            return false;
        }
        out.is_preflight = true;
        join_items(p.pool, p.method_offs, p.method_lens, out.allow_methods);
        join_items(p.pool, p.header_offs, p.header_lens, out.allow_headers);
        out.max_age_sec = p.max_age_sec;
    } else {
        join_items(p.pool, p.expose_offs, p.expose_lens, out.expose_headers);
    }

    out.allow_credentials = p.allow_credentials;
    out.allowed = true;
    return true;
}

// Format `CorsDecision` as CRLF-delimited HTTP response headers appended to `out`.
fn format_headers(d: CorsDecision&, out: u8[>..]&) {
    if !d.allowed { return; }
    out.append("Access-Control-Allow-Origin: ");
    out.append(d.allow_origin[..]);
    out.append("\r\n");
    if d.vary_origin { out.append("Vary: Origin\r\n"); }
    if d.allow_credentials { out.append("Access-Control-Allow-Credentials: true\r\n"); }
    if d.is_preflight {
        if d.allow_methods.len > 0 {
            out.append("Access-Control-Allow-Methods: ");
            out.append(d.allow_methods[..]);
            out.append("\r\n");
        }
        if d.allow_headers.len > 0 {
            out.append("Access-Control-Allow-Headers: ");
            out.append(d.allow_headers[..]);
            out.append("\r\n");
        }
        if d.max_age_sec > 0 {
            out.append("Access-Control-Max-Age: ");
            format(out, d.max_age_sec);
            out.append("\r\n");
        }
    } else if d.expose_headers.len > 0 {
        out.append("Access-Control-Expose-Headers: ");
        out.append(d.expose_headers[..]);
        out.append("\r\n");
    }
}

// ============================================================================
// Fluent UFCS Builder API (sticky `has_err` prevents silently dropping errors)
// ============================================================================
fn reset(p: CorsPolicy&, allow_any_origin: bool = false,
         allow_credentials: bool = false, max_age_sec: i64 = 0) -> CorsPolicy& {
    policy_init(p, allow_any_origin, allow_credentials, max_age_sec);
    return p;
}

fn any_origin(p: CorsPolicy&, v: bool = true) -> CorsPolicy& {
    p.allow_any_origin = v;
    return p;
}

fn credentials(p: CorsPolicy&, v: bool = true) -> CorsPolicy& {
    p.allow_credentials = v;
    return p;
}

fn max_age(p: CorsPolicy&, sec: i64) -> CorsPolicy& {
    p.max_age_sec = sec;
    return p;
}

fn origin(p: CorsPolicy&, o: const u8[:]) -> CorsPolicy& {
    if !add_origin(p, o) { p.has_err = true; }
    return p;
}

fn method(p: CorsPolicy&, m: const u8[:]) -> CorsPolicy& {
    if !add_method(p, m) { p.has_err = true; }
    return p;
}

fn header(p: CorsPolicy&, h: const u8[:]) -> CorsPolicy& {
    if !add_header(p, h) { p.has_err = true; }
    return p;
}

fn expose(p: CorsPolicy&, h: const u8[:]) -> CorsPolicy& {
    if !add_expose_header(p, h) { p.has_err = true; }
    return p;
}

fn is_valid(p: CorsPolicy&) -> bool { return policy_validate(p); }

fn check(p: CorsPolicy&, o: const u8[:], req_method: const u8[:],
         req_headers: const u8[:], is_preflight: bool, out: CorsDecision&) -> bool {
    return evaluate(p, o, req_method, req_headers, is_preflight, out);
}

fn write_headers(d: CorsDecision&, out: u8[>..]&) { format_headers(d, out); }
