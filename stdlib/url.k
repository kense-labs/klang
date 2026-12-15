// The K standard library: `url`: RFC 3986 URL parser, serializer, relative
// reference resolver (§5.2), percent-encoding, and query-string codec.

namespace url;

import std;

root struct Url {
    scheme:   u8[>..] = [],
    userinfo: u8[>..] = [],
    host:     u8[>..] = [],
    port:     i32     = 0,
    has_port: bool    = false,
    path:     u8[>..] = [],
    query:    u8[>..] = [],
    fragment: u8[>..] = [],
}

fn reset(u: Url&) {
    u.scheme.clear();
    u.userinfo.clear();
    u.host.clear();
    u.port = 0;
    u.has_port = false;
    u.path.clear();
    u.query.clear();
    u.fragment.clear();
}

fn is_unreserved(c: u8) -> bool {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_' || c == '~';
}

fn hex_upper(v: u8) -> u8 {
    return if v < 10 { '0' + v } else { 'A' + (v - 10) };
}

fn hex_val(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as i32; }
    if c >= 'a' && c <= 'f' { return (c - 'a' + 10) as i32; }
    if c >= 'A' && c <= 'F' { return (c - 'A' + 10) as i32; }
    return -1;
}

// RFC 3986 §2.1 percent-encoding (preserves unreserved characters A-Za-z0-9-._~).
fn percent_encode(src: const u8[:], out: u8[>..]&) {
    for i in src.len {
        let c = src[i];
        if is_unreserved(c) {
            out.push(c);
        } else {
            out.push('%');
            out.push(hex_upper((c >> 4) & 0x0f));
            out.push(hex_upper(c & 0x0f));
        }
    }
}

// application/x-www-form-urlencoded encoding (space -> '+').
fn percent_encode_query(src: const u8[:], out: u8[>..]&) {
    for i in src.len {
        let c = src[i];
        if c == ' ' {
            out.push('+');
        } else if is_unreserved(c) {
            out.push(c);
        } else {
            out.push('%');
            out.push(hex_upper((c >> 4) & 0x0f));
            out.push(hex_upper(c & 0x0f));
        }
    }
}

fn decode_impl(src: const u8[:], out: u8[>..]&, plus_as_space: bool) -> bool {
    let start = out.len;
    var i: i64 = 0;
    while i < src.len {
        let c = src[i];
        if c == '%' {
            if i + 2 >= src.len { out.resize(start); return false; }
            let hi = hex_val(src[i + 1]);
            let lo = hex_val(src[i + 2]);
            if hi < 0 || lo < 0 { out.resize(start); return false; }
            out.push(((hi << 4) | lo) as! u8);
            i += 3;
        } else if plus_as_space && c == '+' {
            out.push(' ');
            i += 1;
        } else {
            out.push(c);
            i += 1;
        }
    }
    return true;
}

// Strict percent-decoding (rejects truncated `%` or non-hex escapes; rolls back `out` on error).
fn percent_decode(src: const u8[:], out: u8[>..]&) -> bool {
    return decode_impl(src, out, false);
}

// Strict form-query percent-decoding (`+` -> space).
fn percent_decode_query(src: const u8[:], out: u8[>..]&) -> bool {
    return decode_impl(src, out, true);
}

fn is_scheme_char(c: u8, first: bool) -> bool {
    if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') { return true; }
    if first { return false; }
    return (c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.';
}

// Parse an RFC 3986 URL (supports absolute and relative references, IPv6 `[::1]`,
// userinfo, port, path, query, fragment; rejects ASCII control chars & whitespace).
fn parse(raw: const u8[:], out: Url&) -> bool {
    reset(out);
    if raw.len == 0 { return false; }
    for i in raw.len {
        if raw[i] <= 0x20 || raw[i] == 0x7f { return false; }
    }
    var rest = raw;

    // 1. Fragment (`#...`)
    var hash_pos: i64 = -1;
    for i in rest.len {
        if rest[i] == '#' { hash_pos = i; break; }
    }
    if hash_pos >= 0 {
        out.fragment.append(rest[hash_pos + 1..]);
        rest = rest[..hash_pos];
    }

    // 2. Query (`?...`)
    var q_pos: i64 = -1;
    for i in rest.len {
        if rest[i] == '?' { q_pos = i; break; }
    }
    if q_pos >= 0 {
        out.query.append(rest[q_pos + 1..]);
        rest = rest[..q_pos];
    }

    // 3. Scheme (`scheme:...`)
    var colon_pos: i64 = -1;
    for i in rest.len {
        let c = rest[i];
        if c == ':' { colon_pos = i; break; }
        if !is_scheme_char(c, i == 0) { break; }
    }
    if colon_pos > 0 {
        for i in colon_pos {
            let c = rest[i];
            out.scheme.push(if c >= 'A' && c <= 'Z' { c + 32 } else { c });
        }
        rest = rest[colon_pos + 1..];
    }

    // 4. Authority (`//...`)
    if rest.len >= 2 && rest[0] == '/' && rest[1] == '/' {
        rest = rest[2..];
        var slash_pos = rest.len;
        for i in rest.len {
            if rest[i] == '/' { slash_pos = i; break; }
        }
        let auth = rest[..slash_pos];
        rest = rest[slash_pos..];

        // Optional userinfo (`user:pass@host`)
        var at_pos: i64 = -1;
        for i in auth.len {
            if auth[i] == '@' { at_pos = i; }
        }
        let hostport = if at_pos >= 0 {
            out.userinfo.append(auth[..at_pos]);
            auth[at_pos + 1..]
        } else {
            auth
        };
        if hostport.len == 0 { return false; }

        if hostport[0] == '[' {
            // IPv6 literal `[addr]` with optional `:port`
            var close_b: i64 = -1;
            for i in 1..hostport.len {
                if hostport[i] == ']' { close_b = i; break; }
            }
            if close_b <= 1 { return false; }
            out.host.append(hostport[1..close_b]);
            if close_b + 1 < hostport.len {
                if hostport[close_b + 1] != ':' { return false; }
                let ps = hostport[close_b + 2..];
                if ps.len == 0 { return false; }
                var pval: i64 = 0;
                for i in ps.len {
                    if ps[i] < '0' || ps[i] > '9' { return false; }
                    pval = pval * 10 + (ps[i] - '0');
                    if pval > 65535 { return false; }
                }
                out.port = pval as! i32;
                out.has_port = true;
            }
        } else {
            var pcolon: i64 = -1;
            for i in hostport.len {
                if hostport[i] == ':' { pcolon = i; }
            }
            let hslice = if pcolon >= 0 { hostport[..pcolon] } else { hostport };
            if hslice.len == 0 { return false; }
            for i in hslice.len {
                let c = hslice[i];
                out.host.push(if c >= 'A' && c <= 'Z' { c + 32 } else { c });
            }
            if pcolon >= 0 {
                let ps = hostport[pcolon + 1..];
                if ps.len == 0 { return false; }
                var pval: i64 = 0;
                for i in ps.len {
                    if ps[i] < '0' || ps[i] > '9' { return false; }
                    pval = pval * 10 + (ps[i] - '0');
                    if pval > 65535 { return false; }
                }
                out.port = pval as! i32;
                out.has_port = true;
            }
        }
    }

    // 5. Path
    out.path.append(rest);
    return true;
}

// Serialize `u` back to RFC 3986 string form into `out`.
fn format(u: Url&, out: u8[>..]&) {
    if u.scheme.len > 0 {
        out.append(u.scheme[..]);
        out.push(':');
    }
    if u.host.len > 0 {
        out.append("//");
        if u.userinfo.len > 0 {
            out.append(u.userinfo[..]);
            out.push('@');
        }
        var is_v6 = false;
        for i in u.host.len { if u.host[i] == ':' { is_v6 = true; break; } }
        if is_v6 {
            out.push('[');
            out.append(u.host[..]);
            out.push(']');
        } else {
            out.append(u.host[..]);
        }
        if u.has_port {
            out.push(':');
            format(out, u.port);
        }
    }
    out.append(u.path[..]);
    if u.query.len > 0 {
        out.push('?');
        out.append(u.query[..]);
    }
    if u.fragment.len > 0 {
        out.push('#');
        out.append(u.fragment[..]);
    }
}

// RFC 3986 §5.2.4 remove_dot_segments.
fn remove_dot_segments(p: const u8[:], out: u8[>..]&) {
    var seg_starts: i64[>..] = [];
    var seg_lens:   i64[>..] = [];
    let leading_slash = p.len > 0 && p[0] == '/';
    let trailing_slash = p.len > 0 && (p[p.len - 1] == '/' ||
        (p.len >= 2 && p[p.len - 2] == '/' && p[p.len - 1] == '.') ||
        (p.len >= 3 && p[p.len - 3] == '/' && p[p.len - 2] == '.' && p[p.len - 1] == '.'));
    var i: i64 = 0;
    while i < p.len {
        while i < p.len && p[i] == '/' { i += 1; }
        let s = i;
        while i < p.len && p[i] != '/' { i += 1; }
        if i == s { break; }
        let seg = p[s..i];
        if seg == "." { continue; }
        if seg == ".." {
            if seg_starts.len > 0 {
                seg_starts.pop();
                seg_lens.pop();
            }
            continue;
        }
        seg_starts.push(s);
        seg_lens.push(i - s);
    }
    if leading_slash { out.push('/'); }
    for k in seg_starts.len {
        if k > 0 { out.push('/'); }
        let s = seg_starts[k];
        out.append(p[s..s + seg_lens[k]]);
    }
    if trailing_slash && (out.len == 0 || out[out.len - 1] != '/') {
        out.push('/');
    }
}

// Resolve a relative (or absolute) reference `ref_url` against `base_url` per RFC 3986 §5.2.
fn resolve(base_url: const u8[:], ref_url: const u8[:], out: u8[>..]&) -> bool {
    var b = Url { .. };
    var r = Url { .. };
    if !parse(base_url, b) || !parse(ref_url, r) { return false; }
    var t = Url { .. };
    if r.scheme.len > 0 {
        t.scheme.append(r.scheme[..]);
        t.userinfo.append(r.userinfo[..]);
        t.host.append(r.host[..]);
        t.port = r.port;
        t.has_port = r.has_port;
        remove_dot_segments(r.path[..], t.path);
        t.query.append(r.query[..]);
    } else {
        t.scheme.append(b.scheme[..]);
        if r.host.len > 0 {
            t.userinfo.append(r.userinfo[..]);
            t.host.append(r.host[..]);
            t.port = r.port;
            t.has_port = r.has_port;
            remove_dot_segments(r.path[..], t.path);
            t.query.append(r.query[..]);
        } else {
            t.userinfo.append(b.userinfo[..]);
            t.host.append(b.host[..]);
            t.port = b.port;
            t.has_port = b.has_port;
            if r.path.len == 0 {
                t.path.append(b.path[..]);
                if r.query.len > 0 {
                    t.query.append(r.query[..]);
                } else {
                    t.query.append(b.query[..]);
                }
            } else {
                if r.path[0] == '/' {
                    remove_dot_segments(r.path[..], t.path);
                } else {
                    var merged: u8[>..] = [];
                    if b.host.len > 0 && b.path.len == 0 {
                        merged.push('/');
                        merged.append(r.path[..]);
                    } else {
                        var last_slash: i64 = -1;
                        for i in b.path.len { if b.path[i] == '/' { last_slash = i; } }
                        if last_slash >= 0 { merged.append(b.path[..last_slash + 1]); }
                        merged.append(r.path[..]);
                    }
                    remove_dot_segments(merged[..], t.path);
                }
                t.query.append(r.query[..]);
            }
        }
    }
    t.fragment.append(r.fragment[..]);
    format(t, out);
    return true;
}

// Append a percent-encoded `key=val` pair to a query string builder (adds '&' if non-empty).
fn query_append(out: u8[>..]&, key: const u8[:], val: const u8[:]) {
    if out.len > 0 && out[out.len - 1] != '&' && out[out.len - 1] != '?' {
        out.push('&');
    }
    percent_encode_query(key, out);
    out.push('=');
    percent_encode_query(val, out);
}

// Look up the first decoded value for `key` in a query string (`a=1&b=hello+world`).
// Appends the decoded value to `out` and returns true if found.
fn query_get(query: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    var pos:  i64     = 0;
    var kbuf: u8[>..] = [];
    while pos < query.len {
        var end = pos;
        while end < query.len && query[end] != '&' { end += 1; }
        let pair = query[pos..end];
        var eq_pos: i64 = -1;
        for i in pair.len { if pair[i] == '=' { eq_pos = i; break; } }
        let raw_k = if eq_pos >= 0 { pair[..eq_pos] } else { pair };
        kbuf.clear();
        if percent_decode_query(raw_k, kbuf) && kbuf[..] == key {
            if eq_pos >= 0 {
                return percent_decode_query(pair[eq_pos + 1..], out);
            }
            return true;
        }
        pos = end + 1;
    }
    return false;
}
