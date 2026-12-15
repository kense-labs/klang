// The K standard library: `text.case`: Acronym-aware identifier case conversion
// (`snake_case`, `SCREAMING_SNAKE_CASE`, `kebab-case`, `camelCase`, `PascalCase`, `Title Case`).

namespace text_case;

import std;

fn is_upper(c: u8) -> bool { return c >= 'A' && c <= 'Z'; }
fn is_lower(c: u8) -> bool { return c >= 'a' && c <= 'z'; }
fn is_digit(c: u8) -> bool { return c >= '0' && c <= '9'; }
fn is_alnum(c: u8) -> bool { return is_upper(c) || is_lower(c) || is_digit(c); }
fn to_lower(c: u8) -> u8 { return if is_upper(c) { c - 'A' + 'a' } else { c }; }
fn to_upper(c: u8) -> u8 { return if is_lower(c) { c - 'a' + 'A' } else { c }; }

struct Word {
    start: i64 = 0,
    end:   i64 = 0,
}

// Split `s` into identifier words handling separators, camelCase, and acronyms
// (e.g. "HTTPServer" -> ["HTTP", "Server"], "userID2" -> ["user", "ID2"]).
fn split_words(s: const u8[:], words: Word[>..]&) {
    var i: i64 = 0;
    while i < s.len {
        while i < s.len && !is_alnum(s[i]) { i += 1; }
        if i >= s.len { break; }
        let start = i;
        i += 1;
        while i < s.len && is_alnum(s[i]) {
            let prev = s[i - 1];
            let cur = s[i];
            // Boundary: lower/digit -> UPPER (e.g. fooBar, v2Api).
            if (is_lower(prev) || is_digit(prev)) && is_upper(cur) { break; }
            // Boundary: ACRONYM -> Word (e.g. HTTPServer splits before 'S').
            if is_upper(prev) && is_upper(cur) && i + 1 < s.len && is_lower(s[i + 1]) { break; }
            i += 1;
        }
        words.push(Word { start: start, end: i });
    }
}

fn emit_delimited(s: const u8[:], sep: u8, upper: bool, out: u8[>..]&) {
    var words: Word[>..] = [];
    split_words(s, words);
    for wi in words.len {
        if wi > 0 { out.push(sep); }
        let w = words[wi];
        var j = w.start;
        while j < w.end {
            out.push(if upper { to_upper(s[j]) } else { to_lower(s[j]) });
            j += 1;
        }
    }
}

fn emit_camel(s: const u8[:], cap_first: bool, sep: u8, out: u8[>..]&) {
    var words: Word[>..] = [];
    split_words(s, words);
    for wi in words.len {
        if wi > 0 && sep != 0 { out.push(sep); }
        let w = words[wi];
        let cap = cap_first || wi > 0;
        var j = w.start;
        while j < w.end {
            let c = s[j];
            out.push(if j == w.start && cap { to_upper(c) } else { to_lower(c) });
            j += 1;
        }
    }
}

// Convert `s` to `snake_case` (e.g. "HTTPServer" -> "http_server").
fn to_snake(s: const u8[:], out: u8[>..]&) { emit_delimited(s, '_', false, out); }

// Convert `s` to `SCREAMING_SNAKE_CASE` (e.g. "httpServer" -> "HTTP_SERVER").
fn to_screaming_snake(s: const u8[:], out: u8[>..]&) { emit_delimited(s, '_', true, out); }

// Convert `s` to `kebab-case` (e.g. "HTTPServer" -> "http-server").
fn to_kebab(s: const u8[:], out: u8[>..]&) { emit_delimited(s, '-', false, out); }

// Convert `s` to `camelCase` (e.g. "http_server_url" -> "httpServerUrl").
fn to_camel(s: const u8[:], out: u8[>..]&) { emit_camel(s, false, 0, out); }

// Convert `s` to `PascalCase` (e.g. "http_server_url" -> "HttpServerUrl").
fn to_pascal(s: const u8[:], out: u8[>..]&) { emit_camel(s, true, 0, out); }

// Convert `s` to `Title Case` (e.g. "http_server_url" -> "Http Server Url").
fn to_title(s: const u8[:], out: u8[>..]&) { emit_camel(s, true, ' ', out); }
