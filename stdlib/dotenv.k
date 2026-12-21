// The K standard library: `dotenv`: 12-Factor `.env` configuration parser.
// Supports `KEY=VALUE`, optional `export` prefix, single/double quoted strings
// with escapes, inline `#` comments, `${VAR}` interpolation, and duplicate override.

namespace dotenv;

import std;

struct Pair {
    k_start: i64 = 0,
    k_len:   i64 = 0,
    v_start: i64 = 0,
    v_len:   i64 = 0,
}

root struct EnvDoc {
    pairs:    Pair[>..] = [],
    key_buf:  u8[>..]   = [],
    val_buf:  u8[>..]   = [],
    err_line: i64       = 0,
}

fn reset(doc: EnvDoc&) {
    doc.pairs.clear();
    doc.key_buf.clear();
    doc.val_buf.clear();
    doc.err_line = 0;
}

fn find_key(doc: EnvDoc&, key: const u8[:]) -> i64 {
    for i in doc.pairs.len {
        let p = doc.pairs[i];
        if doc.key_buf[p.k_start..p.k_start + p.k_len] == key { return i; }
    }
    return -1;
}

fn is_key_char(c: u8, first: bool) -> bool {
    if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' { return true; }
    if first { return false; }
    return (c >= '0' && c <= '9') || c == '.' || c == '-';
}

fn put_pair(doc: EnvDoc&, key: const u8[:], val: const u8[:]) {
    let idx = find_key(doc, key);
    let vs = doc.val_buf.len;
    doc.val_buf.append(val);
    if idx >= 0 {
        doc.pairs[idx].v_start = vs;
        doc.pairs[idx].v_len = val.len;
        return;
    }
    let ks = doc.key_buf.len;
    doc.key_buf.append(key);
    doc.pairs.push(Pair { k_start: ks, k_len: key.len, v_start: vs, v_len: val.len });
}

fn expand_vars(doc: EnvDoc&, raw: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < raw.len {
        if raw[i] == '$' && i + 2 < raw.len && raw[i + 1] == '{' {
            var close: i64 = -1;
            for j in (i + 2)..raw.len {
                if raw[j] == '}' { close = j; break; }
            }
            if close > i + 2 {
                let name = raw[i + 2..close];
                let idx = find_key(doc, name);
                if idx >= 0 {
                    let p = doc.pairs[idx];
                    out.append(doc.val_buf[p.v_start..p.v_start + p.v_len]);
                }
                i = close + 1;
                continue;
            }
        }
        out.push(raw[i]);
        i += 1;
    }
}

fn parse(src: const u8[:], doc: EnvDoc&) -> bool {
    reset(doc);
    var pos:  i64     = 0;
    var line: i64     = 1;
    var val:  u8[>..] = [];
    var exp:  u8[>..] = [];

    while pos < src.len {
        while pos < src.len && (src[pos] == ' ' || src[pos] == '\t' || src[pos] == '\r') { pos += 1; }
        if pos >= src.len { break; }
        if src[pos] == '\n' { pos += 1; line += 1; continue; }
        if src[pos] == '#' {
            while pos < src.len && src[pos] != '\n' { pos += 1; }
            continue;
        }
        if pos + 7 <= src.len && src[pos..pos + 6] == "export" && (src[pos + 6] == ' ' || src[pos + 6] == '\t') {
            pos += 6;
            while pos < src.len && (src[pos] == ' ' || src[pos] == '\t') { pos += 1; }
        }
        let k_start = pos;
        while pos < src.len && is_key_char(src[pos], pos == k_start) { pos += 1; }
        let key = src[k_start..pos];
        while pos < src.len && (src[pos] == ' ' || src[pos] == '\t') { pos += 1; }
        if key.len == 0 || pos >= src.len || src[pos] != '=' {
            doc.err_line = line;
            return false;
        }
        pos += 1;
        while pos < src.len && (src[pos] == ' ' || src[pos] == '\t') { pos += 1; }

        val.clear();
        if pos < src.len && src[pos] == '\'' {
            pos += 1;
            var closed = false;
            while pos < src.len {
                if src[pos] == '\'' { pos += 1; closed = true; break; }
                if src[pos] == '\n' { line += 1; }
                val.push(src[pos]);
                pos += 1;
            }
            if !closed { doc.err_line = line; return false; }
            put_pair(doc, key, val[..]);
            while pos < src.len && (src[pos] == ' ' || src[pos] == '\t' || src[pos] == '\r') { pos += 1; }
            if pos < src.len && src[pos] == '#' {
                while pos < src.len && src[pos] != '\n' { pos += 1; }
            }
            if pos < src.len && src[pos] != '\n' { doc.err_line = line; return false; }
            continue;
        }
        if pos < src.len && src[pos] == '"' {
            pos += 1;
            var closed = false;
            while pos < src.len {
                let c = src[pos];
                if c == '"' { pos += 1; closed = true; break; }
                if c == '\\' && pos + 1 < src.len {
                    let e = src[pos + 1];
                    pos += 2;
                    if e == 'n' { val.push('\n'); }
                    else if e == 'r' { val.push('\r'); }
                    else if e == 't' { val.push('\t'); }
                    else if e == '"' { val.push('"'); }
                    else if e == '\\' { val.push('\\'); }
                    else { val.push(e); }
                    continue;
                }
                if c == '\n' { line += 1; }
                val.push(c);
                pos += 1;
            }
            if !closed { doc.err_line = line; return false; }
            exp.clear();
            expand_vars(doc, val[..], exp);
            put_pair(doc, key, exp[..]);
            while pos < src.len && (src[pos] == ' ' || src[pos] == '\t' || src[pos] == '\r') { pos += 1; }
            if pos < src.len && src[pos] == '#' {
                while pos < src.len && src[pos] != '\n' { pos += 1; }
            }
            if pos < src.len && src[pos] != '\n' { doc.err_line = line; return false; }
            continue;
        }
        // Unquoted value: stops at newline or unescaped ` #`
        let v_start = pos;
        var v_end = pos;
        while pos < src.len && src[pos] != '\n' && src[pos] != '\r' {
            if src[pos] == '#' && pos > v_start && (src[pos - 1] == ' ' || src[pos - 1] == '\t') {
                while pos < src.len && src[pos] != '\n' { pos += 1; }
                break;
            }
            pos += 1;
            v_end = pos;
        }
        while v_end > v_start && (src[v_end - 1] == ' ' || src[v_end - 1] == '\t') { v_end -= 1; }
        exp.clear();
        expand_vars(doc, src[v_start..v_end], exp);
        put_pair(doc, key, exp[..]);
    }
    return true;
}

fn count(doc: EnvDoc&) -> i64 { return doc.pairs.len; }

fn has(doc: EnvDoc&, key: const u8[:]) -> bool { return find_key(doc, key) >= 0; }

fn get(doc: EnvDoc&, key: const u8[:], out: u8[>..]&) -> bool {
    let idx = find_key(doc, key);
    if idx < 0 { return false; }
    let p = doc.pairs[idx];
    out.append(doc.val_buf[p.v_start..p.v_start + p.v_len]);
    return true;
}

fn key_at(doc: EnvDoc&, idx: i64) -> const u8[:] {
    let p = doc.pairs[idx];
    return doc.key_buf[p.k_start..p.k_start + p.k_len];
}

fn val_at(doc: EnvDoc&, idx: i64) -> const u8[:] {
    let p = doc.pairs[idx];
    return doc.val_buf[p.v_start..p.v_start + p.v_len];
}
