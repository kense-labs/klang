// Pure-K RFC 2045 MIME types, media-type parameter parsing, and RFC 7578 `multipart/form-data`.
namespace mime;

import std;

fn to_lower(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return (c - 'A' + 'a') as! u8; }
    return c;
}

fn eq_icase(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if to_lower(a[i]) != to_lower(b[i]) { return false; }
    }
    return true;
}

fn trim_ows(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

// Map a file extension (with or without leading `.`) to its standard MIME type.
fn from_ext(ext: const u8[:]) -> const u8[:] {
    let e = if ext.len > 0 && ext[0] == '.' { ext[1..] } else { ext };
    if eq_icase(e, "html") || eq_icase(e, "htm") { return "text/html; charset=utf-8"; }
    if eq_icase(e, "css") { return "text/css; charset=utf-8"; }
    if eq_icase(e, "js") || eq_icase(e, "mjs") { return "text/javascript; charset=utf-8"; }
    if eq_icase(e, "json") { return "application/json"; }
    if eq_icase(e, "txt") || eq_icase(e, "log") { return "text/plain; charset=utf-8"; }
    if eq_icase(e, "xml") { return "application/xml"; }
    if eq_icase(e, "csv") { return "text/csv; charset=utf-8"; }
    if eq_icase(e, "toml") { return "application/toml"; }
    if eq_icase(e, "wasm") { return "application/wasm"; }
    if eq_icase(e, "svg") { return "image/svg+xml"; }
    if eq_icase(e, "png") { return "image/png"; }
    if eq_icase(e, "jpg") || eq_icase(e, "jpeg") { return "image/jpeg"; }
    if eq_icase(e, "webp") { return "image/webp"; }
    if eq_icase(e, "gif") { return "image/gif"; }
    if eq_icase(e, "pdf") { return "application/pdf"; }
    if eq_icase(e, "gz") { return "application/gzip"; }
    if eq_icase(e, "tar") { return "application/x-tar"; }
    if eq_icase(e, "zip") { return "application/zip"; }
    if eq_icase(e, "woff2") { return "font/woff2"; }
    if eq_icase(e, "mp4") { return "video/mp4"; }
    if eq_icase(e, "mp3") { return "audio/mpeg"; }
    return "application/octet-stream";
}

// Parse media type and look up a parameter (e.g. `boundary`, `charset`, `name`, `filename`).
// Writes lowercased base media type to `type_out` and matching parameter value (if `param_key` non-empty) to `param_val_out`.
// Returns true if the base media type is syntactically valid (contains a single `/`, or if `allow_bare` is false).
fn parse_header_param(header: const u8[:], type_out: u8[>..]&, param_key: const u8[:], param_val_out: u8[>..]&) -> bool {
    type_out.clear();
    param_val_out.clear();
    var i: i64 = 0;
    while i < header.len && header[i] != ';' { i += 1; }
    let base = trim_ows(header[..i]);
    if base.len == 0 { return false; }
    for k in base.len { type_out.push(to_lower(base[k])); }

    if param_key.len == 0 { return true; }
    while i < header.len {
        i += 1; // skip ';'
        while i < header.len && (header[i] == ' ' || header[i] == '\t') { i += 1; }
        let ks = i;
        while i < header.len && header[i] != '=' && header[i] != ';' { i += 1; }
        let key = trim_ows(header[ks..i]);
        if i >= header.len || header[i] != '=' { continue; }
        i += 1; // skip '='
        while i < header.len && (header[i] == ' ' || header[i] == '\t') { i += 1; }

        var val_buf: u8[>..] = [];
        if i < header.len && header[i] == '"' {
            i += 1;
            while i < header.len && header[i] != '"' {
                if header[i] == '\\' && i + 1 < header.len { i += 1; }
                val_buf.push(header[i]);
                i += 1;
            }
            if i < header.len { i += 1; }
            while i < header.len && header[i] != ';' { i += 1; }
        } else {
            let vs = i;
            while i < header.len && header[i] != ';' { i += 1; }
            val_buf.append(trim_ows(header[vs..i]));
        }
        if eq_icase(key, param_key) {
            param_val_out.clear();
            param_val_out.append(val_buf[..]);
            return true;
        }
    }
    return false;
}

// Parse RFC 2045 Content-Type header (requires `type/subtype`).
fn parse_media_type(header: const u8[:], mime_out: u8[>..]&, param_key: const u8[:], param_val_out: u8[>..]&) -> bool {
    let found = parse_header_param(header, mime_out, param_key, param_val_out);
    var slash: i64 = -1;
    for i in mime_out.len {
        if mime_out[i] == '/' { slash = i; break; }
    }
    if slash <= 0 || slash + 1 >= mime_out.len { return false; }
    return found;
}

// ---- RFC 7578 `multipart/form-data` writer & streaming reader ----

root struct MultipartPart {
    name:         u8[>..],
    filename:     u8[>..],
    content_type: u8[>..],
    data:         u8[>..],
}

fn append_quoted(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for i in s.len {
        let c = s[i];
        if c == '"' || c == '\\' { out.push('\\'); }
        if c != '\r' && c != '\n' { out.push(c); }
    }
    out.push('"');
}

fn multipart_append_field(out: u8[>..]&, boundary: const u8[:], name: const u8[:], value: const u8[:]) {
    out.append("--");
    out.append(boundary);
    out.append("\r\nContent-Disposition: form-data; name=");
    append_quoted(out, name);
    out.append("\r\n\r\n");
    out.append(value);
    out.append("\r\n");
}

fn multipart_append_file(out: u8[>..]&, boundary: const u8[:], name: const u8[:],
                         filename: const u8[:], content_type: const u8[:], data: const u8[:]) {
    out.append("--");
    out.append(boundary);
    out.append("\r\nContent-Disposition: form-data; name=");
    append_quoted(out, name);
    out.append("; filename=");
    append_quoted(out, filename);
    out.append("\r\nContent-Type: ");
    out.append(content_type);
    out.append("\r\n\r\n");
    out.append(data);
    out.append("\r\n");
}

fn multipart_finish(out: u8[>..]&, boundary: const u8[:]) {
    out.append("--");
    out.append(boundary);
    out.append("--\r\n");
}

fn find_bytes(hay: const u8[:], from: i64, needle: const u8[:]) -> i64 {
    if needle.len == 0 || from < 0 || from + needle.len > hay.len { return -1; }
    var i = from;
    let last = hay.len - needle.len;
    while i <= last {
        var ok = true;
        for j in needle.len {
            if hay[i + j] != needle[j] { ok = false; break; }
        }
        if ok { return i; }
        i += 1;
    }
    return -1;
}

// Parse the next part from a `multipart/form-data` body. Initialize `pos = 0` before first call.
fn multipart_next(body: const u8[:], boundary: const u8[:], pos: i64&, part: MultipartPart&) -> bool {
    if boundary.len == 0 { return false; }
    var dash_b: u8[>..] = [];
    dash_b.append("--");
    dash_b.append(boundary);

    var cur = pos;
    if cur == 0 {
        let first = find_bytes(body, 0, dash_b[..]);
        if first < 0 { return false; }
        cur = first + dash_b.len;
    }
    if cur + 2 <= body.len && body[cur] == '-' && body[cur + 1] == '-' { return false; }
    if cur + 2 <= body.len && body[cur] == '\r' && body[cur + 1] == '\n' { cur += 2; }
    else if cur < body.len && body[cur] == '\n' { cur += 1; }
    else { return false; }

    part.name.clear();
    part.filename.clear();
    part.content_type.clear();
    part.data.clear();

    // Parse part headers until blank line.
    while cur < body.len {
        let ls = cur;
        var le = cur;
        while le < body.len && body[le] != '\n' { le += 1; }
        var te = le;
        if te > ls && body[te - 1] == '\r' { te -= 1; }
        cur = if le < body.len { le + 1 } else { le };
        if te == ls { break; }

        let line = body[ls..te];
        var colon: i64 = -1;
        for k in line.len { if line[k] == ':' { colon = k; break; } }
        if colon > 0 {
            let hname = trim_ows(line[..colon]);
            let hval = trim_ows(line[colon + 1..]);
            if eq_icase(hname, "Content-Disposition") {
                var disp: u8[>..] = [];
                let _ = parse_header_param(hval, disp, "name", part.name);
                let _ = parse_header_param(hval, disp, "filename", part.filename);
            } else if eq_icase(hname, "Content-Type") {
                part.content_type.clear();
                part.content_type.append(hval);
            }
        }
    }

    var delim: u8[>..] = [];
    delim.append("\r\n");
    delim.append(dash_b[..]);
    var next_b = find_bytes(body, cur, delim[..]);
    var trim_len: i64 = 2;
    if next_b < 0 {
        delim.clear();
        delim.push('\n');
        delim.append(dash_b[..]);
        next_b = find_bytes(body, cur, delim[..]);
        trim_len = 1;
    }
    if next_b < 0 { return false; }

    part.data.append(body[cur..next_b]);
    pos = next_b + trim_len + dash_b.len;
    return true;
}
