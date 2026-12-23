// The K standard library: `diag.pprof` — pure-K stack-sample profiler aggregator
// with Gregg folded-stack flamegraph and Speedscope JSON export, backed by
// formally verified weight and percentage invariants.

namespace pprof;

import std;

extern fn raw_prof_start(hz: i32) -> bool = "k_prof_start";
extern fn raw_prof_stop(out: u8[>..]&) -> bool = "k_prof_stop";
extern fn raw_rt_mem_snapshot(out: u8[>..]&) -> bool = "k_rt_mem_snapshot";
extern fn raw_rt_backtrace(out: u8[>..]&) -> bool = "k_rt_backtrace";

fn pprof_valid_hz(hz: i32) -> bool
    ensures valid: result == (1 <= hz && hz <= 1000)
{
    return 1 <= hz && hz <= 1000;
}

// Start low-overhead runtime CPU sampling (ITIMER_PROF on POSIX; opt-in, zero default overhead).
fn start_cpu_profile(hz: i32 = 99) -> bool {
    if !pprof_valid_hz(hz) { return false; }
    return raw_prof_start(hz);
}

// Stop CPU sampling and append raw folded PC stacks (`"0x...;0x... 1\n"`) for `k symbolize`.
fn stop_cpu_profile(folded_out: u8[>..]&) -> bool {
    return raw_prof_stop(folded_out);
}

// Export live runtime data-stack region & task memory snapshot as JSON.
fn dump_runtime_stats(json_out: u8[>..]&) -> bool {
    return raw_rt_mem_snapshot(json_out);
}

// Capture current call stack PCs (`"0x...\n"`) for crash or diagnostic symbolization.
fn capture_backtrace(out: u8[>..]&) -> bool {
    return raw_rt_backtrace(out);
}

root struct Profile {
    pool:       u8[>..]  = [],
    stack_offs: i64[>..] = [],
    stack_lens: i64[>..] = [],
    weights:    i64[>..] = [],
    total_w:    i64      = 0,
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
    ensures bounded_pct: 0 <= result && result <= 10000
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
struct ContentionRec {
    name_off:     i64 = 0,
    name_len:     i64 = 0,
    wait_us:      i64 = 0,
    acquisitions: i64 = 0,
}

root struct ContentionDump {
    pool:          u8[>..]            = [],
    recs:          ContentionRec[>..] = [],
    total_wait_us: i64                = 0,
}

fn pprof_avg_wait_us(total_wait: i64, acq: i64) -> i64
    requires 0 <= total_wait && total_wait <= 1000000000000 && 1 <= acq && acq <= 1000000000
    ensures bounded: 0 <= result && result <= total_wait
{
    return total_wait / acq;
}

fn contention_init(d: ContentionDump&) {
    d.pool.clear();
    d.recs.clear();
    d.total_wait_us = 0;
}

fn contention_record(d: ContentionDump&, label: const u8[:], wait_us: i64) -> bool {
    if label.len == 0 || wait_us < 0 { return false; }
    for i in d.recs.len {
        let r = d.recs[i];
        if d.pool[r.name_off..r.name_off + r.name_len] == label {
            d.recs[i].wait_us += wait_us;
            d.recs[i].acquisitions += 1;
            d.total_wait_us += wait_us;
            return true;
        }
    }
    let off = d.pool.len;
    d.pool.append(label);
    d.recs.push(ContentionRec { name_off: off, name_len: label.len, wait_us: wait_us, acquisitions: 1 });
    d.total_wait_us += wait_us;
    return true;
}

fn contention_export_json(d: const ContentionDump&, out: u8[>..]&) {
    out.append("{\"totalWaitUs\":");
    append_u64_dec(d.total_wait_us, out);
    out.append(",\"locks\":[");
    for i in d.recs.len {
        if i > 0 { out.push(','); }
        let r = d.recs[i];
        out.append("{\"name\":\"");
        out.append(d.pool[r.name_off..r.name_off + r.name_len]);
        out.append("\",\"waitUs\":");
        append_u64_dec(r.wait_us, out);
        out.append(",\"acquisitions\":");
        append_u64_dec(r.acquisitions, out);
        out.append(",\"avgWaitUs\":");
        append_u64_dec(pprof_avg_wait_us(r.wait_us, r.acquisitions), out);
        out.push('}');
    }
    out.append("]}");
}

// Format a symbolized crash/profile stack frame (`"#<idx> <fn> (<file>:<line>)\n"`).
fn format_symbolized_frame(idx: i64, fn_name: const u8[:], file: const u8[:], line: i64, out: u8[>..]&) {
    out.push('#');
    append_u64_dec(if idx >= 0 { idx } else { 0 }, out);
    out.push(' ');
    out.append(fn_name);
    out.append(" (");
    out.append(file);
    out.push(':');
    append_u64_dec(if line >= 0 { line } else { 0 }, out);
    out.append(")\n");
}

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
