// The K standard library: `encoding.ini`: pure-K INI configuration parser and
// serializer supporting `[section]` headers, `;` and `#` comments, quoted values,
// typed getters, mutation (`set`), and roundtrip formatting.

namespace ini;

import std;

struct Entry {
    sec_start: i64 = 0,
    sec_len:   i64 = 0,
    key_start: i64 = 0,
    key_len:   i64 = 0,
    val_start: i64 = 0,
    val_len:   i64 = 0,
}

root struct Doc {
    entries:  Entry[>..] = [],
    buf:      u8[>..]    = [],
    err_line: i64        = 0,
}

fn reset(doc: Doc&) {
    doc.entries.clear();
    doc.buf.clear();
    doc.err_line = 0;
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

fn find(doc: Doc&, section: const u8[:], key: const u8[:]) -> i64 {
    for i in doc.entries.len {
        let e = doc.entries[i];
        if doc.buf[e.sec_start..e.sec_start + e.sec_len] == section &&
           doc.buf[e.key_start..e.key_start + e.key_len] == key {
            return i;
        }
    }
    return -1;
}

fn set(doc: Doc&, section: const u8[:], key: const u8[:], val: const u8[:]) {
    let idx = find(doc, section, key);
    let vs = doc.buf.len;
    doc.buf.append(val);
    if idx >= 0 {
        doc.entries[idx].val_start = vs;
        doc.entries[idx].val_len = val.len;
        return;
    }
    let ss = doc.buf.len;
    doc.buf.append(section);
    let ks = doc.buf.len;
    doc.buf.append(key);
    doc.entries.push(Entry {
        sec_start: ss, sec_len: section.len,
        key_start: ks, key_len: key.len,
        val_start: vs, val_len: val.len,
    });
}

fn parse(src: const u8[:], doc: Doc&) -> bool {
    reset(doc);
    var pos:     i64     = 0;
    var line:    i64     = 1;
    var cur_sec: u8[>..] = [];
    while pos < src.len {
        let ls = pos;
        while pos < src.len && src[pos] != '\n' { pos += 1; }
        var le = pos;
        if le > ls && src[le - 1] == '\r' { le -= 1; }
        if pos < src.len && src[pos] == '\n' { pos += 1; }

        let row = trim_ws(src[ls..le]);
        if row.len == 0 || row[0] == ';' || row[0] == '#' {
            line += 1;
            continue;
        }
        if row[0] == '[' {
            var close: i64 = -1;
            for i in 1..row.len { if row[i] == ']' { close = i; break; } }
            if close <= 1 { doc.err_line = line; return false; }
            let tail = trim_ws(row[close + 1..]);
            if tail.len > 0 && tail[0] != ';' && tail[0] != '#' {
                doc.err_line = line;
                return false;
            }
            cur_sec.clear();
            cur_sec.append(trim_ws(row[1..close]));
            line += 1;
            continue;
        }
        var eq: i64 = -1;
        for i in row.len { if row[i] == '=' { eq = i; break; } }
        if eq <= 0 { doc.err_line = line; return false; }
        let k = trim_ws(row[..eq]);
        if k.len == 0 { doc.err_line = line; return false; }
        var v = trim_ws(row[eq + 1..]);
        if v.len >= 2 && ((v[0] == '"' && v[v.len - 1] == '"') || (v[0] == '\'' && v[v.len - 1] == '\'')) {
            v = v[1..v.len - 1];
        } else {
            // Strip inline `;` or `#` comment preceded by whitespace
            for i in 1..v.len {
                if (v[i] == ';' || v[i] == '#') && (v[i - 1] == ' ' || v[i - 1] == '\t') {
                    v = trim_ws(v[..i]);
                    break;
                }
            }
        }
        set(doc, cur_sec[..], k, v);
        line += 1;
    }
    return true;
}

fn has(doc: Doc&, section: const u8[:], key: const u8[:]) -> bool {
    return find(doc, section, key) >= 0;
}

fn get(doc: Doc&, section: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    let idx = find(doc, section, key);
    if idx < 0 { return false; }
    let e = doc.entries[idx];
    out.append(doc.buf[e.val_start..e.val_start + e.val_len]);
    return true;
}

fn get_i64(doc: Doc&, section: const u8[:], key: const u8[:]) -> i64, bool {
    let idx = find(doc, section, key);
    if idx < 0 { return 0, false; }
    let e = doc.entries[idx];
    return parse_int(doc.buf[e.val_start..e.val_start + e.val_len]);
}

fn get_bool(doc: Doc&, section: const u8[:], key: const u8[:]) -> bool, bool {
    let idx = find(doc, section, key);
    if idx < 0 { return false, false; }
    let e = doc.entries[idx];
    let v = doc.buf[e.val_start..e.val_start + e.val_len];
    if v == "true" || v == "1" || v == "yes" || v == "on" { return true, true; }
    if v == "false" || v == "0" || v == "no" || v == "off" { return false, true; }
    return false, false;
}

// Serialize `doc` into canonical INI format in `out`.
fn format(doc: Doc&, out: u8[>..]&) {
    var emitted: bool[>..] = [];
    emitted.resize(doc.entries.len, false);
    for i in doc.entries.len {
        if emitted[i] { continue; }
        let sec = doc.buf[doc.entries[i].sec_start..doc.entries[i].sec_start + doc.entries[i].sec_len];
        if sec.len > 0 {
            if out.len > 0 { out.push('\n'); }
            out.push('[');
            out.append(sec);
            out.append("]\n");
        }
        for j in i..doc.entries.len {
            if emitted[j] { continue; }
            let ej = doc.entries[j];
            if doc.buf[ej.sec_start..ej.sec_start + ej.sec_len] == sec {
                out.append(doc.buf[ej.key_start..ej.key_start + ej.key_len]);
                out.append(" = ");
                out.append(doc.buf[ej.val_start..ej.val_start + ej.val_len]);
                out.push('\n');
                emitted[j] = true;
            }
        }
    }
}
