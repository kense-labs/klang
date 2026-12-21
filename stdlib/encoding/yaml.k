// Pure-K YAML 1.2 safe configuration subset parser.
// Supports nested indentation mappings (flattened as dotted keys), block sequences (`- item`),
// inline flow lists (`[a, b]`), single/double quoted strings, `#` comments, and typed getters.
namespace yaml;

import std;

const KIND_SCALAR: u8 = 1;
const KIND_LIST:   u8 = 2;

struct Entry {
    k_start: i64 = 0,
    k_len:   i64 = 0,
    v_start: i64 = 0,
    v_len:   i64 = 0,
    kind:    u8  = KIND_SCALAR,
    l_start: i64 = 0,
    l_count: i64 = 0,
}

struct ItemSpan {
    start: i64 = 0,
    len:   i64 = 0,
}

root struct Doc {
    buf:        u8[>..],
    entries:    Entry[>..],
    list_items: ItemSpan[>..],
    error:      u8[>..],
    error_line: i64 = 0,
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn trim_spaces(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

// Strip trailing `# comment` outside quotes.
fn strip_comment(s: const u8[:]) -> const u8[:] {
    var q: u8  = 0;
    var i: i64 = 0;
    while i < s.len {
        let c = s[i];
        if q == '"' {
            if c == '\\' && i + 1 < s.len { i += 2; continue; }
            if c == '"' { q = 0; }
        } else if q == '\'' {
            if c == '\'' { q = 0; }
        } else if c == '"' || c == '\'' {
            q = c;
        } else if c == '#' && (i == 0 || s[i - 1] == ' ' || s[i - 1] == '\t') {
            return trim_spaces(s[..i]);
        }
        i += 1;
    }
    return trim_spaces(s);
}

fn decode_scalar(raw_in: const u8[:], out: u8[>..]&) -> bool {
    let raw = trim_spaces(raw_in);
    if raw.len >= 2 && raw[0] == '"' {
        if raw[raw.len - 1] != '"' { return false; }
        var i: i64 = 1;
        let end = raw.len - 1;
        while i < end {
            if raw[i] == '\\' {
                i += 1;
                if i >= end { return false; }
                let e = raw[i];
                if e == 'n' { out.push('\n'); }
                else if e == 't' { out.push('\t'); }
                else if e == 'r' { out.push('\r'); }
                else if e == '"' || e == '\\' { out.push(e); }
                else { return false; }
            } else {
                out.push(raw[i]);
            }
            i += 1;
        }
        return true;
    }
    if raw.len >= 2 && raw[0] == '\'' {
        if raw[raw.len - 1] != '\'' { return false; }
        out.append(raw[1..raw.len - 1]);
        return true;
    }
    if raw.len > 0 && (raw[0] == '"' || raw[0] == '\'') { return false; }
    out.append(raw);
    return true;
}

fn set_err(doc: Doc&, line: i64, msg: const u8[:]) -> bool {
    doc.error.clear();
    doc.error.append(msg);
    doc.error_line = line;
    return false;
}

fn find_entry(doc: const Doc&, key: const u8[:]) -> i64 {
    for i in doc.entries.len {
        let e = doc.entries[i];
        if bytes_eq(doc.buf[e.k_start..e.k_start + e.k_len], key) { return i; }
    }
    return -1;
}

fn parse(src: const u8[:], doc: Doc&) -> bool {
    doc.buf.clear();
    doc.entries.clear();
    doc.list_items.clear();
    doc.error.clear();
    doc.error_line = 0;

    // Indentation prefix stack (up to 16 nested mapping levels).
    var indents:            i64[16] = [0; 16];
    var seg_starts:         i64[16] = [0; 16];
    var seg_lens:           i64[16] = [0; 16];
    var stack_buf:          u8[>..] = [];
    var depth:              i64     = 0;
    var active_list_entry:  i64     = -1;
    var active_list_indent: i64     = -1;

    var pos:     i64 = 0;
    var line_no: i64 = 0;
    while pos < src.len {
        line_no += 1;
        let ls = pos;
        var le = pos;
        while le < src.len && src[le] != '\n' { le += 1; }
        var te = le;
        if te > ls && src[te - 1] == '\r' { te -= 1; }
        pos = if le < src.len { le + 1 } else { le };

        let raw_line = src[ls..te];
        var ind: i64 = 0;
        while ind < raw_line.len && raw_line[ind] == ' ' { ind += 1; }
        if ind < raw_line.len && raw_line[ind] == '\t' {
            return set_err(doc, line_no, "tabs are not allowed for YAML indentation");
        }
        let body = strip_comment(raw_line[ind..]);
        if body.len == 0 || bytes_eq(body, "---") || bytes_eq(body, "...") { continue; }

        // Block sequence item `- value`
        if body.len >= 2 && body[0] == '-' && body[1] == ' ' {
            if active_list_entry < 0 || ind < active_list_indent {
                return set_err(doc, line_no, "unexpected list item without parent key");
            }
            var item_val: u8[>..] = [];
            if !decode_scalar(body[2..], item_val) {
                return set_err(doc, line_no, "invalid quoted scalar in list");
            }
            let vs = doc.buf.len;
            doc.buf.append(item_val[..]);
            doc.list_items.push(ItemSpan { start: vs, len: item_val.len });
            doc.entries[active_list_entry].kind = KIND_LIST;
            doc.entries[active_list_entry].l_count += 1;
            continue;
        }

        // Pop indentation frames deeper or equal to current indent
        active_list_entry = -1;
        active_list_indent = -1;
        while depth > 0 && indents[depth - 1] >= ind { depth -= 1; }

        // Split `key: value`
        var colon: i64 = -1;
        for k in body.len {
            if body[k] == ':' && (k + 1 == body.len || body[k + 1] == ' ' || body[k + 1] == '\t') {
                colon = k;
                break;
            }
        }
        if colon <= 0 { return set_err(doc, line_no, "expected key: value"); }
        let key_seg = trim_spaces(body[..colon]);
        let val_raw = trim_spaces(body[colon + 1..]);

        var full_key: u8[>..] = [];
        for d in depth {
            full_key.append(stack_buf[seg_starts[d]..seg_starts[d] + seg_lens[d]]);
            full_key.push('.');
        }
        full_key.append(key_seg);

        if val_raw.len == 0 {
            // Nested mapping parent OR start of a block sequence
            if depth >= 16 { return set_err(doc, line_no, "YAML nesting depth exceeds 16"); }
            let ks = doc.buf.len;
            doc.buf.append(full_key[..]);
            active_list_entry = doc.entries.len;
            active_list_indent = ind;
            doc.entries.push(Entry {
                k_start: ks,
                k_len:   full_key.len,
                kind:    KIND_LIST,
                l_start: doc.list_items.len,
                l_count: 0,
                ..
            });
            let ss = stack_buf.len;
            stack_buf.append(key_seg);
            indents[depth] = ind;
            seg_starts[depth] = ss;
            seg_lens[depth] = key_seg.len;
            depth += 1;
            continue;
        }

        // Inline flow list `[a, b, c]`
        if val_raw[0] == '[' {
            if val_raw[val_raw.len - 1] != ']' { return set_err(doc, line_no, "unterminated flow list"); }
            let ks = doc.buf.len;
            doc.buf.append(full_key[..]);
            let lstart = doc.list_items.len;
            var lcnt: i64 = 0;
            let inner = trim_spaces(val_raw[1..val_raw.len - 1]);
            var ci: i64 = 0;
            while ci < inner.len {
                var ce = ci;
                var q: u8 = 0;
                while ce < inner.len {
                    let ch = inner[ce];
                    if q != 0 {
                        if ch == q { q = 0; }
                    } else if ch == '"' || ch == '\'' {
                        q = ch;
                    } else if ch == ',' {
                        break;
                    }
                    ce += 1;
                }
                var iv: u8[>..] = [];
                if !decode_scalar(inner[ci..ce], iv) {
                    return set_err(doc, line_no, "invalid scalar in flow list");
                }
                let vs = doc.buf.len;
                doc.buf.append(iv[..]);
                doc.list_items.push(ItemSpan { start: vs, len: iv.len });
                lcnt += 1;
                ci = if ce < inner.len { ce + 1 } else { ce };
            }
            doc.entries.push(Entry {
                k_start: ks,
                k_len:   full_key.len,
                kind:    KIND_LIST,
                l_start: lstart,
                l_count: lcnt,
                ..
            });
            continue;
        }

        // Scalar entry
        var sv: u8[>..] = [];
        if !decode_scalar(val_raw, sv) { return set_err(doc, line_no, "invalid quoted scalar"); }
        let ks = doc.buf.len;
        doc.buf.append(full_key[..]);
        let vs = doc.buf.len;
        doc.buf.append(sv[..]);
        doc.entries.push(Entry {
            k_start: ks,
            k_len:   full_key.len,
            v_start: vs,
            v_len:   sv.len,
            kind:    KIND_SCALAR,
            ..
        });
    }
    return true;
}

fn has(doc: const Doc&, key: const u8[:]) -> bool { return find_entry(doc, key) >= 0; }

fn get_str(doc: const Doc&, key: const u8[:], out: u8[>..]&) -> bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != KIND_SCALAR { return false; }
    let e = doc.entries[idx];
    out.clear();
    out.append(doc.buf[e.v_start..e.v_start + e.v_len]);
    return true;
}

fn get_i64(doc: const Doc&, key: const u8[:], out: i64&) -> bool {
    var s: u8[>..] = [];
    if !get_str(doc, key, s) { return false; }
    let v, ok = parse_int(s[..]);
    if !ok { return false; }
    out = v;
    return true;
}

fn get_bool(doc: const Doc&, key: const u8[:], out: bool&) -> bool {
    var s: u8[>..] = [];
    if !get_str(doc, key, s) { return false; }
    if bytes_eq(s[..], "true") || bytes_eq(s[..], "True") || bytes_eq(s[..], "TRUE") {
        out = true;
        return true;
    }
    if bytes_eq(s[..], "false") || bytes_eq(s[..], "False") || bytes_eq(s[..], "FALSE") {
        out = false;
        return true;
    }
    return false;
}

fn list_len(doc: const Doc&, key: const u8[:]) -> i64 {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != KIND_LIST { return -1; }
    return doc.entries[idx].l_count;
}

fn list_get(doc: const Doc&, key: const u8[:], index: i64, out: u8[>..]&) -> bool {
    let idx = find_entry(doc, key);
    if idx < 0 || doc.entries[idx].kind != KIND_LIST { return false; }
    let e = doc.entries[idx];
    if index < 0 || index >= e.l_count { return false; }
    let sp = doc.list_items[e.l_start + index];
    out.clear();
    out.append(doc.buf[sp.start..sp.start + sp.len]);
    return true;
}
