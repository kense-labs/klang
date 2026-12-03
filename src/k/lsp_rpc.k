// Self-hosted LSP URI/path encoding, UTF-16/UTF-8 column conversions, and
// qualified identifier length scanning, migrated from src/lsp_rpc.h.

fn sh_hex_val(c: u8) -> i64 {
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'a' && c <= 'f' { return (c - 'a') + 10; }
    if c >= 'A' && c <= 'F' { return (c - 'A') + 10; }
    -1
}

fn sh_upper_hex_digit(n: u8) -> u8 {
    if n < 10 { return '0' + n; }
    'A' + (n - 10)
}

// Decodes a `file://` URI into a forward-slash path (matching src/lsp_rpc.h).
fn sh_lsp_path_of_uri(uri: const u8[:], out: u8[>..]&) {
    if !sh_starts_with(uri, "file://") {
        out.append(uri);
        return;
    }
    let p = uri[7..uri.len];
    var decoded: u8[>..] = [];
    var i:       i64     = 0;
    while i < p.len {
        if p[i] == '%' && i + 2 < p.len {
            let h1 = sh_hex_val(p[i + 1]);
            let h2 = sh_hex_val(p[i + 2]);
            if h1 >= 0 && h2 >= 0 {
                decoded.push((h1 * 16 + h2) as u8);
                i += 3;
                continue;
            }
        }
        decoded.push(p[i]);
        i += 1;
    }
    var start: i64 = 0;
    if decoded.len > 2 && decoded[0] == '/' && sh_is_alpha(decoded[1]) && decoded[2] == ':' {
        start = 1;
    }
    out.append(decoded[start..decoded.len]);
}

// Encodes a filesystem path as a `file://` URI matching VS Code conventions.
fn sh_lsp_uri_of_path(path: const u8[:], out: u8[>..]&) {
    var p: u8[>..] = [];
    for i in 0..path.len {
        let c = path[i];
        p.push(if c == '\\' { '/' } else { c });
    }
    if p.len > 1 && p[1] == ':' {
        p[0] = sh_to_lower(p[0]);
    }
    out.append("file://");
    if p.len == 0 || p[0] != '/' {
        out.push('/');
    }
    for i in 0..p.len {
        let c = p[i];
        if sh_is_alnum(c) || c == '-' || c == '.' || c == '_' || c == '~' || c == '/' {
            out.push(c);
        } else {
            out.push('%');
            out.push(sh_upper_hex_digit((c >> 4) & 0xF));
            out.push(sh_upper_hex_digit(c & 0xF));
        }
    }
}

fn sh_utf8_lead_len(c: u8) -> i64 {
    if c < 0xC0 { return 1; }
    if c < 0xE0 { return 2; }
    if c < 0xF0 { return 3; }
    4
}

fn sh_lsp_protocol_col(line: const u8[:], bytecol: i64, utf8_mode: bool) -> i64 {
    if utf8_mode {
        return if bytecol < line.len { bytecol } else { line.len };
    }
    var units: i64 = 0;
    var i:     i64 = 0;
    while i < bytecol && i < line.len {
        let len = sh_utf8_lead_len(line[i]);
        units += if len == 4 { 2 } else { 1 };
        i += len;
    }
    units
}

fn sh_lsp_byte_col(line: const u8[:], units: i64, utf8_mode: bool) -> i64 {
    if utf8_mode {
        var i = units;
        if i < 0 { i = 0; }
        if i > line.len { i = line.len; }
        while i > 0 && i < line.len && (line[i] & 0xC0) == 0x80 {
            i -= 1;
        }
        return i;
    }
    var i: i64 = 0;
    var u: i64 = 0;
    while u < units && i < line.len {
        let len = sh_utf8_lead_len(line[i]);
        u += if len == 4 { 2 } else { 1 };
        i += len;
    }
    i
}

fn sh_ident_len_at(text: const u8[:], pos: i64) -> i64 {
    if pos >= text.len || !sh_is_ident_start(text[pos]) { return 0; }
    var j = pos + 1;
    while j < text.len && sh_is_ident_cont(text[j]) { j += 1; }
    j - pos
}

// Length of a possibly qualified identifier (`ns::name`, `::name`) at `offset`.
fn sh_lsp_name_length_at(text: const u8[:], offset: i64) -> i64 {
    if offset < 0 || offset >= text.len { return 0; }
    var i = offset;
    if i + 2 <= text.len && text[i] == ':' && text[i + 1] == ':' {
        i += 2;
    }
    let n = sh_ident_len_at(text, i);
    if n == 0 { return 0; }
    i += n;
    while i + 2 <= text.len && text[i] == ':' && text[i + 1] == ':' {
        let next_n = sh_ident_len_at(text, i + 2);
        if next_n == 0 { break; }
        i += 2 + next_n;
    }
    i - offset
}
