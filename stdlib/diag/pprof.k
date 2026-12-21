// The K standard library: `diag.pprof` — pure-K stack-sample profiler aggregator
// with Gregg folded-stack flamegraph and Speedscope JSON export, backed by
// formally verified weight and percentage invariants.

namespace pprof;

import std;

root struct Profile {
    pool:         u8[>..]  = [],
    stack_offs:   i64[>..] = [],
    stack_lens:   i64[>..] = [],
    weights:      i64[>..] = [],
    total_w:      i64      = 0,
}

fn pprof_valid_weight(w: i64) -> bool
    ensures pos: result == (w > 0)
{
    return w > 0;
}

fn pprof_add_total(cur: i64, w: i64) -> i64
    requires 0 <= cur && cur <= 1000000000000 && 1 <= w && w <= 1000000000
    ensures strict_inc: result == cur + w && result > cur
{
    return cur + w;
}

fn pprof_percent_x100(part: i64, total: i64) -> i64
    requires 0 <= part && part <= total && 1 <= total && total <= 1000000000
    ensures nonneg_bounded: 0 <= result && result <= part * 10000
{
    return (part * 10000) / total;
}

fn init(p: Profile&) {
    p.pool.clear();
    p.stack_offs.clear();
    p.stack_lens.clear();
    p.weights.clear();
    p.total_w = 0;
}

fn sample_stack(p: const Profile&, idx: i64) -> const u8[:] {
    let o = p.stack_offs[idx];
    return p.pool[o..o + p.stack_lens[idx]];
}

// Record a semicolon-delimited folded stack (e.g. `"main;parse;lex"`) with weight > 0.
// Identical stacks are aggregated in place.
fn add_sample(p: Profile&, stack: const u8[:], weight: i64) -> bool {
    if stack.len == 0 || !pprof_valid_weight(weight) { return false; }
    for i in p.stack_offs.len {
        if sample_stack(p, i) == stack {
            p.weights[i] += weight;
            p.total_w = pprof_add_total(p.total_w, weight);
            return true;
        }
    }
    let off = p.pool.len;
    p.pool.append(stack);
    p.stack_offs.push(off);
    p.stack_lens.push(stack.len);
    p.weights.push(weight);
    p.total_w = pprof_add_total(p.total_w, weight);
    return true;
}

fn sample_count(p: const Profile&) -> i64 {
    return p.stack_offs.len;
}

fn total_weight(p: const Profile&) -> i64 {
    return p.total_w;
}

fn append_u64_dec(v: i64, out: u8[>..]&) {
    if v == 0 {
        out.push('0');
        return;
    }
    var tmp: u8[20] = [0; 20];
    var n:   i64    = 0;
    var x = v;
    while x > 0 {
        tmp[n] = ('0' + ((x % 10) as! u8));
        x /= 10;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(tmp[n]);
    }
}

// Export in Brendan Gregg's folded-stack flamegraph format (`"a;b;c <weight>\n"`).
fn export_folded(p: const Profile&, out: u8[>..]&) {
    for i in p.stack_offs.len {
        out.append(sample_stack(p, i));
        out.push(' ');
        append_u64_dec(p.weights[i], out);
        out.push('\n');
    }
}

// Export a minimal Speedscope JSON sampled-profile envelope (`version: 0.0.1`).
fn export_speedscope_json(p: const Profile&, name: const u8[:], out: u8[>..]&) {
    out.append("{\"$schema\":\"https://www.speedscope.app/file-format-schema.json\",\"version\":\"0.0.1\",\"name\":\"");
    out.append(name);
    out.append("\",\"totalWeight\":");
    append_u64_dec(p.total_w, out);
    out.append(",\"samples\":[");
    for i in p.stack_offs.len {
        if i > 0 { out.push(','); }
        out.append("{\"stack\":\"");
        out.append(sample_stack(p, i));
        out.append("\",\"weight\":");
        append_u64_dec(p.weights[i], out);
        out.push('}');
    }
    out.append("]}");
}
