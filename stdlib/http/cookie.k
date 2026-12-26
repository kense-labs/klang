// Pure-K RFC 6265 HTTP Cookie (`Cookie` & `Set-Cookie`) parser and hardened formatter.
// Rejects control characters, CR/LF, and unsafe delimiters to prevent header injection.
namespace cookie;

import std;

const SAME_SITE_UNSET:  i32 = 0;
const SAME_SITE_LAX:    i32 = 1;
const SAME_SITE_STRICT: i32 = 2;
const SAME_SITE_NONE:   i32 = 3;

root struct SetCookie {
    name:      u8[>..],
    value:     u8[>..],
    path:      u8[>..],
    domain:    u8[>..],
    max_age:   i64  = -1,
    http_only: bool = true,
    secure:    bool = true,
    same_site: i32  = SAME_SITE_LAX,
}

fn is_token_char(c: u8) -> bool {
    if c <= 32 || c >= 127 { return false; }
    if c == '(' || c == ')' || c == '<' || c == '>' || c == '@' ||
       c == ',' || c == ';' || c == ':' || c == '\\' || c == '"' ||
       c == '/' || c == '[' || c == ']' || c == '?' || c == '=' ||
       c == '{' || c == '}' {
        return false;
    }
    return true;
}

fn is_cookie_octet(c: u8) -> bool {
    if c <= 32 || c >= 127 { return false; }
    if c == '"' || c == ',' || c == ';' || c == '\\' { return false; }
    return true;
}

fn is_attr_safe(s: const u8[:]) -> bool {
    for i in s.len {
        let c = s[i];
        if c < 32 || c >= 127 || c == ';' { return false; }
    }
    return true;
}

fn valid_name(name: const u8[:]) -> bool {
    if name.len == 0 { return false; }
    for i in name.len { if !is_token_char(name[i]) { return false; } }
    return true;
}

fn valid_value(val: const u8[:]) -> bool {
    for i in val.len { if !is_cookie_octet(val[i]) { return false; } }
    return true;
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn trim_ows(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

// Look up a cookie by `name` in an HTTP `Cookie:` request header (`a=1; b="2"`).
// Writes the value to `val_out` and returns true if found.
fn get_request_cookie(header: const u8[:], name: const u8[:], val_out: u8[>..]&) -> bool {
    if name.len == 0 { return false; }
    var i: i64 = 0;
    while i < header.len {
        var end = i;
        while end < header.len && header[end] != ';' { end += 1; }
        let pair = trim_ows(header[i..end]);
        var eq: i64 = -1;
        for k in pair.len { if pair[k] == '=' { eq = k; break; } }
        if eq > 0 {
            let k = trim_ows(pair[..eq]);
            if bytes_eq(k, name) {
                var v = trim_ows(pair[eq + 1..]);
                if v.len >= 2 && v[0] == '"' && v[v.len - 1] == '"' {
                    v = v[1..v.len - 1];
                }
                var tmp: u8[>..] = [];
                tmp.append(v);
                val_out.clear();
                val_out.append(tmp[..]);
                return true;
            }
        }
        i = if end < header.len { end + 1 } else { end };
    }
    return false;
}

// Format a hardened `Set-Cookie` header value into `out`.
// Returns false without modifying `out` if name, value, path, or domain contains invalid/injectable bytes.
fn format_set_cookie(c: const SetCookie&, out: u8[>..]&) -> bool {
    if !valid_name(c.name[..]) || !valid_value(c.value[..]) { return false; }
    if !is_attr_safe(c.path[..]) || !is_attr_safe(c.domain[..]) { return false; }
    out.append(c.name[..]);
    out.push('=');
    out.append(c.value[..]);
    if c.path.len > 0 {
        out.append("; Path=");
        out.append(c.path[..]);
    }
    if c.domain.len > 0 {
        out.append("; Domain=");
        out.append(c.domain[..]);
    }
    if c.max_age >= 0 {
        out.append("; Max-Age=");
        format(out, c.max_age);
    }
    if c.http_only { out.append("; HttpOnly"); }
    if c.secure { out.append("; Secure"); }
    if c.same_site == SAME_SITE_LAX { out.append("; SameSite=Lax"); }
    else if c.same_site == SAME_SITE_STRICT { out.append("; SameSite=Strict"); }
    else if c.same_site == SAME_SITE_NONE { out.append("; SameSite=None"); }
    return true;
}
