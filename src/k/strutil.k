// Shared byte-slice, ASCII, integer, and JSON formatting helpers for the
// self-hosted K toolchain modules under src/k/.

fn sh_bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    a == b
}

fn sh_starts_with(s: const u8[:], prefix: const u8[:]) -> bool {
    s.len >= prefix.len && s[0..prefix.len] == prefix
}

fn sh_ends_with(s: const u8[:], suffix: const u8[:]) -> bool {
    s.len >= suffix.len && s[(s.len - suffix.len)..s.len] == suffix
}

fn sh_find_byte(s: const u8[:], from: i64, ch: u8) -> i64
    ensures in_range: result >= -1 && result < s.len
{
    var i: i64 = if from < 0 { 0 } else { from };
    while i < s.len
        invariant 0 <= i
        decreases s.len - i
    {
        if s[i] == ch { return i; }
        i += 1;
    }
    return -1;
}

fn sh_rfind_byte(s: const u8[:], ch: u8) -> i64 {
    var i = s.len - 1;
    while i >= 0 {
        if s[i] == ch { return i; }
        i -= 1;
    }
    -1
}

fn sh_find_sub(s: const u8[:], from: i64, needle: const u8[:]) -> i64
    ensures in_range: result >= -1 && result <= s.len
{
    let raw_start: i64 = if from < 0 { 0 } else { from };
    let nlen = needle.len;
    if nlen == 0 {
        if raw_start <= s.len { return raw_start; }
        return -1;
    }
    if nlen > s.len { return -1; }
    let start: i64 = if raw_start > s.len { s.len } else { raw_start };
    let limit = s.len - nlen;
    let b0 = needle[0];
    var i: i64 = start;
    if nlen == 1 {
        while i <= limit
            invariant 0 <= i && i <= s.len
            decreases s.len - i
        {
            if s[i] == b0 { return i; }
            i += 1;
        }
        return -1;
    }
    let last = nlen - 1;
    let b1 = needle[last];
    while i <= limit
        invariant 0 <= i && i <= s.len
        decreases s.len - i
    {
        var matched = true;
        var j: i64 = 0;
        while j < nlen
            invariant 0 <= j && j <= nlen
            decreases nlen - j
        {
            if s[i + j] != needle[j] { matched = false; break; }
            j += 1;
        }
        if s[i] == b0 && s[i + last] == b1 && matched {
            return i;
        }
        i += 1;
    }
    return -1;
}

fn sh_contains(s: const u8[:], needle: const u8[:]) -> bool {
    sh_find_sub(s, 0, needle) >= 0
}

fn sh_is_space(c: u8) -> bool {
    c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == 11 || c == 12
}

fn sh_is_digit(c: u8) -> bool {
    c >= '0' && c <= '9'
}

fn sh_is_alpha(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

fn sh_is_alnum(c: u8) -> bool {
    sh_is_alpha(c) || sh_is_digit(c)
}

fn sh_to_upper(c: u8) -> u8 {
    if c >= 'a' && c <= 'z' { return c - 32; }
    c
}

fn sh_to_lower(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn sh_trim_bounds(s: const u8[:]) -> i64, i64 {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && sh_is_space(s[a]) { a += 1; }
    while b > a && sh_is_space(s[b - 1]) { b -= 1; }
    return a, b;
}

fn sh_append_spaces(out: u8[>..]&, count: i64) {
    let sp64 = "                                                                ";
    var rem = count;
    while rem >= 64 {
        out.append(sp64);
        rem -= 64;
    }
    if rem > 0 {
        out.append(sp64[0..rem]);
    }
}

fn sh_append_char_n(out: u8[>..]&, ch: u8, count: i64) {
    for _ in 0..count {
        out.push(ch);
    }
}

fn sh_append_u64(out: u8[>..]&, v: u64) {
    var buf: u8[24];
    var i:   i64 = 24;
    var uv = v;
    if uv == 0 {
        out.push('0');
        return;
    }
    while uv > 0 {
        i -= 1;
        buf[i] = ('0' + ((uv % 10) as u8));
        uv /= 10;
    }
    out.append(buf[i..24]);
}

fn sh_append_u64(out: u8[>..<]&, v: u64) {
    var buf: u8[24];
    var i:   i64 = 24;
    var uv = v;
    if uv == 0 {
        out.push('0');
        return;
    }
    while uv > 0 {
        i -= 1;
        buf[i] = ('0' + ((uv % 10) as u8));
        uv /= 10;
    }
    out.append(buf[i..24]);
}

fn sh_append_i64(out: u8[>..]&, v: i64) {
    var buf: u8[24];
    var i:   i64 = 24;
    let neg = v < 0;
    var uv: u64 = if neg { 0 - (v as! u64) } else { v as! u64 };
    if uv == 0 {
        out.push('0');
        return;
    }
    while uv > 0 {
        i -= 1;
        buf[i] = ('0' + ((uv % 10) as u8));
        uv /= 10;
    }
    if neg {
        i -= 1;
        buf[i] = '-';
    }
    out.append(buf[i..24]);
}

fn sh_append_i64(out: u8[>..<]&, v: i64) {
    var buf: u8[24];
    var i:   i64 = 24;
    let neg = v < 0;
    var uv: u64 = if neg { 0 - (v as! u64) } else { v as! u64 };
    if uv == 0 {
        out.push('0');
        return;
    }
    while uv > 0 {
        i -= 1;
        buf[i] = ('0' + ((uv % 10) as u8));
        uv /= 10;
    }
    if neg {
        i -= 1;
        buf[i] = '-';
    }
    out.append(buf[i..24]);
}

fn sh_hex_digit(n: u8) -> u8 {
    if n < 10 { return '0' + n; }
    'a' + (n - 10)
}

// Returns the byte length (1..4) of a valid UTF-8 sequence at `s[i]`, or 0 if invalid.
fn sh_utf8_seq_len(s: const u8[:], i: i64) -> i64 {
    let b0 = s[i];
    if b0 < 0x80 { return 1; }
    if b0 >= 0xC2 && b0 <= 0xDF {
        if i + 1 < s.len && (s[i + 1] & 0xC0) == 0x80 { return 2; }
        return 0;
    }
    if b0 >= 0xE0 && b0 <= 0xEF {
        if i + 2 >= s.len { return 0; }
        let b1 = s[i + 1];
        let b2 = s[i + 2];
        if (b2 & 0xC0) != 0x80 { return 0; }
        if b0 == 0xE0 {
            if b1 >= 0xA0 && b1 <= 0xBF { return 3; }
            return 0;
        }
        if b0 == 0xED {
            if b1 >= 0x80 && b1 <= 0x9F { return 3; }
            return 0;
        }
        if (b1 & 0xC0) == 0x80 { return 3; }
        return 0;
    }
    if b0 >= 0xF0 && b0 <= 0xF4 {
        if i + 3 >= s.len { return 0; }
        let b1 = s[i + 1];
        let b2 = s[i + 2];
        let b3 = s[i + 3];
        if (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 { return 0; }
        if b0 == 0xF0 {
            if b1 >= 0x90 && b1 <= 0xBF { return 4; }
            return 0;
        }
        if b0 == 0xF4 {
            if b1 >= 0x80 && b1 <= 0x8F { return 4; }
            return 0;
        }
        if (b1 & 0xC0) == 0x80 { return 4; }
        return 0;
    }
    0
}

// Appends `s` encoded as a JSON string literal (matching src/json.h JsonQuote,
// including replacing invalid UTF-8 bytes with `\ufffd`).
fn sh_append_json_quoted(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    var i: i64 = 0;
    while i < s.len {
        let c = s[i];
        if c >= 0x80 {
            let n = sh_utf8_seq_len(s, i);
            if n == 0 {
                out.append("\\ufffd");
                i += 1;
            } else {
                out.append(s[i..(i + n)]);
                i += n;
            }
            continue;
        }
        if c == '"' {
            out.append("\\\"");
        } else if c == '\\' {
            out.append("\\\\");
        } else if c == 8 {
            out.append("\\b");
        } else if c == 12 {
            out.append("\\f");
        } else if c == '\n' {
            out.append("\\n");
        } else if c == '\r' {
            out.append("\\r");
        } else if c == '\t' {
            out.append("\\t");
        } else if c < 0x20 {
            out.append("\\u00");
            out.push(sh_hex_digit((c >> 4) & 0xF));
            out.push(sh_hex_digit(c & 0xF));
        } else {
            out.push(c);
        }
        i += 1;
    }
    out.push('"');
}

// Parses an unsigned decimal integer in [0, UINT64_MAX] with checked overflow.
fn sh_parse_u64_dec(s: const u8[:]) -> bool, u64 {
    if s.len == 0 || s.len > 20 { return false, 0; }
    var acc: u64 = 0;
    let max_div10: u64 = 1844674407370955161;
    let max_mod10: u64 = 5;
    for i in 0..s.len {
        let c = s[i];
        if !sh_is_digit(c) { return false, 0; }
        let d = (c - '0') as u64;
        if acc > max_div10 || (acc == max_div10 && d > max_mod10) {
            return false, 0;
        }
        acc = acc * 10 + d;
    }
    return true, acc;
}

// Looks up `key` in a NUL-delimited `key\0val\0...` flat buffer.
fn sh_kv_lookup(kv: const u8[:], key: const u8[:]) -> bool, i64, i64 {
    var pos: i64 = 0;
    while pos < kv.len {
        let k_end = sh_find_byte(kv, pos, 0);
        if k_end < 0 { break; }
        let v_start = k_end + 1;
        let v_end = sh_find_byte(kv, v_start, 0);
        if v_end < 0 { break; }
        if sh_bytes_eq(kv[pos..k_end], key) {
            return true, v_start, v_end;
        }
        pos = v_end + 1;
    }
    return false, 0, 0;
}

// Flat NUL-delimited record cursor used to decode structured inputs from C++.
struct ShCursor {
    pos: i64 = 0,
}

fn sh_cur_str(buf: const u8[:], cur: ShCursor&) -> i64, i64 {
    if cur.pos >= buf.len { return buf.len, buf.len; }
    let start = cur.pos;
    var end = sh_find_byte(buf, start, 0);
    if end < 0 {
        cur.pos = buf.len;
        return start, buf.len;
    }
    cur.pos = end + 1;
    return start, end;
}

fn sh_parse_i64_dec(s: const u8[:]) -> i64 {
    if s.len == 0 { return 0; }
    var neg = false;
    var i: i64 = 0;
    if s[0] == '-' {
        neg = true;
        i = 1;
    }
    var acc: i64 = 0;
    while i < s.len {
        let c = s[i];
        if !sh_is_digit(c) { break; }
        acc = acc * 10 + (c - '0');
        i += 1;
    }
    if neg { return -acc; }
    acc
}

fn sh_cur_i64(buf: const u8[:], cur: ShCursor&) -> i64 {
    let a, b = sh_cur_str(buf, cur);
    sh_parse_i64_dec(buf[a..b])
}

fn sh_cur_u64(buf: const u8[:], cur: ShCursor&) -> u64 {
    let a, b = sh_cur_str(buf, cur);
    let ok, v = sh_parse_u64_dec(buf[a..b]);
    if ok { v } else { 0 }
}

fn sh_append_pad_left(out: u8[>..]&, s: const u8[:], width: i64) {
    if s.len < width { sh_append_spaces(out, width - s.len); }
    out.append(s);
}

fn sh_append_pad_right(out: u8[>..]&, s: const u8[:], width: i64) {
    out.append(s);
    if s.len < width { sh_append_spaces(out, width - s.len); }
}

fn sh_json_key(out: u8[>..]&, comma: bool, key: const u8[:]) {
    if comma { out.push(','); }
    sh_append_json_quoted(out, key);
    out.push(':');
}

fn sh_json_member_str(out: u8[>..]&, comma: bool, key: const u8[:], val: const u8[:]) {
    sh_json_key(out, comma, key);
    sh_append_json_quoted(out, val);
}

fn sh_json_member_i64(out: u8[>..]&, comma: bool, key: const u8[:], val: i64) {
    sh_json_key(out, comma, key);
    sh_append_i64(out, val);
}

fn sh_json_member_bool(out: u8[>..]&, comma: bool, key: const u8[:], val: bool) {
    sh_json_key(out, comma, key);
    if val { out.append("true"); } else { out.append("false"); }
}
