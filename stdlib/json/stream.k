// The K standard library: `json.stream` — zero-copy O(1)-memory RFC 8259
// streaming pull JSON tokenizer (`MAX_DEPTH = 64`), string unescaper,
// `skip_value`, and NDJSON line iterator.

namespace json_stream;

import std;

const MAX_DEPTH: i32 = 64;

const TOK_EOF:       i32 = 0;
const TOK_OBJ_START: i32 = 1;
const TOK_OBJ_END:   i32 = 2;
const TOK_ARR_START: i32 = 3;
const TOK_ARR_END:   i32 = 4;
const TOK_KEY:       i32 = 5;
const TOK_STRING:    i32 = 6;
const TOK_NUMBER:    i32 = 7;
const TOK_BOOL:      i32 = 8;
const TOK_NULL:      i32 = 9;
const TOK_ERROR:     i32 = -1;

// Container expectation states stored in the bounded depth stack.
const CTX_OBJ_FIRST: i32 = 1; // expecting key or '}'
const CTX_OBJ_COLON: i32 = 2; // key just read; expecting ':' then value
const CTX_OBJ_NEXT:  i32 = 3; // value just read; expecting ',' or '}'
const CTX_ARR_FIRST: i32 = 4; // expecting value or ']'
const CTX_ARR_NEXT:  i32 = 5; // value just read; expecting ',' or ']'

struct Token {
    kind:     i32  = TOK_EOF,
    start:    i64  = 0,
    end:      i64  = 0,
    bool_val: bool = false,
}

struct Reader {
    pos:      i64     = 0,
    depth:    i32     = 0,
    root_end: bool    = false,
    ctx:      i32[64] = [0; 64],
}

fn reader_new() -> Reader { return Reader { .. }; }

fn token_slice(tok: Token, src: const u8[:]) -> const u8[:] {
    return src[tok.start..tok.end];
}

fn is_ws(c: u8) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r';
}

fn skip_ws(r: Reader&, src: const u8[:]) {
    while r.pos < src.len && is_ws(src[r.pos]) { r.pos += 1; }
}

fn hex_nibble(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0') as i32; }
    if c >= 'a' && c <= 'f' { return 10 + ((c - 'a') as i32); }
    if c >= 'A' && c <= 'F' { return 10 + ((c - 'A') as i32); }
    return -1;
}

fn scan_string_end(src: const u8[:], start: i64) -> i64 {
    // `start` points at opening '"'
    var p = start + 1;
    while p < src.len {
        let c = src[p];
        if c == '"' { return p + 1; }
        if c < 0x20 { return -1; }
        if c == '\\' {
            p += 1;
            if p >= src.len { return -1; }
            let e = src[p];
            if e == '"' || e == '\\' || e == '/' || e == 'b' || e == 'f' || e == 'n' || e == 'r' || e == 't' {
                p += 1;
            } else if e == 'u' {
                if p + 4 >= src.len { return -1; }
                for k in 1..5 {
                    if hex_nibble(src[p + k]) < 0 { return -1; }
                }
                p += 5;
            } else {
                return -1;
            }
        } else {
            p += 1;
        }
    }
    return -1;
}

fn scan_number_end(src: const u8[:], start: i64) -> i64 {
    var p = start;
    if p < src.len && src[p] == '-' { p += 1; }
    if p >= src.len { return -1; }
    if src[p] == '0' {
        p += 1;
        if p < src.len && src[p] >= '0' && src[p] <= '9' { return -1; } // RFC 8259 forbids leading zeros
    } else if src[p] >= '1' && src[p] <= '9' {
        while p < src.len && src[p] >= '0' && src[p] <= '9' { p += 1; }
    } else {
        return -1;
    }
    if p < src.len && src[p] == '.' {
        p += 1;
        let f0 = p;
        while p < src.len && src[p] >= '0' && src[p] <= '9' { p += 1; }
        if p == f0 { return -1; }
    }
    if p < src.len && (src[p] == 'e' || src[p] == 'E') {
        p += 1;
        if p < src.len && (src[p] == '+' || src[p] == '-') { p += 1; }
        let e0 = p;
        while p < src.len && src[p] >= '0' && src[p] <= '9' { p += 1; }
        if p == e0 { return -1; }
    }
    return p;
}

fn mark_value_done(r: Reader&) {
    if r.depth == 0 {
        r.root_end = true;
    } else {
        let top = r.depth - 1;
        if r.ctx[top] == CTX_OBJ_COLON {
            r.ctx[top] = CTX_OBJ_NEXT;
        } else if r.ctx[top] == CTX_ARR_FIRST {
            r.ctx[top] = CTX_ARR_NEXT;
        }
    }
}

fn next_token(r: Reader&, src: const u8[:]) -> Token {
    skip_ws(r, src);
    if r.depth == 0 && r.root_end {
        if r.pos < src.len { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
        return Token { kind: TOK_EOF, start: r.pos, end: r.pos };
    }
    if r.pos >= src.len {
        return Token { kind: if r.depth == 0 { TOK_ERROR } else { TOK_ERROR }, start: r.pos, end: r.pos };
    }

    // Handle structural separators and closing delimiters when inside a container.
    if r.depth > 0 {
        let top = r.depth - 1;
        let st = r.ctx[top];
        if st == CTX_OBJ_FIRST {
            if src[r.pos] == '}' {
                let s = r.pos;
                r.pos += 1;
                r.depth -= 1;
                mark_value_done(r);
                return Token { kind: TOK_OBJ_END, start: s, end: r.pos };
            }
            if src[r.pos] != '"' { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
            let end = scan_string_end(src, r.pos);
            if end < 0 { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
            let tok = Token { kind: TOK_KEY, start: r.pos + 1, end: end - 1 };
            r.pos = end;
            r.ctx[top] = CTX_OBJ_COLON;
            return tok;
        } else if st == CTX_OBJ_COLON {
            if src[r.pos] != ':' { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
            r.pos += 1;
            skip_ws(r, src);
            if r.pos >= src.len { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
        } else if st == CTX_OBJ_NEXT {
            if src[r.pos] == '}' {
                let s = r.pos;
                r.pos += 1;
                r.depth -= 1;
                mark_value_done(r);
                return Token { kind: TOK_OBJ_END, start: s, end: r.pos };
            }
            if src[r.pos] != ',' { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
            r.pos += 1;
            skip_ws(r, src);
            if r.pos >= src.len || src[r.pos] != '"' { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
            let end = scan_string_end(src, r.pos);
            if end < 0 { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
            let tok = Token { kind: TOK_KEY, start: r.pos + 1, end: end - 1 };
            r.pos = end;
            r.ctx[top] = CTX_OBJ_COLON;
            return tok;
        } else if st == CTX_ARR_FIRST {
            if src[r.pos] == ']' {
                let s = r.pos;
                r.pos += 1;
                r.depth -= 1;
                mark_value_done(r);
                return Token { kind: TOK_ARR_END, start: s, end: r.pos };
            }
        } else if st == CTX_ARR_NEXT {
            if src[r.pos] == ']' {
                let s = r.pos;
                r.pos += 1;
                r.depth -= 1;
                mark_value_done(r);
                return Token { kind: TOK_ARR_END, start: s, end: r.pos };
            }
            if src[r.pos] != ',' { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
            r.pos += 1;
            skip_ws(r, src);
            if r.pos >= src.len { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
        }
    }

    // Parse a JSON value at `r.pos`.
    let c = src[r.pos];
    if c == '{' {
        if r.depth >= MAX_DEPTH { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
        let s = r.pos;
        r.pos += 1;
        r.ctx[r.depth] = CTX_OBJ_FIRST;
        r.depth += 1;
        return Token { kind: TOK_OBJ_START, start: s, end: r.pos };
    }
    if c == '[' {
        if r.depth >= MAX_DEPTH { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
        let s = r.pos;
        r.pos += 1;
        r.ctx[r.depth] = CTX_ARR_FIRST;
        r.depth += 1;
        return Token { kind: TOK_ARR_START, start: s, end: r.pos };
    }
    if c == '"' {
        let end = scan_string_end(src, r.pos);
        if end < 0 { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
        let tok = Token { kind: TOK_STRING, start: r.pos + 1, end: end - 1 };
        r.pos = end;
        mark_value_done(r);
        return tok;
    }
    if c == 't' && r.pos + 4 <= src.len && src[r.pos..r.pos + 4] == "true" {
        let s = r.pos;
        r.pos += 4;
        mark_value_done(r);
        return Token { kind: TOK_BOOL, start: s, end: r.pos, bool_val: true };
    }
    if c == 'f' && r.pos + 5 <= src.len && src[r.pos..r.pos + 5] == "false" {
        let s = r.pos;
        r.pos += 5;
        mark_value_done(r);
        return Token { kind: TOK_BOOL, start: s, end: r.pos, bool_val: false };
    }
    if c == 'n' && r.pos + 4 <= src.len && src[r.pos..r.pos + 4] == "null" {
        let s = r.pos;
        r.pos += 4;
        mark_value_done(r);
        return Token { kind: TOK_NULL, start: s, end: r.pos };
    }
    if c == '-' || (c >= '0' && c <= '9') {
        let end = scan_number_end(src, r.pos);
        if end < 0 { return Token { kind: TOK_ERROR, start: r.pos, end: r.pos }; }
        let tok = Token { kind: TOK_NUMBER, start: r.pos, end: end };
        r.pos = end;
        mark_value_done(r);
        return tok;
    }
    return Token { kind: TOK_ERROR, start: r.pos, end: r.pos };
}

// Skip the next complete JSON value (scalar, object, or nested array) in O(1) memory.
fn skip_value(r: Reader&, src: const u8[:]) -> bool {
    let first = next_token(r, src);
    if first.kind == TOK_ERROR || first.kind == TOK_EOF { return false; }
    if first.kind != TOK_OBJ_START && first.kind != TOK_ARR_START { return true; }
    let target_depth = r.depth - 1;
    while r.depth > target_depth {
        let t = next_token(r, src);
        if t.kind == TOK_ERROR || t.kind == TOK_EOF { return false; }
    }
    return true;
}

fn append_utf8_cp(out: u8[>..]&, cp: i32) {
    if cp < 0x80 {
        out.push(cp as! u8);
    } else if cp < 0x800 {
        out.push((0xc0 | (cp >> 6)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else if cp < 0x10000 {
        out.push((0xe0 | (cp >> 12)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    } else {
        out.push((0xf0 | (cp >> 18)) as! u8);
        out.push((0x80 | ((cp >> 12) & 0x3f)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3f)) as! u8);
        out.push((0x80 | (cp & 0x3f)) as! u8);
    }
}

fn parse_hex4(s: const u8[:], pos: i64) -> i32 {
    if pos + 4 > s.len { return -1; }
    var v: i32 = 0;
    for i in 4 {
        let h = hex_nibble(s[pos + i]);
        if h < 0 { return -1; }
        v = (v << 4) | h;
    }
    return v;
}

// Decode a raw JSON string token payload (between quotes) into UTF-8 `out`, handling UTF-16 surrogate pairs.
fn unescape_string(raw: const u8[:], out: u8[>..]&) -> bool {
    var p: i64 = 0;
    while p < raw.len {
        let c = raw[p];
        if c != '\\' {
            out.push(c);
            p += 1;
            continue;
        }
        p += 1;
        if p >= raw.len { return false; }
        let e = raw[p];
        p += 1;
        if e == '"' || e == '\\' || e == '/' { out.push(e); }
        else if e == 'b' { out.push(0x08); }
        else if e == 'f' { out.push(0x0c); }
        else if e == 'n' { out.push('\n'); }
        else if e == 'r' { out.push('\r'); }
        else if e == 't' { out.push('\t'); }
        else if e == 'u' {
            let hi = parse_hex4(raw, p);
            if hi < 0 { return false; }
            p += 4;
            if hi >= 0xd800 && hi <= 0xdbff {
                if p + 6 > raw.len || raw[p] != '\\' || raw[p + 1] != 'u' { return false; }
                let lo = parse_hex4(raw, p + 2);
                if lo < 0xdc00 || lo > 0xdfff { return false; }
                p += 6;
                let cp = 0x10000 + ((hi - 0xd800) << 10) + (lo - 0xdc00);
                append_utf8_cp(out, cp);
            } else if hi >= 0xdc00 && hi <= 0xdfff {
                return false;
            } else {
                append_utf8_cp(out, hi);
            }
        } else {
            return false;
        }
    }
    return true;
}

// Iterate non-empty lines from an NDJSON stream (`pos` updated in place).
fn ndjson_next(src: const u8[:], pos: i64&) -> const u8[:], bool {
    while pos < src.len {
        var end = pos;
        while end < src.len && src[end] != '\n' { end += 1; }
        var lend = end;
        if lend > pos && src[lend - 1] == '\r' { lend -= 1; }
        let line = src[pos..lend];
        pos = if end < src.len { end + 1 } else { src.len };
        if line.len > 0 { return line, true; }
    }
    return "", false;
}
