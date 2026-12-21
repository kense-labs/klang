// The K standard library: `text.scanner` — zero-allocation streaming cursor
// scanner with line/column tracking for lexers and DSL parsers.

namespace scanner;

import std;

struct Scanner {
    src:  const u8[:],
    pos:  i64 = 0,
    line: i64 = 1,
    col:  i64 = 1,
}

fn scan_remaining(pos: i64, total: i64) -> i64
    requires 0 <= pos && pos <= total
    ensures rem_exact: result == total - pos && result >= 0
{
    return total - pos;
}

fn new(src: const u8[:]) -> Scanner { return Scanner { src: src, .. }; }
fn eof(s: const Scanner&) -> bool { return s.pos >= s.src.len; }
fn remaining(s: const Scanner&) -> i64 { return scan_remaining(s.pos, s.src.len); }

fn peek(s: const Scanner&) -> u8 {
    if s.pos >= s.src.len { return 0; }
    return s.src[s.pos];
}

fn advance(s: Scanner&) -> u8 {
    if s.pos >= s.src.len { return 0; }
    let ch = s.src[s.pos];
    s.pos += 1;
    if ch == '\n' {
        s.line += 1;
        s.col = 1;
    } else {
        s.col += 1;
    }
    return ch;
}

fn is_ws(c: u8) -> bool { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }

fn is_ident_start(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
}

fn is_ident_cont(c: u8) -> bool {
    return is_ident_start(c) || (c >= '0' && c <= '9');
}

fn skip_ws(s: Scanner&) -> i64 {
    let start = s.pos;
    while !eof(s) && is_ws(peek(s)) { let _ = advance(s); }
    return s.pos - start;
}

fn eat_char(s: Scanner&, ch: u8) -> bool {
    if eof(s) || peek(s) != ch { return false; }
    let _ = advance(s);
    return true;
}

fn eat_prefix(s: Scanner&, pref: const u8[:]) -> bool {
    if pref.len > remaining(s) { return false; }
    for i in pref.len {
        if s.src[s.pos + i] != pref[i] { return false; }
    }
    for _ in pref.len { let _ = advance(s); }
    return true;
}

fn take_ident(s: Scanner&) -> const u8[:] {
    let start = s.pos;
    if eof(s) || !is_ident_start(peek(s)) { return s.src[start..start]; }
    let _ = advance(s);
    while !eof(s) && is_ident_cont(peek(s)) { let _ = advance(s); }
    return s.src[start..s.pos];
}

fn take_int(s: Scanner&) -> i64, bool {
    let saved_pos = s.pos;
    let saved_line = s.line;
    let saved_col = s.col;
    var neg = false;
    if !eof(s) && peek(s) == '-' {
        neg = true;
        let _ = advance(s);
    }
    if eof(s) || peek(s) < '0' || peek(s) > '9' {
        s.pos = saved_pos;
        s.line = saved_line;
        s.col = saved_col;
        return 0, false;
    }
    var acc: i64 = 0;
    while !eof(s) && peek(s) >= '0' && peek(s) <= '9' {
        let d: i64 = advance(s) - '0';
        acc = acc * 10 + d;
    }
    return if neg { -acc } else { acc }, true;
}

fn take_until(s: Scanner&, delim: u8) -> const u8[:] {
    let start = s.pos;
    while !eof(s) && peek(s) != delim { let _ = advance(s); }
    return s.src[start..s.pos];
}
