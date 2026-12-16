// The K standard library: `text.fuzzy`: Subsequence fuzzy matcher and ranker
// with boundary, camelCase, consecutive-run, and exact-case scoring.

namespace fuzzy;

import std;

fn to_lower(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c - 'A' + 'a' } else { c };
}

fn is_sep(c: u8) -> bool {
    return c == '/' || c == '\\' || c == '_' || c == '-' || c == '.' || c == ' ';
}

fn is_boundary(text: const u8[:], idx: i64) -> bool {
    if idx == 0 { return true; }
    let prev = text[idx - 1];
    let cur = text[idx];
    if is_sep(prev) { return true; }
    return (prev >= 'a' && prev <= 'z') && (cur >= 'A' && cur <= 'Z');
}

// Match `pattern` as a case-insensitive subsequence of `text`, preferring word boundaries
// and consecutive runs. Appends matched byte indices to `pos_out` and returns `(score, true)`
// on match, or `(0, false)` (leaving `pos_out` unchanged) on mismatch.
fn match_positions(pattern: const u8[:], text: const u8[:], pos_out: i64[>..]&) -> i64, bool {
    if pattern.len == 0 { return 0, true; }
    if pattern.len > text.len { return 0, false; }

    // Forward pass verifying subsequence existence and recording earliest valid start.
    var fwd: i64[>..] = [];
    var pi:  i64      = 0;
    for ti in text.len {
        if to_lower(text[ti]) == to_lower(pattern[pi]) {
            fwd.push(ti);
            pi += 1;
            if pi == pattern.len { break; }
        }
    }
    if pi != pattern.len { return 0, false; }

    // Tighten match span from the right so matches cluster tightly (e.g. "foo" in "f_o_foo" -> "foo").
    var ti = fwd[pattern.len - 1];
    pi = pattern.len - 1;
    while pi >= 0 {
        while to_lower(text[ti]) != to_lower(pattern[pi]) { ti -= 1; }
        fwd[pi] = ti;
        ti -= 1;
        pi -= 1;
    }

    var score:    i64 = 0;
    var prev_idx: i64 = -2;
    for i in pattern.len {
        let idx = fwd[i];
        score += 16;
        if idx == prev_idx + 1 {
            score += 12;
        } else if prev_idx >= 0 {
            let gap = idx - prev_idx - 1;
            score -= if gap > 8 { 8 } else { gap };
        }
        if is_boundary(text, idx) { score += 10; }
        if text[idx] == pattern[i] { score += 2; }
        prev_idx = idx;
    }
    // Slight preference for shorter target strings.
    score -= (text.len - pattern.len);
    pos_out.append(fwd[..]);
    return score, true;
}

// Compute fuzzy match score without returning match indices.
fn match_score(pattern: const u8[:], text: const u8[:]) -> i64, bool {
    var pos: i64[>..] = [];
    return match_positions(pattern, text, pos);
}
