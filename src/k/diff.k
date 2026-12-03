// Self-hosted Myers O(ND) line diff algorithm (`LineChanges`), migrated from
// src/format.h. Used by LSP `textDocument/formatting` to produce minimal edits.

struct ShDiffLine {
    start: i64,
    end:   i64,
}

struct ShDiffRun {
    a0: i64,
    a1: i64,
    b0: i64,
    b1: i64,
}

struct ShDiffStep {
    px:     i64,
    py:     i64,
    insert: bool,
}

fn sh_diff_split_lines(t: const u8[:], lines: ShDiffLine[>..]&, starts: i64[>..]&) {
    var pos: i64 = 0;
    while pos < t.len {
        var e = sh_find_byte(t, pos, '\n');
        if e < 0 { e = t.len; } else { e += 1; }
        starts.push(pos);
        lines.push(ShDiffLine { start: pos, end: e });
        pos = e;
    }
    starts.push(t.len);
}

// A line ending in \r\n equals the same line ending in \n; a line with a
// newline does not equal one without.
fn sh_diff_lines_eq(from: const u8[:], la: ShDiffLine, to: const u8[:], lb: ShDiffLine) -> bool {
    var a_end = la.end;
    var a_nl = false;
    if a_end > la.start && from[a_end - 1] == '\n' {
        a_nl = true;
        a_end -= 1;
        if a_end > la.start && from[a_end - 1] == '\r' { a_end -= 1; }
    }
    var b_end = lb.end;
    var b_nl = false;
    if b_end > lb.start && to[b_end - 1] == '\n' {
        b_nl = true;
        b_end -= 1;
        if b_end > lb.start && to[b_end - 1] == '\r' { b_end -= 1; }
    }
    if a_nl != b_nl { return false; }
    sh_bytes_eq(from[la.start..a_end], to[lb.start..b_end])
}

// Computes minimal line-level edits turning `from` into `to`.
// Emits encoded output into `out`:
//   count\0
//   for each change: start\0 end\0 text_len\0 <raw text_len bytes>
fn sh_line_changes(out: u8[>..]&, from: const u8[:], to: const u8[:], limit: i64) {
    var a:      ShDiffLine[>..] = [];
    var b:      ShDiffLine[>..] = [];
    var as_off: i64[>..]        = [];
    var bs_off: i64[>..]        = [];
    sh_diff_split_lines(from, a, as_off);
    sh_diff_split_lines(to, b, bs_off);

    let n = a.len;
    let m = b.len;
    let max_d = n + m;
    let off = max_d + 1;

    var v: i64[>..] = [];
    v.resize(2 * max_d + 3, 0);

    // Flattened Myers trace: trace[d] occupies trace_data[trace_off[d] .. trace_off[d] + 2*d + 1].
    var trace_data: i64[>..] = [];
    var trace_off:  i64[>..] = [];

    var found: i64 = -1;
    var d:     i64 = 0;
    while d <= max_d && d <= limit && found < 0 {
        trace_off.push(trace_data.len);
        for idx in (off - d)..(off + d + 1) {
            trace_data.push(v[idx]);
        }
        var k = -d;
        while k <= d {
            var x: i64 = 0;
            if k == -d || (k != d && v[off + k - 1] < v[off + k + 1]) {
                x = v[off + k + 1];
            } else {
                x = v[off + k - 1] + 1;
            }
            var y = x - k;
            while x < n && y < m && sh_diff_lines_eq(from, a[x], to, b[y]) {
                x += 1;
                y += 1;
            }
            v[off + k] = x;
            if x >= n && y >= m {
                found = d;
                break;
            }
            k += 2;
        }
        d += 1;
    }

    var runs: ShDiffRun[>..] = [];
    if found < 0 {
        var p: i64 = 0;
        var q: i64 = 0;
        while p < n && p < m && sh_diff_lines_eq(from, a[p], to, b[p]) { p += 1; }
        while q < n - p && q < m - p && sh_diff_lines_eq(from, a[n - 1 - q], to, b[m - 1 - q]) { q += 1; }
        runs.push(ShDiffRun { a0: p, a1: n - q, b0: p, b1: m - q });
    } else {
        var steps: ShDiffStep[>..] = [];
        var x = n;
        var y = m;
        var cur_d = found;
        while cur_d > 0 {
            let base = trace_off[cur_d];
            let k = x - y;
            var prevk: i64 = 0;
            if k == -cur_d || (k != cur_d && trace_data[base + k - 1 + cur_d] < trace_data[base + k + 1 + cur_d]) {
                prevk = k + 1;
            } else {
                prevk = k - 1;
            }
            let prevx = trace_data[base + prevk + cur_d];
            let prevy = prevx - prevk;
            while x > prevx && y > prevy {
                x -= 1;
                y -= 1;
            }
            steps.push(ShDiffStep { px: prevx, py: prevy, insert: x == prevx });
            x = prevx;
            y = prevy;
            cur_d -= 1;
        }
        var si = steps.len;
        while si > 0 {
            si -= 1;
            let st = steps[si];
            let a1 = if st.insert { st.px } else { st.px + 1 };
            let b1 = if st.insert { st.py + 1 } else { st.py };
            if runs.len > 0 && runs[runs.len - 1].a1 == st.px && runs[runs.len - 1].b1 == st.py {
                runs[runs.len - 1].a1 = a1;
                runs[runs.len - 1].b1 = b1;
            } else {
                runs.push(ShDiffRun { a0: st.px, a1: a1, b0: st.py, b1: b1 });
            }
        }
    }

    var count: i64 = 0;
    for i in 0..runs.len {
        let r = runs[i];
        if r.a0 != r.a1 || r.b0 != r.b1 { count += 1; }
    }
    sh_append_i64(out, count);
    out.push(0);
    for i in 0..runs.len {
        let r = runs[i];
        if r.a0 == r.a1 && r.b0 == r.b1 { continue; }
        let s_off = as_off[r.a0];
        let e_off = as_off[r.a1];
        let t_start = bs_off[r.b0];
        let t_end = bs_off[r.b1];
        sh_append_i64(out, s_off);
        out.push(0);
        sh_append_i64(out, e_off);
        out.push(0);
        sh_append_i64(out, t_end - t_start);
        out.push(0);
        out.append(to[t_start..t_end]);
    }
}
