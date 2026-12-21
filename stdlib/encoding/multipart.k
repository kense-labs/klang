// The K standard library: `encoding.multipart` — pure-K RFC 7578 HTTP
// `multipart/form-data` boundary parser, streaming writer, and strict bounded form parser.

namespace multipart;

import std;

fn has_crlf_or_nul(s: const u8[:]) -> bool {
    for i in s.len {
        if s[i] == '\r' || s[i] == '\n' || s[i] == 0 { return true; }
    }
    return false;
}

fn valid_boundary(b: const u8[:]) -> bool {
    return b.len >= 1 && b.len <= 70 && !has_crlf_or_nul(b);
}

fn ascii_lo(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn find_param_ci(hdr: const u8[:], key: const u8[:]) -> i64 {
    if key.len > hdr.len { return -1; }
    for i in 0..(hdr.len - key.len + 1) {
        if i > 0 {
            let prev = ascii_lo(hdr[i - 1]);
            if (prev >= 'a' && prev <= 'z') || (prev >= '0' && prev <= '9') || prev == '_' || prev == '-' {
                continue;
            }
        }
        var ok = true;
        for j in key.len {
            if ascii_lo(hdr[i + j]) != ascii_lo(key[j]) { ok = false; break; }
        }
        if ok { return i + key.len; }
    }
    return -1;
}

// Extract and validate `boundary=...` parameter from an HTTP `Content-Type` header.
fn parse_boundary(content_type: const u8[:], out: u8[>..]&) -> bool {
    let p = find_param_ci(content_type, "boundary=");
    if p < 0 || p >= content_type.len { return false; }
    var start = p;
    var end = content_type.len;
    if content_type[start] == '"' {
        start += 1;
        end = start;
        while end < content_type.len && content_type[end] != '"' { end += 1; }
        if end >= content_type.len { return false; }
    } else {
        end = start;
        while end < content_type.len && content_type[end] != ';' && content_type[end] != ' ' { end += 1; }
    }
    let b = content_type[start..end];
    if !valid_boundary(b) { return false; }
    out.clear();
    out.append(b);
    return true;
}

root struct Writer {
    boundary: u8[>..] = [],
    buf:      u8[>..] = [],
    finished: bool    = false,
    has_err:  bool    = false,
}

fn writer_init(w: Writer&, boundary: const u8[:]) -> bool {
    if !valid_boundary(boundary) {
        w.has_err = true;
        return false;
    }
    w.boundary.clear();
    w.boundary.append(boundary);
    w.buf.clear();
    w.finished = false;
    w.has_err = false;
    return true;
}

fn write_field(w: Writer&, name: const u8[:], val: const u8[:]) -> bool {
    if w.finished || name.len == 0 || has_crlf_or_nul(name) { return false; }
    w.buf.append("--");
    w.buf.append(w.boundary[..]);
    w.buf.append("\r\nContent-Disposition: form-data; name=\"");
    w.buf.append(name);
    w.buf.append("\"\r\n\r\n");
    w.buf.append(val);
    w.buf.append("\r\n");
    return true;
}

fn write_file(w: Writer&, name: const u8[:], filename: const u8[:],
              content_type: const u8[:], data: const u8[:]) -> bool {
    if w.finished || name.len == 0 || has_crlf_or_nul(name) || has_crlf_or_nul(filename) || has_crlf_or_nul(content_type) {
        return false;
    }
    w.buf.append("--");
    w.buf.append(w.boundary[..]);
    w.buf.append("\r\nContent-Disposition: form-data; name=\"");
    w.buf.append(name);
    w.buf.append("\"; filename=\"");
    w.buf.append(filename);
    w.buf.append("\"\r\nContent-Type: ");
    w.buf.append(if content_type.len > 0 { content_type } else { "application/octet-stream" });
    w.buf.append("\r\n\r\n");
    w.buf.append(data);
    w.buf.append("\r\n");
    return true;
}

fn writer_finish(w: Writer&) {
    if w.finished { return; }
    w.buf.append("--");
    w.buf.append(w.boundary[..]);
    w.buf.append("--\r\n");
    w.finished = true;
}

// Fluent UFCS Builder API (sticky `has_err` guarantees invalid writes cannot be silently dropped)
fn init(w: Writer&, boundary: const u8[:]) -> Writer& {
    let _ = writer_init(w, boundary);
    return w;
}

fn field(w: Writer&, name: const u8[:], val: const u8[:]) -> Writer& {
    if w.has_err || !write_field(w, name, val) { w.has_err = true; }
    return w;
}

fn file(w: Writer&, name: const u8[:], filename: const u8[:],
        content_type: const u8[:], data: const u8[:]) -> Writer& {
    if w.has_err || !write_file(w, name, filename, content_type, data) { w.has_err = true; }
    return w;
}

fn finish(w: Writer&) -> Writer& {
    if !w.has_err { writer_finish(w); }
    return w;
}

fn ok(w: Writer&) -> bool { return !w.has_err; }

struct Part {
    name_off: i64 = 0,
    name_len: i64 = 0,
    file_off: i64 = 0,
    file_len: i64 = 0,
    ct_off:   i64 = 0,
    ct_len:   i64 = 0,
    body_off: i64 = 0,
    body_len: i64 = 0,
}

root struct Form {
    pool:  u8[>..]   = [],
    parts: Part[>..] = [],
}

fn part_name(f: Form&, idx: i64) -> const u8[:] { let p = f.parts[idx]; return f.pool[p.name_off..p.name_off + p.name_len]; }
fn part_filename(f: Form&, idx: i64) -> const u8[:] { let p = f.parts[idx]; return f.pool[p.file_off..p.file_off + p.file_len]; }
fn part_content_type(f: Form&, idx: i64) -> const u8[:] { let p = f.parts[idx]; return f.pool[p.ct_off..p.ct_off + p.ct_len]; }
fn part_body(f: Form&, idx: i64) -> const u8[:] { let p = f.parts[idx]; return f.pool[p.body_off..p.body_off + p.body_len]; }

fn find_bytes(hay: const u8[:], start: i64, needle: const u8[:]) -> i64 {
    if start + needle.len > hay.len { return -1; }
    for i in start..(hay.len - needle.len + 1) {
        if hay[i..i + needle.len] == needle { return i; }
    }
    return -1;
}

fn extract_quoted(hdr: const u8[:], key: const u8[:], out: u8[>..]&) -> bool {
    let p = find_param_ci(hdr, key);
    if p < 0 || p >= hdr.len || hdr[p] != '"' { return false; }
    var e = p + 1;
    while e < hdr.len && hdr[e] != '"' { e += 1; }
    if e >= hdr.len { return false; }
    out.append(hdr[p + 1..e]);
    return true;
}

// Parse an RFC 7578 `multipart/form-data` body with strict `max_parts` & `max_total_bytes` DoS caps.
fn parse_form(body: const u8[:], boundary: const u8[:], out: Form&,
              max_parts: i64 = 64, max_total_bytes: i64 = 16777216) -> bool {
    out.pool.clear();
    out.parts.clear();
    if !valid_boundary(boundary) || max_parts <= 0 || max_total_bytes <= 0 { return false; }

    var delim: u8[>..] = [];
    delim.append("--");
    delim.append(boundary);
    var pos = find_bytes(body, 0, delim[..]);
    if pos < 0 { return false; }

    var total_bytes: i64     = 0;
    var nm:          u8[>..] = [];
    var fnm:         u8[>..] = [];
    var ct:          u8[>..] = [];
    loop {
        pos += delim.len;
        if pos + 2 <= body.len && body[pos..pos + 2] == "--" { return true; }
        if pos + 2 > body.len || body[pos..pos + 2] != "\r\n" { return false; }
        pos += 2;

        let hdr_end = find_bytes(body, pos, "\r\n\r\n");
        if hdr_end < 0 { return false; }
        let hdrs = body[pos..hdr_end];
        let body_start = hdr_end + 4;

        let next_delim = find_bytes(body, body_start, delim[..]);
        if next_delim < body_start + 2 || body[next_delim - 2..next_delim] != "\r\n" { return false; }
        let pbody = body[body_start..next_delim - 2];

        total_bytes += pbody.len;
        if out.parts.len >= max_parts || total_bytes > max_total_bytes { return false; }

        nm.clear();
        fnm.clear();
        ct.clear();
        if !extract_quoted(hdrs, "name=", nm) { return false; }
        let _ = extract_quoted(hdrs, "filename=", fnm);
        let ctp = find_param_ci(hdrs, "content-type:");
        if ctp >= 0 {
            var cs = ctp;
            while cs < hdrs.len && hdrs[cs] == ' ' { cs += 1; }
            var ce = cs;
            while ce < hdrs.len && hdrs[ce] != '\r' && hdrs[ce] != '\n' { ce += 1; }
            ct.append(hdrs[cs..ce]);
        }

        let no = out.pool.len; out.pool.append(nm[..]);
        let fo = out.pool.len; out.pool.append(fnm[..]);
        let co = out.pool.len; out.pool.append(ct[..]);
        let bo = out.pool.len; out.pool.append(pbody);
        out.parts.push(Part {
            name_off: no, name_len: nm.len,
            file_off: fo, file_len: fnm.len,
            ct_off:   co, ct_len: ct.len,
            body_off: bo, body_len: pbody.len,
        });
        pos = next_delim;
    }
}
