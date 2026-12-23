// The K standard library: `testing` — structured test suites with diagnostic
// assertion diffs and micro-benchmarking statistics (min/mean/P50/P95/P99/throughput).

namespace testing;

import std;
import fmt;
import os;

root struct Suite {
    name:     u8[>..] = [],
    passed:   i64     = 0,
    failed:   i64     = 0,
    failures: u8[>..] = [],
}

fn suite_init(s: Suite&, name: const u8[:]) {
    s.name.clear();
    s.name.append(name);
    s.passed = 0;
    s.failed = 0;
    s.failures.clear();
}

fn all_passed(s: Suite&) -> bool {
    return s.failed == 0;
}

fn record_fail(s: Suite&, label: const u8[:], detail: const u8[:]) {
    s.failed += 1;
    s.failures.append("FAIL [");
    s.failures.append(label);
    s.failures.append("]: ");
    s.failures.append(detail);
    s.failures.push('\n');
}

fn expect(s: Suite&, cond: bool, label: const u8[:]) -> bool {
    if cond {
        s.passed += 1;
        return true;
    }
    record_fail(s, label, "condition was false");
    return false;
}

fn expect_eq_i64(s: Suite&, got: i64, want: i64, label: const u8[:]) -> bool {
    if got == want {
        s.passed += 1;
        return true;
    }
    var a = fmt::Args { .. };
    fmt::args_i64(a, got);
    fmt::args_i64(a, want);
    var msg: u8[>..] = [];
    let _ = fmt::format("got {}, want {}", a, msg);
    record_fail(s, label, msg[..]);
    return false;
}

fn expect_eq_u64(s: Suite&, got: u64, want: u64, label: const u8[:]) -> bool {
    if got == want {
        s.passed += 1;
        return true;
    }
    var a = fmt::Args { .. };
    fmt::args_u64(a, got);
    fmt::args_u64(a, want);
    var msg: u8[>..] = [];
    let _ = fmt::format("got {}, want {}", a, msg);
    record_fail(s, label, msg[..]);
    return false;
}

fn expect_eq_f64(s: Suite&, got: f64, want: f64, eps: f64, label: const u8[:]) -> bool {
    let diff = if got >= want { got - want } else { want - got };
    if diff <= eps {
        s.passed += 1;
        return true;
    }
    var a = fmt::Args { .. };
    fmt::args_f64(a, got, 6);
    fmt::args_f64(a, want, 6);
    fmt::args_f64(a, eps, 6);
    var msg: u8[>..] = [];
    let _ = fmt::format("got {}, want {} (eps={})", a, msg);
    record_fail(s, label, msg[..]);
    return false;
}

fn expect_eq_str(s: Suite&, got: const u8[:], want: const u8[:], label: const u8[:]) -> bool {
    if got == want {
        s.passed += 1;
        return true;
    }
    var first_diff: i64 = 0;
    let m = if got.len < want.len { got.len } else { want.len };
    while first_diff < m && got[first_diff] == want[first_diff] { first_diff += 1; }
    var a = fmt::Args { .. };
    fmt::args_i64(a, first_diff);
    fmt::args_str(a, got);
    fmt::args_str(a, want);
    var msg: u8[>..] = [];
    let _ = fmt::format("first diff at byte {}: got \"{}\", want \"{}\"", a, msg);
    record_fail(s, label, msg[..]);
    return false;
}

fn expect_contains(s: Suite&, hay: const u8[:], needle: const u8[:], label: const u8[:]) -> bool {
    if needle.len == 0 {
        s.passed += 1;
        return true;
    }
    if needle.len <= hay.len {
        for i in 0..(hay.len - needle.len + 1) {
            if hay[i..i + needle.len] == needle {
                s.passed += 1;
                return true;
            }
        }
    }
    var a = fmt::Args { .. };
    fmt::args_str(a, needle);
    fmt::args_str(a, hay);
    var msg: u8[>..] = [];
    let _ = fmt::format("missing substring \"{}\" in \"{}\"", a, msg);
    record_fail(s, label, msg[..]);
    return false;
}

fn format_summary(s: Suite&, out: u8[>..]&) {
    var a = fmt::Args { .. };
    fmt::args_str(a, s.name[..]);
    fmt::args_i64(a, s.passed);
    fmt::args_i64(a, s.passed + s.failed);
    fmt::args_i64(a, s.failed);
    let _ = fmt::format("suite {}: {}/{} passed, {} failed\n", a, out);
    if s.failures.len > 0 { out.append(s.failures[..]); }
}

// Micro-benchmark latency & throughput statistics computed over nanosecond samples.
struct BenchResult {
    samples:     i64 = 0,
    min_ns:      i64 = 0,
    max_ns:      i64 = 0,
    mean_ns:     f64 = 0.0,
    p50_ns:      i64 = 0,
    p95_ns:      i64 = 0,
    p99_ns:      i64 = 0,
    ops_per_sec: f64 = 0.0,
    mb_per_sec:  f64 = 0.0,
}

fn sort_i64(xs: i64[>..]&) {
    for i in 1..xs.len {
        let key = xs[i];
        var j = i;
        while j > 0 && xs[j - 1] > key {
            xs[j] = xs[j - 1];
            j -= 1;
        }
        xs[j] = key;
    }
}

fn percentile_sorted(sorted: const i64[:], pct: i64) -> i64 {
    let idx = ((sorted.len - 1) * pct) / 100;
    return sorted[idx];
}

fn bench_compute(samples_ns: const i64[:], bytes_per_iter: i64 = 0) -> BenchResult, bool {
    if samples_ns.len == 0 { return BenchResult { .. }, false; }
    var sorted: i64[>..] = [];
    var sum:    i64      = 0;
    for i in samples_ns.len {
        let v = if samples_ns[i] < 0 { 0 } else { samples_ns[i] };
        sorted.push(v);
        sum += v;
    }
    sort_i64(sorted);
    let mean = (sum as f64) / sorted.len;
    let ops = if mean > 0.0 { 1000000000.0 / mean } else { 0.0 };
    let mbps = if mean > 0.0 && bytes_per_iter > 0 {
        (bytes_per_iter * 1000000000.0) / (mean * 1048576.0)
    } else {
        0.0
    };
    return BenchResult {
        samples:     sorted.len,
        min_ns:      sorted[0],
        max_ns:      sorted[sorted.len - 1],
        mean_ns:     mean,
        p50_ns:      percentile_sorted(sorted[..], 50),
        p95_ns:      percentile_sorted(sorted[..], 95),
        p99_ns:      percentile_sorted(sorted[..], 99),
        ops_per_sec: ops,
        mb_per_sec:  mbps,
    }, true;
}

fn bench_format(name: const u8[:], b: BenchResult, out: u8[>..]&) {
    var a = fmt::Args { .. };
    fmt::args_str(a, name);
    fmt::args_i64(a, b.samples);
    fmt::args_i64(a, b.p50_ns);
    fmt::args_i64(a, b.p95_ns);
    fmt::args_i64(a, b.p99_ns);
    fmt::args_f64(a, b.ops_per_sec, 1);
    let _ = fmt::format("{:<20} n={} p50={}ns p95={}ns p99={}ns ops/s={}", a, out);
    if b.mb_per_sec > 0.0 {
        out.append(" MB/s=");
        fmt::format_float_fixed(b.mb_per_sec, 2, out);
    }
}

// ============================================================================
// Deterministic Testing Primitives (Blood-inspired M4):
//   - Tape: seeded xorshift64* PRNG driven by `k test --seed <u64>` (K_TEST_SEED)
//   - FakeClock: deterministic monotonic nanosecond clock
//   - MemFs: in-memory key-value filesystem for Hermetic tests
//   - CaptureConsole: in-memory stdout/stderr capture buffer
// ============================================================================

struct Tape {
    state: u64 = 0x9e3779b97f4a7c15,
    calls: u64 = 0,
}

pure fn tape_from_seed(seed: u64) -> Tape
    ensures non_zero_state: result.state != 0
{
    let s: u64 = if seed == 0 { 0x9e3779b97f4a7c15 } else { seed };
    return Tape { state: s, calls: 0 };
}

fn tape_seed_from_env(fallback: u64 = 1) -> u64 {
    var raw: u8[>..] = [];
    if !env("K_TEST_SEED", raw) || raw.len == 0 {
        return fallback;
    }
    var acc: u64 = 0;
    var saw_digit = false;
    for i in raw.len {
        let c = raw[i];
        if c >= '0' && c <= '9' {
            acc = acc * 10 + (c - '0');
            saw_digit = true;
        } else {
            break;
        }
    }
    if !saw_digit { return fallback; }
    return acc;
}

fn tape_default(fallback: u64 = 1) -> Tape {
    return tape_from_seed(tape_seed_from_env(fallback));
}

pure fn tape_step_u64(state: u64) -> u64 {
    var x: u64 = if state == 0 { 0x9e3779b97f4a7c15 } else { state };
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    return x;
}

fn tape_next_u64(t: Tape&) -> u64 {
    let x = tape_step_u64(t.state);
    t.state = x;
    t.calls += 1;
    return x * 0x2545F4914F6CDD1D;
}

pure fn tape_bound_u64(raw: u64, upper_exclusive: u64) -> u64
    requires pos: upper_exclusive > 0
    ensures in_range: result < upper_exclusive
{
    return raw % upper_exclusive;
}

pure fn tape_range_i64(raw: u64, lo: i64, hi: i64) -> i64
    requires ordered: lo <= hi
    requires safe_span: lo >= -4611686018427387903 && hi <= 4611686018427387903
    ensures in_bounds: result >= lo && result <= hi
{
    let span: u64 = ((hi - lo) + 1) as u64;
    let off:  u64 = raw % span;
    return lo + (off as i64);
}

fn tape_pick_u64(t: Tape&, upper_exclusive: u64) -> u64
    requires pos: upper_exclusive > 0
{
    return tape_bound_u64(tape_next_u64(t), upper_exclusive);
}

fn tape_pick_i64(t: Tape&, lo: i64, hi: i64) -> i64
    requires ordered: lo <= hi
    requires safe_span: lo >= -4611686018427387903 && hi <= 4611686018427387903
{
    return tape_range_i64(tape_next_u64(t), lo, hi);
}

fn tape_pick_bool(t: Tape&) -> bool {
    return (tape_next_u64(t) & 1) != 0;
}

fn tape_fill_bytes(t: Tape&, out: u8[>..]&, count: i64) {
    if count <= 0 { return; }
    for i in count {
        out.push((tape_next_u64(t) & 255) as u8);
    }
}

struct FakeClock {
    now_ns: i64 = 0,
}

pure fn fake_clock_add_ns(cur_ns: i64, delta_ns: i64) -> i64
    requires non_neg: cur_ns >= 0 && delta_ns >= 0
    requires no_overflow: delta_ns <= 9223372036854775807 - cur_ns
    ensures monotonic: result >= cur_ns && result == cur_ns + delta_ns
{
    return cur_ns + delta_ns;
}

fn fake_clock_advance(c: FakeClock&, delta_ns: i64) -> i64 {
    if delta_ns > 0 && c.now_ns >= 0 && delta_ns <= 9223372036854775807 - c.now_ns {
        c.now_ns = fake_clock_add_ns(c.now_ns, delta_ns);
    }
    return c.now_ns;
}

fn fake_clock_now_ns(c: FakeClock&) -> i64 {
    return c.now_ns;
}

fn fake_clock_sleep_ms(c: FakeClock&, ms: i64) {
    if ms > 0 && ms <= 9223372036854 {
        let _ = fake_clock_advance(c, ms * 1000000);
    }
}

root struct MemFs {
    paths:     u8[>..]  = [],
    path_offs: i64[>..] = [],
    path_lens: i64[>..] = [],
    blobs:     u8[>..]  = [],
    blob_offs: i64[>..] = [],
    blob_lens: i64[>..] = [],
}

fn memfs_find(fs: MemFs&, path: const u8[:]) -> i64 {
    for i in fs.path_offs.len {
        let off = fs.path_offs[i];
        let ln = fs.path_lens[i];
        if off >= 0 && ln >= 0 && off + ln <= fs.paths.len {
            if fs.paths[off..off + ln] == path {
                return i;
            }
        }
    }
    return -1;
}

fn memfs_write_text(fs: MemFs&, path: const u8[:], content: const u8[:]) -> bool {
    let idx = memfs_find(fs, path);
    if idx >= 0 {
        if content.len <= fs.blob_lens[idx] {
            let bo = fs.blob_offs[idx];
            for j in content.len { fs.blobs[bo + j] = content[j]; }
            fs.blob_lens[idx] = content.len;
            return true;
        }
        let boff = fs.blobs.len;
        fs.blobs.append(content);
        fs.blob_offs[idx] = boff;
        fs.blob_lens[idx] = content.len;
        return true;
    }
    let boff = fs.blobs.len;
    fs.blobs.append(content);
    let poff = fs.paths.len;
    fs.paths.append(path);
    fs.path_offs.push(poff);
    fs.path_lens.push(path.len);
    fs.blob_offs.push(boff);
    fs.blob_lens.push(content.len);
    return true;
}

fn memfs_read_text(fs: MemFs&, path: const u8[:], out: u8[>..]&) -> bool {
    let idx = memfs_find(fs, path);
    if idx < 0 { return false; }
    let off = fs.blob_offs[idx];
    let ln = fs.blob_lens[idx];
    if off < 0 || ln < 0 || off + ln > fs.blobs.len { return false; }
    out.append(fs.blobs[off..off + ln]);
    return true;
}

fn memfs_exists(fs: MemFs&, path: const u8[:]) -> bool {
    return memfs_find(fs, path) >= 0;
}

root struct CaptureConsole {
    stdout_buf: u8[>..] = [],
    stderr_buf: u8[>..] = [],
}

fn capture_console_write(cc: CaptureConsole&, msg: const u8[:]) {
    cc.stdout_buf.append(msg);
}

fn capture_console_write_err(cc: CaptureConsole&, msg: const u8[:]) {
    cc.stderr_buf.append(msg);
}
