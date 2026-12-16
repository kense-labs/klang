// The K standard library: `encoding.html`: HTML5 entity escaping (OWASP XSS-safe)
// and unescaping (named, decimal `&#...;`, and hex `&#x...;` character references).

namespace html;

import std;
import text.unicode;

// Escape HTML-significant characters (`&`, `<`, `>`, `"`, `'`) into `out`.
fn escape(s: const u8[:], out: u8[>..]&) {
    for i in s.len {
        let c = s[i];
        if c == '&' {
            out.append("&amp;");
        } else if c == '<' {
            out.append("&lt;");
        } else if c == '>' {
            out.append("&gt;");
        } else if c == '"' {
            out.append("&quot;");
        } else if c == '\'' {
            out.append("&#39;");
        } else {
            out.push(c);
        }
    }
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn decode_named(name: const u8[:], cp_out: u32&) -> bool {
    if bytes_eq(name, "amp") { cp_out = '&';       return true; }
    if bytes_eq(name, "lt") { cp_out = '<';        return true; }
    if bytes_eq(name, "gt") { cp_out = '>';        return true; }
    if bytes_eq(name, "quot") { cp_out = '"';      return true; }
    if bytes_eq(name, "apos") { cp_out = '\'';     return true; }
    if bytes_eq(name, "nbsp") { cp_out = 0x00a0; return true; }
    if bytes_eq(name, "copy") { cp_out = 0x00a9; return true; }
    if bytes_eq(name, "reg") { cp_out = 0x00ae; return true; }
    if bytes_eq(name, "ndash") { cp_out = 0x2013; return true; }
    if bytes_eq(name, "mdash") { cp_out = 0x2014; return true; }
    if bytes_eq(name, "hellip") { cp_out = 0x2026; return true; }
    return false;
}

fn decode_numeric(body: const u8[:], cp_out: u32&) -> bool {
    if body.len < 2 || body[0] != '#' { return false; }
    var acc: u32 = 0;
    if body[1] == 'x' || body[1] == 'X' {
        if body.len < 3 { return false; }
        var i: i64 = 2;
        while i < body.len {
            let c = body[i];
            var d: u32 = 0;
            if c >= '0' && c <= '9' {
                d = c - '0';
            } else if c >= 'a' && c <= 'f' {
                d = 10 + (c - 'a');
            } else if c >= 'A' && c <= 'F' {
                d = 10 + (c - 'A');
            } else {
                return false;
            }
            if acc > 0x10ffff { return false; }
            acc = (acc << 4) | d;
            i += 1;
        }
    } else {
        var i: i64 = 1;
        while i < body.len {
            let c = body[i];
            if c < '0' || c > '9' { return false; }
            if acc > 0x10ffff { return false; }
            acc = acc * 10 + (c - '0');
            i += 1;
        }
    }
    if acc == 0 || !unicode::is_valid_scalar(acc) { return false; }
    cp_out = acc;
    return true;
}

// Unescape HTML named, decimal (`&#123;`), and hex (`&#x1F600;`) entities into UTF-8 in `out`.
// Unknown or malformed `&...` sequences are copied verbatim.
fn unescape(s: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < s.len {
        if s[i] == '&' {
            var semi: i64 = -1;
            var j = i + 1;
            let limit = if i + 12 < s.len { i + 12 } else { s.len };
            while j < limit {
                if s[j] == ';' {
                    semi = j;
                    break;
                }
                if s[j] == '&' { break; }
                j += 1;
            }
            if semi > i + 1 {
                let body = s[i + 1..semi];
                var cp: u32 = 0;
                let ok = if body[0] == '#' {
                    decode_numeric(body, cp)
                } else {
                    decode_named(body, cp)
                };
                if ok {
                    assert(unicode::encode_rune(cp, out));
                    i = semi + 1;
                    continue;
                }
            }
        }
        out.push(s[i]);
        i += 1;
    }
}
