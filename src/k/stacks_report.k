// Stage-1 self-hosted K implementation of the `--stacks` data-stack budget
// report formatter (src/codegen_stacks.h).

import .strutil;

struct ShStackFn {
    name_start: i64 = 0,
    name_end:   i64 = 0,
    own:        i64 = 0,
    need:       i64 = 0,
}

fn sh_stacks_cur_u64(buf: const u8[:], cur: ShCursor&) -> u64 {
    let a, b = sh_cur_str(buf, cur);
    let _, v = sh_parse_u64_dec(buf[a..b]);
    v
}

// Formats a byte count in the largest binary unit that holds it exactly.
fn sh_stacks_fmt_size(bytes: u64, out: u8[>..]&) {
    var b = bytes;
    var u: i64 = 0;
    while u < 4 && b != 0 && (b % 1024) == 0 {
        b = b / 1024;
        u += 1;
    }
    sh_append_u64(out, b);
    out.push(' ');
    if u == 0 {
        out.append("bytes");
    } else if u == 1 {
        out.append("KB");
    } else if u == 2 {
        out.append("MB");
    } else if u == 3 {
        out.append("GB");
    } else {
        out.append("TB");
    }
}

fn sh_stacks_bytes_lt(buf: const u8[:], a0: i64, a1: i64, b0: i64, b1: i64) -> bool {
    let la = a1 - a0;
    let lb = b1 - b0;
    let n = if la < lb { la } else { lb };
    for i in 0..n {
        let ca = buf[a0 + i];
        let cb = buf[b0 + i];
        if ca != cb { return ca < cb; }
    }
    la < lb
}

// Ordering: higher `need` first, ties broken lexicographically by name.
fn sh_stacks_fn_comes_before(buf: const u8[:], a: ShStackFn, b: ShStackFn) -> bool {
    if a.need != b.need { return a.need > b.need; }
    sh_stacks_bytes_lt(buf, a.name_start, a.name_end, b.name_start, b.name_end)
}

// In-place heapsort (O(n log n) worst-case, zero recursion).
fn sh_stacks_sort_fns(buf: const u8[:], fns: ShStackFn[>..]&) {
    let n = fns.len;
    if n < 2 { return; }

    // Build max-heap (using inverse of `comes_before` so largest comes out last).
    var start = (n - 2) / 2;
    while start >= 0 {
        var root = start;
        while root * 2 + 1 < n {
            var child = root * 2 + 1;
            var swap_idx = root;
            if sh_stacks_fn_comes_before(buf, fns[swap_idx], fns[child]) {
                swap_idx = child;
            }
            if child + 1 < n && sh_stacks_fn_comes_before(buf, fns[swap_idx], fns[child + 1]) {
                swap_idx = child + 1;
            }
            if swap_idx == root { break; }
            let tmp = fns[root];
            fns[root] = fns[swap_idx];
            fns[swap_idx] = tmp;
            root = swap_idx;
        }
        start -= 1;
    }

    // Extract elements one by one.
    var end = n - 1;
    while end > 0 {
        let tmp = fns[end];
        fns[end] = fns[0];
        fns[0] = tmp;
        end -= 1;
        var root: i64 = 0;
        while root * 2 + 1 <= end {
            var child = root * 2 + 1;
            var swap_idx = root;
            if sh_stacks_fn_comes_before(buf, fns[swap_idx], fns[child]) {
                swap_idx = child;
            }
            if child + 1 <= end && sh_stacks_fn_comes_before(buf, fns[swap_idx], fns[child + 1]) {
                swap_idx = child + 1;
            }
            if swap_idx == root { break; }
            let t2 = fns[root];
            fns[root] = fns[swap_idx];
            fns[swap_idx] = t2;
            root = swap_idx;
        }
    }
}

fn sh_stacks_describe(
    out:     u8[>..]&,
    what:    const u8[:],
    stacks:  i64,
    regions: i64,
    extra:   const u8[:],
) -> i64 {
    let sum = stacks + regions;
    out.append(what);
    out.append(": ");
    sh_append_i64(out, stacks);
    out.append(" data stacks + ");
    sh_append_i64(out, regions);
    out.push(' ');
    out.append(extra);
    out.append(" = ");
    sh_append_i64(out, sum);
    out.append(" regions\n");
    sum
}

fn sh_stacks_report(packed: const u8[:], out: u8[>..]&) {
    var cur = ShCursor {};
    let reserve = sh_stacks_cur_u64(packed, cur);
    let gap = sh_stacks_cur_u64(packed, cur);
    let budget = sh_stacks_cur_u64(packed, cur);
    let maxstacks = sh_cur_i64(packed, cur);
    let checked = sh_cur_i64(packed, cur) != 0;
    let main_stacks = sh_cur_i64(packed, cur);
    let globalregions = sh_cur_i64(packed, cur);

    let per = reserve + gap;
    let total: u64 = if per != 0 { budget / per } else { 0 };

    out.append("data stacks: ");
    sh_stacks_fmt_size(reserve, out);
    out.append(" reserved per stack, ");
    if checked {
        out.append("checked growth");
    } else {
        sh_stacks_fmt_size(gap, out);
        out.append(" guard gap");
    }
    out.append(", ");
    sh_stacks_fmt_size(budget, out);
    out.append(" budget: ");
    sh_append_u64(out, total);
    out.append(" regions, K_MAX_STACKS ");
    sh_append_i64(out, maxstacks);
    out.push('\n');

    let mainregions = sh_stacks_describe(out, "main program", main_stacks, globalregions, "global stacks");

    let worker_n = sh_cur_i64(packed, cur);
    var workerregions: i64 = 0;
    for _ in 0..worker_n {
        let wn0, wn1 = sh_cur_str(packed, cur);
        let wstacks = sh_cur_i64(packed, cur);
        let wregions = sh_cur_i64(packed, cur);
        var label: u8[>..] = [];
        label.append("worker `");
        label.append(packed[wn0..wn1]);
        label.push('`');
        let wr = sh_stacks_describe(out, label[..], wstacks, wregions, "argument and global stacks");
        if wr > workerregions { workerregions = wr; }
    }

    if worker_n == 0 {
        out.append("thread cap: none, no workers\n");
    } else if workerregions == 0 {
        out.append("thread cap: none, no worker holds a region\n");
    } else {
        let max_i64:       u64 = 9223372036854775807;
        let total_clamped: i64 = if total > max_i64 { 9223372036854775807 } else { total as i64 };
        let spare = total_clamped - mainregions;
        let cap = if spare > workerregions { spare / workerregions } else { 1 };
        out.append("thread cap: ");
        sh_append_i64(out, cap);
        out.append(" workers ((");
        sh_append_u64(out, total);
        out.append(" - ");
        sh_append_i64(out, mainregions);
        out.append(") / ");
        sh_append_i64(out, workerregions);
        out.append("), what hardware_threads() reports at most\n");
    }

    let fn_n = sh_cur_i64(packed, cur);
    var fns: ShStackFn[>..] = [];
    for _ in 0..fn_n {
        let n0, n1 = sh_cur_str(packed, cur);
        let own = sh_cur_i64(packed, cur);
        let need = sh_cur_i64(packed, cur);
        fns.push(ShStackFn { name_start: n0, name_end: n1, own: own, need: need });
    }
    sh_stacks_sort_fns(packed, fns);
    for i in 0..fns.len {
        let f = fns[i];
        out.append("fn ");
        out.append(packed[f.name_start..f.name_end]);
        out.append(": ");
        sh_append_i64(out, f.own);
        out.append(" own, ");
        sh_append_i64(out, f.need);
        out.append(" with callees\n");
    }

    let globals_own = sh_cur_i64(packed, cur);
    let globals_need = sh_cur_i64(packed, cur);
    if globals_need != 0 {
        out.append("global initializers: ");
        sh_append_i64(out, globals_own);
        out.append(" own, ");
        sh_append_i64(out, globals_need);
        out.append(" with callees\n");
    }
}
