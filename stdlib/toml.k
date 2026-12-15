// The K standard library: `toml`: pure-K TOML v1.0 configuration parser.
// Supports tables `[sec]` / `[a.b]`, dotted keys, basic escaped & literal strings,
// decimal/hex/octal/binary integers with `_`, floats, booleans, arrays of strings/ints,
// `#` comments, duplicate-key rejection, and line-numbered diagnostics.

namespace toml;

import std;

const VAL_STR:     i32 = 1;
const VAL_I64:     i32 = 2;
const VAL_F64:     i32 = 3;
const VAL_BOOL:    i32 = 4;
const VAL_ARR_STR: i32 = 5;
const VAL_ARR_I64: i32 = 6;

struct Entry {
    key_start: i64  = 0,
    key_len:   i64  = 0,
    kind:      i32  = 0,
    str_start: i64  = 0,
    str_len:   i64  = 0,
    ival:      i64  = 0,
    fval:      f64  = 0.0,
    bval:      bool = false,
    arr_start: i64  = 0,
    arr_len:   i64  = 0,
}

root struct Doc {
    entries:    Entry[>..] = [],
    key_buf:    u8[>..]    = [],
    str_buf:    u8[>..]    = [],
    arr_starts: i64[>..]   = [],
    arr_lens:   i64[>..]   = [],
    arr_i64s:   i64[>..]   = [],
    error:      u8[>..]    = [],
    error_line: i64        = 0,
}

fn reset(doc: Doc&) {
    doc.entries.clear();
    doc.key_buf.clear();
    doc.str_buf.clear();
    doc.arr_starts.clear();
    doc.arr_lens.clear();
    doc.arr_i64s.clear();
    doc.error.clear();
    doc.error_line = 0;
}

fn set_err(doc: Doc&, line: i64, msg: const u8[:]) -> bool {
    doc.error.clear();
    doc.error.append(msg);
    doc.error_line = line;
    return false;
}

fn is_bare_key_char(c: u8) -> bool {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           (c >= '0' && c <= '9') || c == '_' || c == '-';
}

fn skip_ws(s: const u8[:], pos: i64&) {
    while pos < s.len && (s[pos] == ' ' || s[pos] == '\t') { pos += 1; }
}

fn skip_ws_and_comment(s: const u8[:], pos: i64&) {
    skip_ws(s, pos);
    if pos < s.len && s[pos] == '#' {
        while pos < s.len && s[pos] != '\n' { pos += 1; }
    }
}

fn parse_basic_str(s: const u8[:], pos: i64&, out: u8[>..]&) -> bool {
    if pos >= s.len || s[pos] != '"' { return false; }
    pos += 1;
    while pos < s.len {
        let c = s[pos];
        if c == '"' { pos += 1; return true; }
        if c == '\n' || c == '\r' { return false; }
        if c == '\\' {
            pos += 1;
            if pos >= s.len { return false; }
            let e = s[pos];
            pos += 1;
            if e == 'n' { out.push('\n'); }
            else if e == 'r' { out.push('\r'); }
            else if e == 't' { out.push('\t'); }
            else if e == '"' { out.push('"'); }
            else if e == '\\' { out.push('\\'); }
            else { return false; }
        } else {
            out.push(c);
            pos += 1;
        }
    }
    return false;
}

fn parse_literal_str(s: const u8[:], pos: i64&, out: u8[>..]&) -> bool {
    if pos >= s.len || s[pos] != '\'' { return false; }
    pos += 1;
    while pos < s.len {
        let c = s[pos];
        if c == '\'' { pos += 1; return true; }
        if c == '\n' || c == '\r' { return false; }
        out.push(c);
        pos += 1;
    }
    return false;
}

fn parse_key_path(s: const u8[:], pos: i64&, out: u8[>..]&) -> bool {
    var first = true;
    loop {
        skip_ws(s, pos);
        if !first { out.push('.'); }
        first = false;
        if pos >= s.len { return false; }
        if s[pos] == '"' {
            if !parse_basic_str(s, pos, out) { return false; }
        } else if s[pos] == '\'' {
            if !parse_literal_str(s, pos, out) { return false; }
        } else {
            let start = pos;
            while pos < s.len && is_bare_key_char(s[pos]) { pos += 1; }
            if pos == start { return false; }
            out.append(s[start..pos]);
        }
        skip_ws(s, pos);
        if pos < s.len && s[pos] == '.' {
            pos += 1;
            continue;
        }
        return true;
    }
}

fn parse_toml_int(raw: const u8[:]) -> i64, bool {
    if raw.len == 0 { return 0, false; }
    var cleaned: u8[>..] = [];
    for i in raw.len {
        if raw[i] == '_' {
            if i == 0 || i + 1 == raw.len || raw[i - 1] == '_' { return 0, false; }
            continue;
        }
        cleaned.push(raw[i]);
    }
    let s = cleaned[..];
    if s.len >= 3 && s[0] == '0' && (s[1] == 'x' || s[1] == 'o' || s[1] == 'b') {
        let base: i64 = if s[1] == 'x' { 16 } else if s[1] == 'o' { 8 } else { 2 };
        var acc: i64 = 0;
        for i in 2..s.len {
            let c = s[i];
            var d: i64 = -1;
            if c >= '0' && c <= '9' { d = c - '0'; }
            else if c >= 'a' && c <= 'f' { d = c - 'a' + 10; }
            else if c >= 'A' && c <= 'F' { d = c - 'A' + 10; }
            if d < 0 || d >= base { return 0, false; }
            acc = acc * base + d;
        }
        return acc, true;
    }
    return parse_int(s);
}

fn find_entry(doc: Doc&, key: const u8[:]) -> i64 {
    for i in doc.entries.len {
        let e = doc.entries[i];
        if doc.key_buf[e.key_start..e.key_start + e.key_len] == key { return i; }
    }
    return -1;
}

fn parse(src: const u8[:], doc: Doc&) -> bool {
    reset(doc);
    var pos:      i64     = 0;
    var line:     i64     = 1;
    var section:  u8[>..] = [];
    var kpart:    u8[>..] = [];
    var full_key: u8[>..] = [];
    var vbuf:     u8[>..] = [];

    while pos < src.len {
        skip_ws_and_comment(src, pos);
        if pos >= src.len { break; }
        if src[pos] == '\r' { pos += 1; continue; }
        if src[pos] == '\n' { pos += 1; line += 1; continue; }

        // Table header `[section]`
        if src[pos] == '[' {
            pos += 1;
            section.clear();
            if !parse_key_path(src, pos, section) {
                return set_err(doc, line, "invalid table header");
            }
            skip_ws(src, pos);
            if pos >= src.len || src[pos] != ']' {
                return set_err(doc, line, "unclosed table header");
            }
            pos += 1;
            skip_ws_and_comment(src, pos);
            if pos < src.len && src[pos] != '\n' && src[pos] != '\r' {
                return set_err(doc, line, "trailing characters after table header");
            }
            continue;
        }

        // Key = Value
        kpart.clear();
        if !parse_key_path(src, pos, kpart) {
            return set_err(doc, line, "invalid key");
        }
        skip_ws(src, pos);
        if pos >= src.len || src[pos] != '=' {
            return set_err(doc, line, "expected '=' after key");
        }
        pos += 1;
        skip_ws(src, pos);

        full_key.clear();
        if section.len > 0 {
            full_key.append(section[..]);
            full_key.push('.');
        }
        full_key.append(kpart[..]);
        if find_entry(doc, full_key[..]) >= 0 {
            return set_err(doc, line, "duplicate key");
        }

        let ks = doc.key_buf.len;
        let kl = full_key.len;
        doc.key_buf.append(full_key[..]);

        if pos >= src.len { return set_err(doc, line, "missing value"); }

        if src[pos] == '"' || src[pos] == '\'' {
            vbuf.clear();
            let ok = if src[pos] == '"' { parse_basic_str(src, pos, vbuf) } else { parse_literal_str(src, pos, vbuf) };
            if !ok { return set_err(doc, line, "invalid string literal"); }
            let vs = doc.str_buf.len;
            doc.str_buf.append(vbuf[..]);
            doc.entries.push(Entry { key_start: ks, key_len: kl, kind: VAL_STR, str_start: vs, str_len: vbuf.len });
        } else if src[pos] == '[' {
            pos += 1;
            let a_str_start = doc.arr_starts.len;
            let a_i64_start = doc.arr_i64s.len;
            var arr_kind: i32 = 0;
            var count:    i64 = 0;
            loop {
                while pos < src.len && (src[pos] == ' ' || src[pos] == '\t' || src[pos] == '\r' || src[pos] == '\n' || src[pos] == '#') {
                    if src[pos] == '#' {
                        while pos < src.len && src[pos] != '\n' { pos += 1; }
                    } else {
                        if src[pos] == '\n' { line += 1; }
                        pos += 1;
                    }
                }
                if pos >= src.len { return set_err(doc, line, "unclosed array"); }
                if src[pos] == ']' { pos += 1; break; }
                if src[pos] == '"' || src[pos] == '\'' {
                    if arr_kind == VAL_ARR_I64 { return set_err(doc, line, "mixed array types"); }
                    arr_kind = VAL_ARR_STR;
                    vbuf.clear();
                    let ok = if src[pos] == '"' { parse_basic_str(src, pos, vbuf) } else { parse_literal_str(src, pos, vbuf) };
                    if !ok { return set_err(doc, line, "invalid string in array"); }
                    doc.arr_starts.push(doc.str_buf.len);
                    doc.arr_lens.push(vbuf.len);
                    doc.str_buf.append(vbuf[..]);
                    count += 1;
                } else {
                    if arr_kind == VAL_ARR_STR { return set_err(doc, line, "mixed array types"); }
                    arr_kind = VAL_ARR_I64;
                    let ts = pos;
                    while pos < src.len && src[pos] != ',' && src[pos] != ']' && src[pos] != ' ' && src[pos] != '\t' && src[pos] != '\n' && src[pos] != '\r' && src[pos] != '#' {
                        pos += 1;
                    }
                    let iv, iok = parse_toml_int(src[ts..pos]);
                    if !iok { return set_err(doc, line, "invalid integer in array"); }
                    doc.arr_i64s.push(iv);
                    count += 1;
                }
                while pos < src.len && (src[pos] == ' ' || src[pos] == '\t' || src[pos] == '\r' || src[pos] == '\n') {
                    if src[pos] == '\n' { line += 1; }
                    pos += 1;
                }
                if pos < src.len && src[pos] == ',' {
                    pos += 1;
                } else if pos < src.len && src[pos] == ']' {
                    pos += 1;
                    break;
                } else {
                    return set_err(doc, line, "expected ',' or ']' in array");
                }
            }
            if arr_kind == 0 { arr_kind = VAL_ARR_STR; }
            let start_idx = if arr_kind == VAL_ARR_I64 { a_i64_start } else { a_str_start };
            doc.entries.push(Entry { key_start: ks, key_len: kl, kind: arr_kind, arr_start: start_idx, arr_len: count });
        } else {
            let ts = pos;
            while pos < src.len && src[pos] != '\n' && src[pos] != '\r' && src[pos] != '#' && src[pos] != ' ' && src[pos] != '\t' {
                pos += 1;
            }
            let tok = src[ts..pos];
            if tok == "true" || tok == "false" {
                doc.entries.push(Entry { key_start: ks, key_len: kl, kind: VAL_BOOL, bval: tok == "true" });
            } else {
                var has_dot_or_exp = false;
                for j in tok.len {
                    if tok[j] == '.' || tok[j] == 'e' || tok[j] == 'E' { has_dot_or_exp = true; break; }
                }
                if has_dot_or_exp && !(tok.len >= 2 && tok[0] == '0' && tok[1] == 'x') {
                    let fv, fok = parse_flt(tok);
                    if !fok { return set_err(doc, line, "invalid float value"); }
                    doc.entries.push(Entry { key_start: ks, key_len: kl, kind: VAL_F64, fval: fv });
                } else {
                    let iv, iok = parse_toml_int(tok);
                    if !iok { return set_err(doc, line, "invalid value"); }
                    doc.entries.push(Entry { key_start: ks, key_len: kl, kind: VAL_I64, ival: iv });
                }
            }
        }
        skip_ws_and_comment(src, pos);
        if pos < src.len && src[pos] != '\n' && src[pos] != '\r' {
            return set_err(doc, line, "unexpected trailing token");
        }
    }
    return true;
}

fn has(doc: Doc&, key: const u8[:]) -> bool { return find_entry(doc, key) >= 0; }

fn kind(doc: Doc&, key: const u8[:]) -> i32 {
    let idx = find_entry(doc, key);
    return if idx >= 0 { doc.entries[idx].kind } else { 0 };
}

fn get_str(doc: Doc&, key: const u8[:], out: u8[>..]&) -> bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != VAL_STR { return false; }
    let e = doc.entries[idx];
    out.append(doc.str_buf[e.str_start..e.str_start + e.str_len]);
    return true;
}

fn get_i64(doc: Doc&, key: const u8[:]) -> i64, bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != VAL_I64 { return 0, false; }
    return doc.entries[idx].ival, true;
}

fn get_f64(doc: Doc&, key: const u8[:]) -> f64, bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != VAL_F64 { return 0.0, false; }
    return doc.entries[idx].fval, true;
}

fn get_bool(doc: Doc&, key: const u8[:]) -> bool, bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != VAL_BOOL { return false, false; }
    return doc.entries[idx].bval, true;
}

fn array_len(doc: Doc&, key: const u8[:]) -> i64 {
    let idx = find_entry(doc, key);
    if idx < 0 { return -1; }
    let k = doc.entries[idx].kind;
    if k != VAL_ARR_STR && k != VAL_ARR_I64 { return -1; }
    return doc.entries[idx].arr_len;
}

fn array_get_str(doc: Doc&, key: const u8[:], index: i64, out: u8[>..]&) -> bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != VAL_ARR_STR { return false; }
    let e = doc.entries[idx];
    if index < 0 || index >= e.arr_len { return false; }
    let s = doc.arr_starts[e.arr_start + index];
    let n = doc.arr_lens[e.arr_start + index];
    out.append(doc.str_buf[s..s + n]);
    return true;
}

fn array_get_i64(doc: Doc&, key: const u8[:], index: i64) -> i64, bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != VAL_ARR_I64 { return 0, false; }
    let e = doc.entries[idx];
    if index < 0 || index >= e.arr_len { return 0, false; }
    return doc.arr_i64s[e.arr_start + index], true;
}
