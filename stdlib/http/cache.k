// The K standard library: `http.cache` — pure-K RFC 9110 ETag / If-Match / If-None-Match
// conditional request evaluation and RFC 9111 Cache-Control parser, fluent builder & freshness model.

namespace http_cache;

import std;

fn to_lower(c: u8) -> u8
    ensures ascii_lower: !(c >= 65 && c <= 90) || result == c + 32
    ensures non_upper_id: (c >= 65 && c <= 90) || result == c
{
    return if c >= 'A' && c <= 'Z' { c - 'A' + 'a' } else { c };
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if to_lower(a[i]) != to_lower(b[i]) { return false; }
    }
    return true;
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

fn parse_delta_sec(s: const u8[:], out: i64&) -> bool {
    if s.len == 0 || s.len > 19 { return false; }
    var acc: i64 = 0;
    for c in s {
        if c < '0' || c > '9' { return false; }
        let d: i64 = c - '0';
        if acc > (0x7fffffffffffffff - d) / 10 { return false; }
        acc = acc * 10 + d;
    }
    out = acc;
    return true;
}

// ---------------------------------------------------------------------------
// RFC 9110 §8.8.3 ETag & §13.1 Preconditions
// ---------------------------------------------------------------------------

root struct ETag {
    tag:  u8[>..] = [],
    weak: bool    = false,
}

// Parse one RFC 9110 entity-tag: `"opaque-tag"` or `W/"opaque-tag"`.
// Per §8.8.3, weak prefix `W/` is strictly case-sensitive; opaque-tag allows 0x21 and 0x23..0x7e.
fn parse_etag(raw: const u8[:], out: ETag&) -> bool {
    out.tag.clear();
    out.weak = false;
    let t = trim_ws(raw);
    var pos: i64 = 0;
    if t.len >= 2 && t[0] == 'W' && t[1] == '/' {
        out.weak = true;
        pos = 2;
    }
    if pos + 2 > t.len || t[pos] != '"' || t[t.len - 1] != '"' { return false; }
    let inner = t[pos + 1..t.len - 1];
    for c in inner {
        if c != 0x21 && (c < 0x23 || c > 0x7e) { return false; }
    }
    out.tag.append(inner);
    return true;
}

fn format_etag(e: ETag&, out: u8[>..]&) {
    if e.weak { out.append("W/"); }
    out.push('"');
    out.append(e.tag[..]);
    out.push('"');
}

// RFC 9110 §8.8.3.2 Strong comparison: both tags must be strong and byte-equal.
fn strong_match(a: ETag&, b: ETag&) -> bool {
    return !a.weak && !b.weak && a.tag[..] == b.tag[..];
}

// RFC 9110 §8.8.3.2 Weak comparison: opaque-tags are byte-equal regardless of weakness.
fn weak_match(a: ETag&, b: ETag&) -> bool {
    return a.tag[..] == b.tag[..];
}

fn eval_etag_list(header: const u8[:], current: ETag&, require_strong: bool) -> bool {
    let h = trim_ws(header);
    if h.len == 0 { return false; }
    if h == "*" { return true; }
    var pos: i64 = 0;
    while pos < h.len {
        // Scan one entity-tag item, skipping commas inside quotes.
        var in_q = false;
        var end = pos;
        while end < h.len {
            if h[end] == '"' { in_q = !in_q; }
            else if h[end] == ',' && !in_q { break; }
            end += 1;
        }
        var cand = ETag { .. };
        if parse_etag(h[pos..end], cand) {
            if require_strong {
                if strong_match(cand, current) { return true; }
            } else {
                if weak_match(cand, current) { return true; }
            }
        }
        pos = if end < h.len { end + 1 } else { h.len };
    }
    return false;
}

// RFC 9110 §13.1.1 If-Match (strong comparison — safe for PUT/PATCH optimistic locking).
fn match_if_match(header: const u8[:], current: ETag&) -> bool {
    return eval_etag_list(header, current, true);
}

// RFC 9110 §13.1.2 If-None-Match (weak comparison — safe for GET/HEAD 304 Not Modified).
fn match_if_none_match(header: const u8[:], current: ETag&) -> bool {
    return eval_etag_list(header, current, false);
}

// ---------------------------------------------------------------------------
// RFC 9111 Cache-Control Codec, Fluent Builder & Freshness Lifetime
// ---------------------------------------------------------------------------

struct CacheControl {
    has_max_age:            bool = false,
    max_age:                i64  = 0,
    has_s_maxage:           bool = false,
    s_maxage:               i64  = 0,
    has_swr:                bool = false,
    stale_while_revalidate: i64  = 0,
    no_cache:               bool = false,
    no_store:               bool = false,
    is_private:             bool = false,
    is_public:              bool = false,
    must_revalidate:        bool = false,
    immutable:              bool = false,
}

fn parse_cache_control(header: const u8[:], out: CacheControl&) -> bool {
    out = CacheControl { .. };
    var pos: i64 = 0;
    var seen_any = false;
    while pos < header.len {
        var in_q = false;
        var end = pos;
        while end < header.len {
            if header[end] == '"' { in_q = !in_q; }
            else if header[end] == ',' && !in_q { break; }
            end += 1;
        }
        let item = trim_ws(header[pos..end]);
        pos = if end < header.len { end + 1 } else { header.len };
        if item.len == 0 { continue; }
        seen_any = true;

        let eq = find(item, "=");
        let key = if eq < 0 { item } else { trim_ws(item[0..eq]) };
        var val: const u8[:] = if eq < 0 { "" } else { trim_ws(item[eq + 1..]) };
        if val.len >= 2 && val[0] == '"' && val[val.len - 1] == '"' {
            val = val[1..val.len - 1];
        }

        if eq_ci(key, "no-store") { out.no_store = true; }
        else if eq_ci(key, "no-cache") { out.no_cache = true; }
        else if eq_ci(key, "private") { out.is_private = true; }
        else if eq_ci(key, "public") { out.is_public = true; }
        else if eq_ci(key, "must-revalidate") { out.must_revalidate = true; }
        else if eq_ci(key, "immutable") { out.immutable = true; }
        else if eq_ci(key, "max-age") {
            var n: i64 = 0;
            if !parse_delta_sec(val, n) { return false; }
            out.has_max_age = true;
            out.max_age = n;
        } else if eq_ci(key, "s-maxage") {
            var n: i64 = 0;
            if !parse_delta_sec(val, n) { return false; }
            out.has_s_maxage = true;
            out.s_maxage = n;
        } else if eq_ci(key, "stale-while-revalidate") {
            var n: i64 = 0;
            if !parse_delta_sec(val, n) { return false; }
            out.has_swr = true;
            out.stale_while_revalidate = n;
        }
    }
    return seen_any;
}

// Fluent UFCS builder methods on CacheControl&.
fn set_public(cc: CacheControl&) -> CacheControl& {
    cc.is_public = true;
    cc.is_private = false;
    return cc;
}

fn set_private(cc: CacheControl&) -> CacheControl& {
    cc.is_private = true;
    cc.is_public = false;
    return cc;
}

fn set_no_store(cc: CacheControl&) -> CacheControl& {
    cc.no_store = true;
    return cc;
}

fn set_no_cache(cc: CacheControl&) -> CacheControl& {
    cc.no_cache = true;
    return cc;
}

fn set_must_revalidate(cc: CacheControl&) -> CacheControl& {
    cc.must_revalidate = true;
    return cc;
}

fn set_immutable(cc: CacheControl&) -> CacheControl& {
    cc.immutable = true;
    return cc;
}

fn set_max_age(cc: CacheControl&, sec: i64) -> CacheControl& {
    if sec >= 0 {
        cc.has_max_age = true;
        cc.max_age = sec;
    }
    return cc;
}

fn set_s_maxage(cc: CacheControl&, sec: i64) -> CacheControl& {
    if sec >= 0 {
        cc.has_s_maxage = true;
        cc.s_maxage = sec;
    }
    return cc;
}

fn set_swr(cc: CacheControl&, sec: i64) -> CacheControl& {
    if sec >= 0 {
        cc.has_swr = true;
        cc.stale_while_revalidate = sec;
    }
    return cc;
}

fn push_dir(out: u8[>..]&, first: bool&, text: const u8[:]) {
    if !first { out.append(", "); }
    first = false;
    out.append(text);
}

fn format_header(cc: const CacheControl&, out: u8[>..]&) {
    var first = true;
    if cc.no_store { push_dir(out, first, "no-store"); }
    if cc.no_cache { push_dir(out, first, "no-cache"); }
    if cc.is_private { push_dir(out, first, "private"); }
    if cc.is_public { push_dir(out, first, "public"); }
    if cc.has_max_age {
        if !first { out.append(", "); }
        first = false;
        format(out, "max-age=", cc.max_age);
    }
    if cc.has_s_maxage {
        if !first { out.append(", "); }
        first = false;
        format(out, "s-maxage=", cc.s_maxage);
    }
    if cc.has_swr {
        if !first { out.append(", "); }
        first = false;
        format(out, "stale-while-revalidate=", cc.stale_while_revalidate);
    }
    if cc.must_revalidate { push_dir(out, first, "must-revalidate"); }
    if cc.immutable { push_dir(out, first, "immutable"); }
}

fn freshness_sec(no_store: bool, no_cache: bool, is_private: bool, has_s_maxage: bool, s_maxage: i64, has_max_age: bool, max_age: i64, shared_cache: bool) -> i64
    requires max_age >= 0 && s_maxage >= 0
    ensures nonneg: result >= 0
    ensures no_store_zero: !(no_store || no_cache) || result == 0
    ensures private_shared_zero: !(shared_cache && is_private) || result == 0
{
    if no_store || no_cache { return 0; }
    if shared_cache {
        if is_private { return 0; }
        if has_s_maxage { return s_maxage; }
    }
    if has_max_age { return max_age; }
    return 0;
}

// RFC 9111 §4.2.1 freshness lifetime in seconds. Returns 0 when response must not be cached.
fn freshness_lifetime(cc: const CacheControl&, shared_cache: bool) -> i64 {
    return freshness_sec(cc.no_store, cc.no_cache, cc.is_private, cc.has_s_maxage, cc.s_maxage, cc.has_max_age, cc.max_age, shared_cache);
}
