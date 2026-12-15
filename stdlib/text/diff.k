// Pure-K Levenshtein edit distance and LCS line-based unified diff (`--- a / +++ b / @@ ... @@`).
namespace diff;

import std;

let DIFF_EQ:  u8 = 0;
let DIFF_DEL: u8 = 1;
let DIFF_ADD: u8 = 2;

struct LineSpan {
    start: i64 = 0,
    len:   i64 = 0,
}

struct Edit {
    op:    u8  = 0,
    a_idx: i64 = 0,
    b_idx: i64 = 0,
}

// Compute byte-level Levenshtein edit distance in O(min(m, n)) auxiliary memory.
fn levenshtein(a: const u8[:], b: const u8[:]) -> i64 {
    if a.len == 0 { return b.len; }
    if b.len == 0 { return a.len; }
    var prev: i64[>..] = [];
    var curr: i64[>..] = [];
    prev.resize(b.len + 1, 0);
    curr.resize(b.len + 1, 0);
    for j in b.len + 1 { prev[j] = j; }
    for i in a.len {
        curr[0] = i + 1;
        for j in b.len {
            let cost: i64 = if a[i] == b[j] { 0 } else { 1 };
            var best = prev[j + 1] + 1;       // deletion
            let ins = curr[j] + 1;            // insertion
            let sub = prev[j] + cost;         // substitution
            if ins < best { best = ins; }
            if sub < best { best = sub; }
            curr[j + 1] = best;
        }
        for j in b.len + 1 { prev[j] = curr[j]; }
    }
    return prev[b.len];
}

fn split_lines(s: const u8[:], out: LineSpan[>..]&) {
    out.clear();
    var i: i64 = 0;
    while i < s.len {
        let start = i;
        while i < s.len && s[i] != '\n' { i += 1; }
        var end = i;
        if end > start && s[end - 1] == '\r' { end -= 1; }
        out.push(LineSpan { start: start, len: end - start });
        if i < s.len { i += 1; }
    }
}

fn line_eq(a: const u8[:], sa: LineSpan, b: const u8[:], sb: LineSpan) -> bool {
    if sa.len != sb.len { return false; }
    for i in sa.len {
        if a[sa.start + i] != b[sb.start + i] { return false; }
    }
    return true;
}

// Compute exact LCS line diff between `a` and `b`, appending `Edit` entries to `edits`.
fn diff_lines(a: const u8[:], b: const u8[:], edits: Edit[>..]&) {
    edits.clear();
    var la: LineSpan[>..] = [];
    var lb: LineSpan[>..] = [];
    split_lines(a, la);
    split_lines(b, lb);
    let m = la.len;
    let n = lb.len;
    let cols = n + 1;

    var dp: i64[>..] = [];
    dp.resize((m + 1) * cols, 0);
    var i = m - 1;
    while i >= 0 {
        var j = n - 1;
        while j >= 0 {
            if line_eq(a, la[i], b, lb[j]) {
                dp[i * cols + j] = dp[(i + 1) * cols + (j + 1)] + 1;
            } else {
                let down = dp[(i + 1) * cols + j];
                let right = dp[i * cols + (j + 1)];
                dp[i * cols + j] = if down >= right { down } else { right };
            }
            j -= 1;
        }
        i -= 1;
    }

    var ai: i64 = 0;
    var bi: i64 = 0;
    while ai < m && bi < n {
        if line_eq(a, la[ai], b, lb[bi]) {
            edits.push(Edit { op: DIFF_EQ, a_idx: ai, b_idx: bi });
            ai += 1;
            bi += 1;
        } else if dp[(ai + 1) * cols + bi] >= dp[ai * cols + (bi + 1)] {
            edits.push(Edit { op: DIFF_DEL, a_idx: ai, b_idx: bi });
            ai += 1;
        } else {
            edits.push(Edit { op: DIFF_ADD, a_idx: ai, b_idx: bi });
            bi += 1;
        }
    }
    while ai < m {
        edits.push(Edit { op: DIFF_DEL, a_idx: ai, b_idx: bi });
        ai += 1;
    }
    while bi < n {
        edits.push(Edit { op: DIFF_ADD, a_idx: ai, b_idx: bi });
        bi += 1;
    }
}

// Format standard unified diff (`--- <label_a>`, `+++ <label_b>`, `@@ -a,n +b,m @@`).
// Returns true if `a` and `b` differ (output written), false if identical.
fn format_unified(a: const u8[:], b: const u8[:], label_a: const u8[:], label_b: const u8[:],
                  context: i64, out: u8[>..]&) -> bool {
    var edits: Edit[>..] = [];
    diff_lines(a, b, edits);
    var has_change = false;
    for k in edits.len {
        if edits[k].op != DIFF_EQ { has_change = true; break; }
    }
    if !has_change { return false; }

    var la: LineSpan[>..] = [];
    var lb: LineSpan[>..] = [];
    split_lines(a, la);
    split_lines(b, lb);
    let ctx = if context < 0 { 0 } else { context };

    out.append("--- ");
    out.append(label_a);
    out.push('\n');
    out.append("+++ ");
    out.append(label_b);
    out.push('\n');

    var idx: i64 = 0;
    while idx < edits.len {
        // Advance to next changed edit.
        while idx < edits.len && edits[idx].op == DIFF_EQ { idx += 1; }
        if idx >= edits.len { break; }
        let h_start = if idx > ctx { idx - ctx } else { 0 };
        var h_end = idx;
        // Extend hunk while another change is within `2 * ctx` equal lines.
        while h_end < edits.len {
            if edits[h_end].op != DIFF_EQ {
                h_end += 1;
                continue;
            }
            var eq_run: i64 = 0;
            while h_end + eq_run < edits.len && edits[h_end + eq_run].op == DIFF_EQ { eq_run += 1; }
            if h_end + eq_run < edits.len && eq_run <= ctx * 2 {
                h_end += eq_run;
            } else {
                let tail = if eq_run < ctx { eq_run } else { ctx };
                h_end += tail;
                break;
            }
        }

        var old_count: i64 = 0;
        var new_count: i64 = 0;
        var k = h_start;
        while k < h_end {
            if edits[k].op != DIFF_ADD { old_count += 1; }
            if edits[k].op != DIFF_DEL { new_count += 1; }
            k += 1;
        }
        let old_start = if old_count == 0 { edits[h_start].a_idx } else { edits[h_start].a_idx + 1 };
        let new_start = if new_count == 0 { edits[h_start].b_idx } else { edits[h_start].b_idx + 1 };

        out.append("@@ -");
        format(out, old_start);
        out.push(',');
        format(out, old_count);
        out.append(" +");
        format(out, new_start);
        out.push(',');
        format(out, new_count);
        out.append(" @@\n");

        k = h_start;
        while k < h_end {
            let e = edits[k];
            if e.op == DIFF_EQ {
                out.push(' ');
                let sp = la[e.a_idx];
                out.append(a[sp.start..sp.start + sp.len]);
                out.push('\n');
            } else if e.op == DIFF_DEL {
                out.push('-');
                let sp = la[e.a_idx];
                out.append(a[sp.start..sp.start + sp.len]);
                out.push('\n');
            } else {
                out.push('+');
                let sp = lb[e.b_idx];
                out.append(b[sp.start..sp.start + sp.len]);
                out.push('\n');
            }
            k += 1;
        }
        idx = h_end;
    }
    return true;
}
