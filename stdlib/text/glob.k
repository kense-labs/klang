// The K standard library: `text.glob` — wildcard & path-aware glob matcher
// supporting `*`, `**`, `?`, `[abc]`/`[a-z]`/`[!a-z]` classes, and `\` escapes.

namespace glob;

import std;

// Formally verified inclusive byte range predicate (`k verify --solver builtin`).
fn in_char_range(c: u8, lo: u8, hi: u8) -> bool
    ensures iff_in: result == (lo <= c && c <= hi)
{
    return c >= lo && c <= hi;
}

// Match a character class `[...]` starting at `pat[pi] == '['`.
// Returns `(matched, next_pi)` where `next_pi` is the index after `]`, or `(false, -1)` if unclosed.
fn match_class(pat: const u8[:], pi: i64, ch: u8) -> bool, i64 {
    var i = pi + 1;
    if i >= pat.len { return false, -1; }
    var negate = false;
    if pat[i] == '!' || pat[i] == '^' {
        negate = true;
        i += 1;
    }
    var hit = false;
    while i < pat.len && pat[i] != ']' {
        let lo = pat[i];
        if i + 2 < pat.len && pat[i + 1] == '-' && pat[i + 2] != ']' {
            let hi = pat[i + 2];
            if in_char_range(ch, lo, hi) { hit = true; }
            i += 3;
        } else {
            if ch == lo { hit = true; }
            i += 1;
        }
    }
    if i >= pat.len { return false, -1; }
    return if negate { !hit } else { hit }, i + 1;
}

recursive fn match_impl(pat: const u8[:], pi: i64, txt: const u8[:], ti: i64, path_mode: bool) -> bool {
    var p = pi;
    var t = ti;
    while p < pat.len {
        let pc = pat[p];
        if pc == '*' {
            let is_globstar = path_mode && p + 1 < pat.len && pat[p + 1] == '*';
            if is_globstar {
                p += 2;
                if p < pat.len && pat[p] == '/' {
                    if match_impl(pat, p + 1, txt, t, path_mode) { return true; }
                }
                while t <= txt.len {
                    if match_impl(pat, p, txt, t, path_mode) { return true; }
                    t += 1;
                }
                return false;
            }
            p += 1;
            while true {
                if match_impl(pat, p, txt, t, path_mode) { return true; }
                if t >= txt.len || (path_mode && txt[t] == '/') { return false; }
                t += 1;
            }
        }
        if t >= txt.len { return false; }
        if pc == '?' {
            if path_mode && txt[t] == '/' { return false; }
            p += 1;
            t += 1;
        } else if pc == '[' {
            if path_mode && txt[t] == '/' { return false; }
            let ok, next_p = match_class(pat, p, txt[t]);
            if next_p < 0 || !ok { return false; }
            p = next_p;
            t += 1;
        } else if pc == '\\' && p + 1 < pat.len {
            if pat[p + 1] != txt[t] { return false; }
            p += 2;
            t += 1;
        } else {
            if pc != txt[t] { return false; }
            p += 1;
            t += 1;
        }
    }
    return t == txt.len;
}

// Match wildcard pattern against arbitrary text (`*` matches any byte including `/`).
fn matches(pattern: const u8[:], text: const u8[:]) -> bool {
    return match_impl(pattern, 0, text, 0, false);
}

// Match file-path glob (`*` stops at `/`, `**` crosses directory boundaries).
fn match_path(pattern: const u8[:], path: const u8[:]) -> bool {
    return match_impl(pattern, 0, path, 0, true);
}
