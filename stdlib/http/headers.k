// The K standard library: `http.headers`: RFC 9110 / RFC 7617 / RFC 6750 HTTP
// header codecs (Basic/Bearer auth, Byte Range / Content-Range, Accept-Encoding).

namespace http_headers;

import std;
import base64;

fn to_lower(c: u8) -> u8
    ensures ascii_lower: (c >= 'A' && c <= 'Z' && result == c + 32) || ((c < 'A' || c > 'Z') && result == c)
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

// RFC 7617: Format an HTTP Basic Authorization header value (`"Basic <base64>"`).
fn format_basic_auth(user: const u8[:], pass: const u8[:], out: u8[>..]&) {
    var raw: u8[>..] = [];
    if user.len > 0 { raw.append(user); }
    raw.push(':');
    if pass.len > 0 { raw.append(pass); }
    out.append("Basic ");
    base64::encode(out, raw[..]);
}

// RFC 7617: Parse an HTTP Basic Authorization header into `user_out` and `pass_out`.
fn parse_basic_auth(header: const u8[:], user_out: u8[>..]&, pass_out: u8[>..]&) -> bool {
    let h = trim_ws(header);
    if h.len < 7 || !eq_ci(h[0..6], "basic ") { return false; }
    let b64 = trim_ws(h[6..]);
    var decoded: u8[>..] = [];
    if !base64::decode_strict(decoded, b64) { return false; }
    var colon: i64 = -1;
    for i in decoded.len {
        if decoded[i] == ':' {
            colon = i;
            break;
        }
    }
    if colon < 0 { return false; }
    if colon > 0 { user_out.append(decoded[0..colon]); }
    if colon + 1 < decoded.len { pass_out.append(decoded[colon + 1..]); }
    return true;
}

// RFC 6750: Extract a non-empty Bearer token from an Authorization header.
fn parse_bearer_token(header: const u8[:]) -> const u8[:], bool {
    let h = trim_ws(header);
    if h.len < 8 || !eq_ci(h[0..7], "bearer ") { return "", false; }
    let tok = trim_ws(h[7..]);
    if tok.len == 0 { return "", false; }
    for i in tok.len {
        if tok[i] == ' ' || tok[i] == '\t' { return "", false; }
    }
    return tok, true;
}

fn parse_u64_dec(s: const u8[:], out: i64&) -> bool {
    if s.len == 0 { return false; }
    var acc: i64 = 0;
    for i in s.len {
        let c = s[i];
        if c < '0' || c > '9' { return false; }
        let d: i64 = c - '0';
        if acc > (0x7fffffffffffffff - d) / 10 { return false; }
        acc = acc * 10 + d;
    }
    out = acc;
    return true;
}

// RFC 9110 §14.1.2: Parse a single HTTP byte range (`bytes=start-end`, `bytes=start-`,
// or `bytes=-suffix`) and resolve inclusive bounds `[start_out, end_out]` against `total_len > 0`.
fn parse_range(header: const u8[:], total_len: i64, start_out: i64&, end_out: i64&) -> bool {
    if total_len <= 0 { return false; }
    let h = trim_ws(header);
    if h.len < 8 || !eq_ci(h[0..6], "bytes=") { return false; }
    let spec = trim_ws(h[6..]);
    var dash: i64 = -1;
    for i in spec.len {
        if spec[i] == ',' { return false; }
        if spec[i] == '-' && dash < 0 { dash = i; }
    }
    if dash < 0 { return false; }
    let left = spec[0..dash];
    let right = spec[dash + 1..];

    if left.len == 0 {
        var suffix: i64 = 0;
        if !parse_u64_dec(right, suffix) || suffix <= 0 { return false; }
        start_out = if suffix >= total_len { 0 } else { total_len - suffix };
        end_out = total_len - 1;
        return true;
    }

    var start: i64 = 0;
    if !parse_u64_dec(left, start) || start >= total_len { return false; }
    if right.len == 0 {
        start_out = start;
        end_out = total_len - 1;
        return true;
    }
    var end: i64 = 0;
    if !parse_u64_dec(right, end) || end < start { return false; }
    start_out = start;
    end_out = if end >= total_len { total_len - 1 } else { end };
    return true;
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

// RFC 9110 §14.4: Format `"bytes <start>-<end>/<total>"` into `out`.
fn format_content_range(start: i64, end: i64, total: i64, out: u8[>..]&) -> bool {
    if start < 0 || end < start || total <= end { return false; }
    out.append("bytes ");
    append_i64_dec(start, out);
    out.push('-');
    append_i64_dec(end, out);
    out.push('/');
    append_i64_dec(total, out);
    return true;
}

// Parse q-value parameter (`;q=0.8`) into permille [0..1000]. Returns 1000 if no `q=` present,
// or -1 if malformed.
fn parse_q_value(params: const u8[:]) -> i32 {
    var pos: i64 = 0;
    while pos < params.len {
        var next = pos;
        while next < params.len && params[next] != ';' { next += 1; }
        let part = trim_ws(params[pos..next]);
        if part.len >= 2 && (part[0] == 'q' || part[0] == 'Q') && part[1] == '=' {
            let qv = trim_ws(part[2..]);
            if qv.len == 0 { return -1; }
            if qv[0] == '1' {
                if qv.len == 1 { return 1000; }
                if qv[1] != '.' { return -1; }
                var j: i64 = 2;
                while j < qv.len {
                    if qv[j] != '0' { return -1; }
                    j += 1;
                }
                return 1000;
            }
            if qv[0] == '0' {
                if qv.len == 1 { return 0; }
                if qv[1] != '.' || qv.len > 5 { return -1; }
                var val:   i32 = 0;
                var scale: i32 = 100;
                var j:     i64 = 2;
                while j < qv.len {
                    if qv[j] < '0' || qv[j] > '9' { return -1; }
                    val += (qv[j] - '0') * scale;
                    scale /= 10;
                    j += 1;
                }
                return val;
            }
            return -1;
        }
        pos = next + 1;
    }
    return 1000;
}

// RFC 9110 §12.5.3: Return true if `Accept-Encoding` header accepts `enc` with q > 0
// (explicit encoding entry overrides wildcard `*`).
fn accepts_encoding(header: const u8[:], enc: const u8[:]) -> bool {
    if enc.len == 0 { return false; }
    var exact_q: i32 = -1;
    var star_q:  i32 = -1;
    var pos:     i64 = 0;
    while pos < header.len {
        var comma = pos;
        while comma < header.len && header[comma] != ',' { comma += 1; }
        let item = trim_ws(header[pos..comma]);
        if item.len > 0 {
            var semi: i64 = -1;
            for i in item.len {
                if item[i] == ';' {
                    semi = i;
                    break;
                }
            }
            let name = trim_ws(if semi >= 0 { item[0..semi] } else { item });
            let q = if semi >= 0 { parse_q_value(item[semi + 1..]) } else { 1000 };
            if q >= 0 {
                if eq_ci(name, enc) {
                    exact_q = q;
                } else if name.len == 1 && name[0] == '*' {
                    star_q = q;
                }
            }
        }
        pos = comma + 1;
    }
    if exact_q >= 0 { return exact_q > 0; }
    return star_q > 0;
}
