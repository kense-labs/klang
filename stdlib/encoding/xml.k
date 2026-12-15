// Pure-K W3C XML 1.0 streaming pull tokenizer, attribute iterator, and entity escaping/unescaping.
namespace xml;

import std;

const TOK_EOF:        i32 = 0;
const TOK_START_ELEM: i32 = 1;
const TOK_END_ELEM:   i32 = 2;
const TOK_SELF_CLOSE: i32 = 3;
const TOK_TEXT:       i32 = 4;
const TOK_CDATA:      i32 = 5;
const TOK_COMMENT:    i32 = 6;
const TOK_PI:         i32 = 7;
const TOK_ERR:        i32 = -1;

struct Parser {
    src: const u8[:] = "",
    pos: i64         = 0,
}

struct Token {
    kind:       i32 = TOK_EOF,
    name_start: i64 = 0,
    name_len:   i64 = 0,
    data_start: i64 = 0, // raw attrs slice for START/SELF_CLOSE, or content for TEXT/CDATA/COMMENT/PI
    data_len:   i64 = 0,
}

fn parser_new(src: const u8[:]) -> Parser {
    return Parser { src: src, pos: 0 };
}

fn is_ws(c: u8) -> bool { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }

fn is_name_char(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
           c == '_' || c == '-' || c == '.' || c == ':';
}

fn find_seq(s: const u8[:], from: i64, needle: const u8[:]) -> i64 {
    var i = from;
    let last = s.len - needle.len;
    while i <= last {
        var ok = true;
        for j in needle.len {
            if s[i + j] != needle[j] { ok = false; break; }
        }
        if ok { return i; }
        i += 1;
    }
    return -1;
}

fn starts_at(s: const u8[:], pos: i64, pref: const u8[:]) -> bool {
    if pos + pref.len > s.len { return false; }
    for i in pref.len { if s[pos + i] != pref[i] { return false; } }
    return true;
}

// Advance to the next XML token. Slices remain zero-copy indices into `p.src`.
fn next_token(p: Parser&) -> Token {
    let s = p.src;
    if p.pos >= s.len { return Token { kind: TOK_EOF, .. }; }

    if s[p.pos] != '<' {
        let start = p.pos;
        while p.pos < s.len && s[p.pos] != '<' { p.pos += 1; }
        return Token { kind: TOK_TEXT, data_start: start, data_len: p.pos - start, .. };
    }

    // Comment `<!-- ... -->`
    if starts_at(s, p.pos, "<!--") {
        let ds = p.pos + 4;
        let end = find_seq(s, ds, "-->");
        if end < 0 { return Token { kind: TOK_ERR, .. }; }
        p.pos = end + 3;
        return Token { kind: TOK_COMMENT, data_start: ds, data_len: end - ds, .. };
    }

    // CDATA `<![CDATA[ ... ]]>`
    if starts_at(s, p.pos, "<![CDATA[") {
        let ds = p.pos + 9;
        let end = find_seq(s, ds, "]]>");
        if end < 0 { return Token { kind: TOK_ERR, .. }; }
        p.pos = end + 3;
        return Token { kind: TOK_CDATA, data_start: ds, data_len: end - ds, .. };
    }

    // Processing instruction `<? ... ?>`
    if starts_at(s, p.pos, "<?") {
        let ds = p.pos + 2;
        let end = find_seq(s, ds, "?>");
        if end < 0 { return Token { kind: TOK_ERR, .. }; }
        p.pos = end + 2;
        return Token { kind: TOK_PI, data_start: ds, data_len: end - ds, .. };
    }

    // Closing tag `</name>`
    if starts_at(s, p.pos, "</") {
        var i = p.pos + 2;
        let ns = i;
        while i < s.len && is_name_char(s[i]) { i += 1; }
        let nl = i - ns;
        if nl == 0 { return Token { kind: TOK_ERR, .. }; }
        while i < s.len && is_ws(s[i]) { i += 1; }
        if i >= s.len || s[i] != '>' { return Token { kind: TOK_ERR, .. }; }
        p.pos = i + 1;
        return Token { kind: TOK_END_ELEM, name_start: ns, name_len: nl, .. };
    }

    // Start or self-closing tag `<name attrs... >` or `<name attrs... />`
    var i = p.pos + 1;
    let ns = i;
    while i < s.len && is_name_char(s[i]) { i += 1; }
    let nl = i - ns;
    if nl == 0 { return Token { kind: TOK_ERR, .. }; }

    let attr_start = i;
    var quote: u8 = 0;
    while i < s.len {
        let c = s[i];
        if quote != 0 {
            if c == quote { quote = 0; }
        } else if c == '"' || c == '\'' {
            quote = c;
        } else if c == '>' {
            break;
        }
        i += 1;
    }
    if i >= s.len || quote != 0 { return Token { kind: TOK_ERR, .. }; }
    let self_close = i > attr_start && s[i - 1] == '/';
    let attr_end = if self_close { i - 1 } else { i };
    p.pos = i + 1;
    return Token {
        kind:       if self_close { TOK_SELF_CLOSE } else { TOK_START_ELEM },
        name_start: ns,
        name_len:   nl,
        data_start: attr_start,
        data_len:   attr_end - attr_start,
    };
}

// Iterate attributes inside a START_ELEM / SELF_CLOSE token's raw attribute slice.
// Set `pos = 0` initially; returns true with unescaped value in `val_out`, or false when done.
fn next_attr(attrs: const u8[:], pos: i64&, name_out: u8[>..]&, val_out: u8[>..]&) -> bool {
    var i = pos;
    while i < attrs.len && is_ws(attrs[i]) { i += 1; }
    if i >= attrs.len { pos = i; return false; }
    let ns = i;
    while i < attrs.len && is_name_char(attrs[i]) { i += 1; }
    if i == ns { return false; }
    let ne = i;
    while i < attrs.len && is_ws(attrs[i]) { i += 1; }
    if i >= attrs.len || attrs[i] != '=' { return false; }
    i += 1;
    while i < attrs.len && is_ws(attrs[i]) { i += 1; }
    if i >= attrs.len || (attrs[i] != '"' && attrs[i] != '\'') { return false; }
    let q = attrs[i];
    i += 1;
    let vs = i;
    while i < attrs.len && attrs[i] != q { i += 1; }
    if i >= attrs.len { return false; }
    let ve = i;
    pos = i + 1;
    name_out.clear();
    name_out.append(attrs[ns..ne]);
    val_out.clear();
    return unescape(attrs[vs..ve], val_out);
}

fn push_utf8_cp(cp: u32, out: u8[>..]&) -> bool {
    if cp == 0 || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) { return false; }
    if cp <= 0x7f {
        out.push(cp as! u8);
    } else if cp <= 0x7ff {
        out.push((0xc0 | (cp >> 6)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else if cp <= 0xffff {
        out.push((0xe0 | (cp >> 12)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else {
        out.push((0xf0 | (cp >> 18)) as! u8);
        out.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    }
    return true;
}

// Decode XML entities (`&lt;`, `&gt;`, `&amp;`, `&quot;`, `&apos;`, `&#dec;`, `&#xhex;`).
fn unescape(s: const u8[:], out: u8[>..]&) -> bool {
    var i: i64 = 0;
    while i < s.len {
        if s[i] != '&' {
            out.push(s[i]);
            i += 1;
            continue;
        }
        var semi = i + 1;
        while semi < s.len && s[semi] != ';' && semi - i <= 12 { semi += 1; }
        if semi >= s.len || s[semi] != ';' { return false; }
        let ent = s[i + 1..semi];
        if ent.len == 2 && ent[0] == 'l' && ent[1] == 't' { out.push('<'); }
        else if ent.len == 2 && ent[0] == 'g' && ent[1] == 't' { out.push('>'); }
        else if ent.len == 3 && ent[0] == 'a' && ent[1] == 'm' && ent[2] == 'p' { out.push('&'); }
        else if ent.len == 4 && ent[0] == 'q' && ent[1] == 'u' && ent[2] == 'o' && ent[3] == 't' { out.push('"'); }
        else if ent.len == 4 && ent[0] == 'a' && ent[1] == 'p' && ent[2] == 'o' && ent[3] == 's' { out.push('\''); }
        else if ent.len >= 2 && ent[0] == '#' {
            var cp: u32 = 0;
            if ent[1] == 'x' || ent[1] == 'X' {
                if ent.len < 3 { return false; }
                for k in ent.len - 2 {
                    let c = ent[k + 2];
                    var d: u32 = 0;
                    if c >= '0' && c <= '9' { d = c - '0'; }
                    else if c >= 'a' && c <= 'f' { d = c - 'a' + 10; }
                    else if c >= 'A' && c <= 'F' { d = c - 'A' + 10; }
                    else { return false; }
                    cp = cp * 16 + d;
                }
            } else {
                for k in ent.len - 1 {
                    let c = ent[k + 1];
                    if c < '0' || c > '9' { return false; }
                    cp = cp * 10 + (c - '0');
                }
            }
            if !push_utf8_cp(cp, out) { return false; }
        } else {
            return false;
        }
        i = semi + 1;
    }
    return true;
}

fn escape_text(s: const u8[:], out: u8[>..]&) {
    for i in s.len {
        let c = s[i];
        if c == '&' { out.append("&amp;"); }
        else if c == '<' { out.append("&lt;"); }
        else if c == '>' { out.append("&gt;"); }
        else { out.push(c); }
    }
}

fn escape_attr(s: const u8[:], out: u8[>..]&) {
    for i in s.len {
        let c = s[i];
        if c == '&' { out.append("&amp;"); }
        else if c == '<' { out.append("&lt;"); }
        else if c == '>' { out.append("&gt;"); }
        else if c == '"' { out.append("&quot;"); }
        else if c == '\'' { out.append("&apos;"); }
        else { out.push(c); }
    }
}
