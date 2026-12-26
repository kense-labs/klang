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
// Deterministic Testing Primitives (Blood-inspired M4 & v1.2 Transparent Provide):
//   - Tape: seeded xorshift64* PRNG driven by `k test --seed <u64>` (K_TEST_SEED)
//   - FakeClock: deterministic monotonic nanosecond clock + virtual async timer wheel
//   - MemFs: in-memory key-value filesystem for Hermetic tests (`provide { Fs = &mem }`)
//   - CaptureConsole: in-memory stdout/stderr capture buffer
// ============================================================================

extern fn rt_provide_fs_push() -> u64 = "k_provide_fs_push";
extern fn rt_provide_fs_pop(id: u64) = "k_provide_fs_pop";
extern fn rt_provide_fs_read(id: u64, path: const u8[:], out: u8[>..]&) -> bool = "k_provide_fs_read";
extern fn rt_provide_fs_write(id: u64, path: const u8[:], data: const u8[:], append: u8) -> bool = "k_provide_fs_write";
extern fn rt_provide_fs_exists(id: u64, path: const u8[:]) -> bool = "k_provide_fs_exists";
extern fn rt_provide_fs_count(id: u64) -> i64 = "k_provide_fs_count";
extern fn rt_provide_fs_entry(id: u64, idx: i64, path_out: u8[>..]&, data_out: u8[>..]&) -> bool = "k_provide_fs_entry";
extern fn rt_provide_clock_push(initial_ns: i64) -> u64 = "k_provide_clock_push";
extern fn rt_provide_clock_pop(id: u64) -> i64 = "k_provide_clock_pop";
extern fn rt_provide_clock_now(id: u64) -> i64 = "k_provide_clock_now";
extern fn rt_provide_clock_advance(id: u64, delta_ns: i64) -> i64 = "k_provide_clock_advance";
extern fn rt_provide_env_push() -> u64 = "k_provide_env_push";
extern fn rt_provide_env_pop(id: u64) = "k_provide_env_pop";
extern fn rt_provide_env_set(id: u64, name: const u8[:], val: const u8[:]) -> bool = "k_provide_env_set";
extern fn rt_provide_env_get(id: u64, name: const u8[:], out: u8[>..]&) -> bool = "k_provide_env_get";
extern fn rt_provide_env_unset(id: u64, name: const u8[:]) -> bool = "k_provide_env_unset";
extern fn rt_provide_env_count(id: u64) -> i64 = "k_provide_env_count";
extern fn rt_provide_env_entry(id: u64, idx: i64, name_out: u8[>..]&, val_out: u8[>..]&) -> bool = "k_provide_env_entry";
extern fn rt_provide_rand_push(seed: u64) -> u64 = "k_provide_rand_push";
extern fn rt_provide_rand_pop(id: u64) -> u64 = "k_provide_rand_pop";
extern fn rt_provide_rand_state(id: u64) -> u64 = "k_provide_rand_state";
extern fn rt_provide_console_push() -> u64 = "k_provide_console_push";
extern fn rt_provide_console_pop(id: u64, out_dst: u8[>..]&, err_dst: u8[>..]&) = "k_provide_console_pop";

pure fn provide_depth_valid(depth: i64) -> bool
    requires non_neg: depth >= 0
    ensures valid_range: result == (depth <= 16)
{
    return depth <= 16;
}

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
    now_ns:  i64 = 0,
    vclk_id: u64 = 0,
}

pure fn fake_clock_add_ns(cur_ns: i64, delta_ns: i64) -> i64
    requires non_neg: cur_ns >= 0 && delta_ns >= 0
    requires no_overflow: delta_ns <= 9223372036854775807 - cur_ns
    ensures monotonic: result >= cur_ns && result == cur_ns + delta_ns
{
    return cur_ns + delta_ns;
}

fn fake_clock_advance(c: FakeClock&, delta_ns: i64) -> i64 {
    if c.vclk_id != 0 {
        c.now_ns = rt_provide_clock_advance(c.vclk_id, delta_ns);
        return c.now_ns;
    }
    if delta_ns > 0 && c.now_ns >= 0 && delta_ns <= 9223372036854775807 - c.now_ns {
        c.now_ns = fake_clock_add_ns(c.now_ns, delta_ns);
    }
    return c.now_ns;
}

fn fake_clock_now_ns(c: FakeClock&) -> i64 {
    if c.vclk_id != 0 {
        c.now_ns = rt_provide_clock_now(c.vclk_id);
    }
    return c.now_ns;
}

fn fake_clock_sleep_ms(c: FakeClock&, ms: i64) {
    if ms > 0 && ms <= 9223372036854 {
        let _ = fake_clock_advance(c, ms * 1000000);
    }
}

// Scoped runtime install/uninstall hooks automatically wired by `provide { Clock = &clk }`.
fn provide_clock_enter(c: FakeClock&) -> u64 {
    let tok = rt_provide_clock_push(c.now_ns);
    c.vclk_id = tok;
    return tok;
}

fn provide_clock_exit(tok: u64, c: FakeClock&) {
    c.now_ns = rt_provide_clock_pop(tok);
    c.vclk_id = 0;
}

root struct MemFs {
    paths:     u8[>..]  = [],
    path_offs: i64[>..] = [],
    path_lens: i64[>..] = [],
    blobs:     u8[>..]  = [],
    blob_offs: i64[>..] = [],
    blob_lens: i64[>..] = [],
    vfs_id:    u64      = 0,
}

fn memfs_find(fs: MemFs&, path: const u8[:]) -> i64 {
    for i in fs.path_offs.len {
        let off = fs.path_offs[i];
        if fs.paths[off..off + fs.path_lens[i]] == path {
            return i;
        }
    }
    return -1;
}

fn memfs_write_local(fs: MemFs&, path: const u8[:], content: const u8[:]) -> bool {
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

fn memfs_write_text(fs: MemFs&, path: const u8[:], content: const u8[:]) -> bool {
    if fs.vfs_id != 0 {
        return rt_provide_fs_write(fs.vfs_id, path, content, 0);
    }
    return memfs_write_local(fs, path, content);
}

fn memfs_read_text(fs: MemFs&, path: const u8[:], out: u8[>..]&) -> bool {
    if fs.vfs_id != 0 {
        return rt_provide_fs_read(fs.vfs_id, path, out);
    }
    let idx = memfs_find(fs, path);
    if idx < 0 { return false; }
    let off = fs.blob_offs[idx];
    out.append(fs.blobs[off..off + fs.blob_lens[idx]]);
    return true;
}

fn memfs_exists(fs: MemFs&, path: const u8[:]) -> bool {
    if fs.vfs_id != 0 {
        return rt_provide_fs_exists(fs.vfs_id, path);
    }
    return memfs_find(fs, path) >= 0;
}

// Scoped runtime install/uninstall hooks automatically wired by `provide { Fs = &mem }`.
fn provide_fs_enter(fs: MemFs&) -> u64 {
    let tok = rt_provide_fs_push();
    for i in fs.path_offs.len {
        let po = fs.path_offs[i];
        let pl = fs.path_lens[i];
        let bo = fs.blob_offs[i];
        let bl = fs.blob_lens[i];
        let _ = rt_provide_fs_write(tok, fs.paths[po..po + pl], fs.blobs[bo..bo + bl], 0);
    }
    fs.vfs_id = tok;
    return tok;
}

fn provide_fs_exit(tok: u64, fs: MemFs&) {
    fs.paths.clear();
    fs.path_offs.clear();
    fs.path_lens.clear();
    fs.blobs.clear();
    fs.blob_offs.clear();
    fs.blob_lens.clear();
    let n = rt_provide_fs_count(tok);
    var pbuf: u8[>..] = [];
    var dbuf: u8[>..] = [];
    for i in n {
        pbuf.clear();
        dbuf.clear();
        if rt_provide_fs_entry(tok, i, pbuf, dbuf) {
            let _ = memfs_write_local(fs, pbuf[..], dbuf[..]);
        }
    }
    fs.vfs_id = 0;
    rt_provide_fs_pop(tok);
}

// Scoped in-memory environment for hermetic `provide { Env = env }` tests.
root struct FakeEnv {
    keys:     u8[>..]  = [],
    key_offs: i64[>..] = [],
    key_lens: i64[>..] = [],
    vals:     u8[>..]  = [],
    val_offs: i64[>..] = [],
    val_lens: i64[>..] = [],
    venv_id:  u64      = 0,
}

fn fake_env_find_local(e: const FakeEnv&, name: const u8[:]) -> i64 {
    for i in e.key_offs.len {
        let off = e.key_offs[i];
        let ln = e.key_lens[i];
        if ln == name.len && e.keys[off..off + ln] == name { return i; }
    }
    return -1;
}

fn fake_env_set_local(e: FakeEnv&, name: const u8[:], val: const u8[:]) -> bool {
    if name.len == 0 { return false; }
    let idx = fake_env_find_local(e, name);
    let vo = e.vals.len;
    e.vals.append(val);
    if idx >= 0 {
        e.val_offs[idx] = vo;
        e.val_lens[idx] = val.len;
        return true;
    }
    e.key_offs.push(e.keys.len);
    e.key_lens.push(name.len);
    e.keys.append(name);
    e.val_offs.push(vo);
    e.val_lens.push(val.len);
    return true;
}

fn fake_env_set(e: FakeEnv&, name: const u8[:], val: const u8[:]) -> bool {
    if e.venv_id != 0 { return rt_provide_env_set(e.venv_id, name, val); }
    return fake_env_set_local(e, name, val);
}

fn fake_env_get(e: const FakeEnv&, name: const u8[:], out: u8[>..]&) -> bool {
    if e.venv_id != 0 { return rt_provide_env_get(e.venv_id, name, out); }
    let idx = fake_env_find_local(e, name);
    if idx < 0 { return false; }
    let vo = e.val_offs[idx];
    let vl = e.val_lens[idx];
    out.append(e.vals[vo..vo + vl]);
    return true;
}

fn fake_env_unset(e: FakeEnv&, name: const u8[:]) -> bool {
    if e.venv_id != 0 { return rt_provide_env_unset(e.venv_id, name); }
    let idx = fake_env_find_local(e, name);
    if idx < 0 { return false; }
    let last = e.key_offs.len - 1;
    if idx != last {
        e.key_offs[idx] = e.key_offs[last];
        e.key_lens[idx] = e.key_lens[last];
        e.val_offs[idx] = e.val_offs[last];
        e.val_lens[idx] = e.val_lens[last];
    }
    e.key_offs.pop();
    e.key_lens.pop();
    e.val_offs.pop();
    e.val_lens.pop();
    return true;
}

fn provide_env_enter(e: FakeEnv&) -> u64 {
    let tok = rt_provide_env_push();
    for i in e.key_offs.len {
        let ko = e.key_offs[i];
        let kl = e.key_lens[i];
        let vo = e.val_offs[i];
        let vl = e.val_lens[i];
        let _ = rt_provide_env_set(tok, e.keys[ko..ko + kl], e.vals[vo..vo + vl]);
    }
    e.venv_id = tok;
    return tok;
}

fn provide_env_exit(tok: u64, e: FakeEnv&) {
    e.keys.clear();
    e.key_offs.clear();
    e.key_lens.clear();
    e.vals.clear();
    e.val_offs.clear();
    e.val_lens.clear();
    let n = rt_provide_env_count(tok);
    var kbuf: u8[>..] = [];
    var vbuf: u8[>..] = [];
    for i in n {
        kbuf.clear();
        vbuf.clear();
        if rt_provide_env_entry(tok, i, kbuf, vbuf) {
            let _ = fake_env_set_local(e, kbuf[..], vbuf[..]);
        }
    }
    e.venv_id = 0;
    rt_provide_env_pop(tok);
}

// Scoped deterministic PRNG for hermetic `provide { Rand = rng }` tests.
struct FakeRng {
    seed:     u64 = 1,
    state:    u64 = 0,
    vrand_id: u64 = 0,
}

pure fn fake_rng_effective_seed(seed: u64) -> u64
    ensures non_zero: result != 0
{
    return if seed == 0 { 0x9e3779b97f4a7c15 } else { seed };
}

fn fake_rng_state(r: FakeRng&) -> u64 {
    if r.vrand_id != 0 { r.state = rt_provide_rand_state(r.vrand_id); }
    return r.state;
}

fn provide_rand_enter(r: FakeRng&) -> u64 {
    let eff = fake_rng_effective_seed(r.seed);
    let tok = rt_provide_rand_push(eff);
    r.state = eff;
    r.vrand_id = tok;
    return tok;
}

fn provide_rand_exit(tok: u64, r: FakeRng&) {
    r.state = rt_provide_rand_pop(tok);
    r.vrand_id = 0;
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

fn provide_console_enter(cc: CaptureConsole&) -> u64 {
    let _ = cc;
    return rt_provide_console_push();
}

fn provide_console_exit(tok: u64, cc: CaptureConsole&) {
    rt_provide_console_pop(tok, cc.stdout_buf, cc.stderr_buf);
}

// ============================================================================
// First-Class Property-Based Testing + Integrated Choice-Stream Shrinking (v1.2):
//   - ShrinkTape: records/replays choice streams driven by K_TEST_SEED / K_TEST_REPLAY
//   - 3-phase shrinking (zeroing, overflow-safe binary search, suffix trim)
//   - Emits copy-pasteable `--replay <spec>` (parsed into `k test --json`)
// ============================================================================

pure fn shrink_mid_u64(lo: u64, hi: u64) -> u64
    requires ordered: lo <= hi
    ensures in_bounds: result >= lo && result <= hi && (lo == hi || result < hi)
{
    return lo + (hi - lo) / 2;
}

pure fn prop_valid_iters(iters: i64) -> bool
    ensures exact: result == (iters >= 1 && iters <= 1000000)
{
    return iters >= 1 && iters <= 1000000;
}

pure fn replay_hex_nibble(ci: i32) -> i32
    requires byte_range: ci >= 0 && ci <= 255
    ensures valid: result >= -1 && result <= 15
{
    var r: i32 = -1;
    if ci >= 48 && ci <= 57 { r = ci - 48; }
    if ci >= 97 && ci <= 102 { r = ci - 87; }
    if ci >= 65 && ci <= 70 { r = ci - 55; }
    return r;
}

root struct ShrinkTape {
    rng:       Tape     = Tape { .. },
    recording: bool     = false,
    replaying: bool     = false,
    choices:   u64[>..] = [],
    cursor:    i64      = 0,
}

fn shrink_tape_pick_u64(t: ShrinkTape&, upper_exclusive: u64) -> u64
    requires pos: upper_exclusive > 0
{
    if t.replaying && t.cursor < t.choices.len {
        let raw = t.choices[t.cursor];
        t.cursor += 1;
        return tape_bound_u64(raw, upper_exclusive);
    }
    let v = tape_pick_u64(t.rng, upper_exclusive);
    if t.recording {
        t.choices.push(v);
    }
    t.cursor += 1;
    return v;
}

fn shrink_tape_pick_i64(t: ShrinkTape&, lo: i64, hi: i64) -> i64
    requires ordered: lo <= hi
    requires safe_span: lo >= -4611686018427387903 && hi <= 4611686018427387903
{
    let span: u64 = ((hi - lo) + 1) as u64;
    let off = shrink_tape_pick_u64(t, span);
    return lo + (off as i64);
}

fn shrink_tape_pick_bool(t: ShrinkTape&) -> bool {
    return shrink_tape_pick_u64(t, 2) != 0;
}

fn shrink_tape_pick_bytes(t: ShrinkTape&, max_len: i64, out: u8[>..]&) {
    out.clear();
    if max_len <= 0 { return; }
    let n = shrink_tape_pick_u64(t, (max_len + 1) as u64) as i64;
    for _ in n {
        out.push(shrink_tape_pick_u64(t, 256) as u8);
    }
}

fn replay_encode(choices: const u64[:], out: u8[>..]&) {
    let hex = "0123456789abcdef";
    for i in choices.len {
        if i > 0 { out.push('-'); }
        var v = choices[i];
        if v == 0 {
            out.push('0');
        } else {
            var tmp: u8[16] = [0; 16];
            var n:   i64    = 0;
            while v > 0 && n < 16 {
                tmp[n] = hex[(v & 15) as i64];
                v = v >> 4;
                n += 1;
            }
            var j = n - 1;
            while j >= 0 {
                out.push(tmp[j]);
                j -= 1;
            }
        }
    }
}

fn replay_decode(spec: const u8[:], out: u64[>..]&) -> bool {
    out.clear();
    if spec.len == 0 { return false; }
    var i: i64 = 0;
    while i < spec.len {
        var acc:    u64 = 0;
        var digits: i64 = 0;
        while i < spec.len && spec[i] != '-' {
            let nib = replay_hex_nibble(spec[i]);
            if nib < 0 || digits >= 16 { return false; }
            acc = (acc << 4) | (nib as u64);
            digits += 1;
            i += 1;
        }
        if digits == 0 { return false; }
        out.push(acc);
        if i < spec.len && spec[i] == '-' { i += 1; }
    }
    return out.len > 0;
}

fn prop_eval_replay<Prop>(choices: const u64[:], used_out: i64&) -> bool {
    var rt = ShrinkTape { rng: tape_from_seed(1), recording: false, replaying: true, cursor: 0, .. };
    for i in choices.len { rt.choices.push(choices[i]); }
    let ok = Prop(rt);
    used_out = rt.cursor;
    return ok;
}

fn prop_shrink_choices<Prop>(best: u64[>..]&) -> i64 {
    var steps: i64 = 0;
    var used:  i64 = best.len;
    for _ in 4 {
        var improved = false;
        // Phase 1 & 2: zeroing + overflow-safe binary search minimization per choice
        var i: i64 = 0;
        while i < best.len {
            let orig = best[i];
            if orig > 0 {
                best[i] = 0;
                steps += 1;
                let ok0 = prop_eval_replay(best[..], used) { t => Prop(t) };
                if !ok0 {
                    improved = true;
                } else {
                    var lo: u64 = 0;
                    var hi: u64 = orig;
                    while lo + 1 < hi {
                        let mid = shrink_mid_u64(lo, hi);
                        best[i] = mid;
                        steps += 1;
                        let okm = prop_eval_replay(best[..], used) { t => Prop(t) };
                        if !okm {
                            hi = mid;
                            improved = true;
                        } else {
                            lo = mid;
                        }
                    }
                    best[i] = hi;
                }
            }
            i += 1;
        }
        // Phase 3: suffix trim beyond last consumed choice
        let _ = prop_eval_replay(best[..], used) { t => Prop(t) };
        if used >= 0 && used < best.len {
            best.pop_n(best.len - used);
            improved = true;
        }
        if !improved { break; }
    }
    return steps;
}

fn prop_env_iters(fallback: i64) -> i64 {
    var raw: u8[>..] = [];
    if !env("K_TEST_PROP_ITERS", raw) || raw.len == 0 { return fallback; }
    var acc: i64 = 0;
    var any = false;
    for i in raw.len {
        let c = raw[i];
        if c >= '0' && c <= '9' && acc < 1000000 {
            acc = acc * 10 + (c - '0');
            any = true;
        } else {
            break;
        }
    }
    return if any && prop_valid_iters(acc) { acc } else { fallback };
}

fn prop_check<Prop>(name: const u8[:], default_iters: i64) -> bool {
    let seed = tape_seed_from_env(1);
    var replay_env: u8[>..] = [];
    if env("K_TEST_REPLAY", replay_env) && replay_env.len > 0 {
        var rchoices: u64[>..] = [];
        if replay_decode(replay_env[..], rchoices) {
            var used: i64 = 0;
            let rok = prop_eval_replay(rchoices[..], used) { t => Prop(t) };
            if rok {
                return true;
            }
            var msg: u8[>..] = "property failed on replay: ";
            msg.append(name);
            msg.append("\nK_PROP_SEED=");
            var sb: u8[>..] = [];
            var sv = seed;
            if sv == 0 { sb.push('0'); } else {
                var td: u8[20] = [0; 20];
                var tn: i64    = 0;
                while sv > 0 && tn < 20 { td[tn] = '0' + ((sv % 10) as u8); sv /= 10; tn += 1; }
                var tj = tn - 1;
                while tj >= 0 { sb.push(td[tj]); tj -= 1; }
            }
            msg.append(sb[..]);
            msg.append("\nK_PROP_REPLAY=");
            msg.append(replay_env[..]);
            msg.append("\n");
            write_stdout(msg[..]);
            return false;
        }
    }

    let iters = prop_env_iters(if prop_valid_iters(default_iters) { default_iters } else { 200 });
    var master = tape_from_seed(seed);
    for iter in iters {
        let iter_seed = tape_next_u64(master);
        var st = ShrinkTape { rng: tape_from_seed(iter_seed), recording: true, replaying: false, cursor: 0, .. };
        if !Prop(st) {
            let orig_len = st.choices.len;
            var best: u64[>..] = [];
            for j in orig_len { best.push(st.choices[j]); }
            let shrink_steps = prop_shrink_choices(best) { t => Prop(t) };
            var rep: u8[>..] = [];
            replay_encode(best[..], rep);
            var msg: u8[>..] = "property failed: ";
            msg.append(name);
            msg.append(" (shrunk in ");
            var d1: u8[20] = [0; 20];
            var n1: i64    = 0;
            var v1 = shrink_steps;
            if v1 <= 0 { msg.push('0'); } else {
                while v1 > 0 && n1 < 20 { d1[n1] = '0' + ((v1 % 10) as u8); v1 /= 10; n1 += 1; }
                var j1 = n1 - 1;
                while j1 >= 0 { msg.push(d1[j1]); j1 -= 1; }
            }
            msg.append(" steps)\nK_PROP_SEED=");
            var sv = seed;
            if sv == 0 { msg.push('0'); } else {
                var td: u8[20] = [0; 20];
                var tn: i64    = 0;
                while sv > 0 && tn < 20 { td[tn] = '0' + ((sv % 10) as u8); sv /= 10; tn += 1; }
                var tj = tn - 1;
                while tj >= 0 { msg.push(td[tj]); tj -= 1; }
            }
            msg.append("\nK_PROP_REPLAY=");
            msg.append(rep[..]);
            msg.append("\nreplay with: k test --filter ");
            msg.append(name);
            msg.append(" --replay ");
            msg.append(rep[..]);
            msg.append("\n");
            write_stdout(msg[..]);
            return false;
        }
    }
    return true;
}

fn prop_assert<Prop>(name: const u8[:], default_iters: i64) {
    assert(prop_check(name, default_iters) { t => Prop(t) });
}

// ============================================================================
// Inline Snapshot Testing (`k test --update`, MoonBit `inspect`-inspired):
//   - `check_snapshot(id, actual, expected) -> bool`
//   - `expect_snapshot(id, actual, expected)` (1-line asserting wrapper)
//   - `suite_expect_snapshot(s, id, actual, expected) -> bool`
// ============================================================================

fn snapshot_append_i64(out: u8[>..]&, v: i64) {
    var a = fmt::Args { .. };
    fmt::args_i64(a, v);
    let _ = fmt::format("{}", a, out);
}

fn snapshot_record_update(id: const u8[:], actual: const u8[:]) -> bool {
    var out_path: u8[>..] = [];
    if !env("K_TEST_SNAPSHOT_OUT", out_path) || out_path.len == 0 { return false; }
    var rec: u8[>..] = [];
    snapshot_append_i64(rec, id.len);
    rec.push(':');
    rec.append(id);
    snapshot_append_i64(rec, actual.len);
    rec.push(':');
    rec.append(actual);
    rec.push('\n');
    return append_file(out_path[..], rec[..]);
}

fn snapshot_append_json_str(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for i in 0..s.len {
        let c = s[i];
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else { out.push(c); }
    }
    out.push('"');
}

fn snapshot_emit_diff_json(kind: const u8[:], id: const u8[:], expected: const u8[:], actual: const u8[:]) {
    var line: u8[>..] = "K_TEST_DIFF_JSON={\"kind\":";
    snapshot_append_json_str(line, kind);
    if id.len > 0 {
        line.append(",\"id\":");
        snapshot_append_json_str(line, id);
    }
    line.append(",\"expected\":");
    snapshot_append_json_str(line, expected);
    line.append(",\"actual\":");
    snapshot_append_json_str(line, actual);
    line.append("}\n");
    write_stdout(line[..]);
}

fn check_eq_str(actual: const u8[:], expected: const u8[:]) -> bool {
    if actual == expected { return true; }
    snapshot_emit_diff_json("eq_str", "", expected, actual);
    var a = fmt::Args { .. };
    fmt::args_str(a, expected);
    fmt::args_str(a, actual);
    var msg: u8[>..] = [];
    let _ = fmt::format("expect_eq_str mismatch:\n  expected: \"{}\"\n  actual:   \"{}\"\n", a, msg);
    write_stdout(msg[..]);
    return false;
}

fn expect_eq_str(actual: const u8[:], expected: const u8[:]) {
    assert(check_eq_str(actual, expected));
}

fn check_snapshot(id: const u8[:], actual: const u8[:], expected: const u8[:]) -> bool {
    if actual == expected { return true; }
    if snapshot_record_update(id, actual) { return true; }
    snapshot_emit_diff_json("snapshot", id, expected, actual);
    var a = fmt::Args { .. };
    fmt::args_str(a, id);
    fmt::args_str(a, expected);
    fmt::args_str(a, actual);
    var msg: u8[>..] = [];
    let _ = fmt::format("snapshot '{}' mismatch:\n  expected: \"{}\"\n  actual:   \"{}\"\nhint: run `k test --update` to accept the new snapshot\n", a, msg);
    write_stdout(msg[..]);
    return false;
}

fn expect_snapshot(id: const u8[:], actual: const u8[:], expected: const u8[:]) {
    assert(check_snapshot(id, actual, expected));
}

fn suite_expect_snapshot(s: Suite&, id: const u8[:], actual: const u8[:], expected: const u8[:]) -> bool {
    if actual == expected {
        s.passed += 1;
        return true;
    }
    if snapshot_record_update(id, actual) {
        s.passed += 1;
        return true;
    }
    var a = fmt::Args { .. };
    fmt::args_str(a, expected);
    fmt::args_str(a, actual);
    var msg: u8[>..] = [];
    let _ = fmt::format("snapshot mismatch: expected \"{}\", actual \"{}\" (run `k test --update`)", a, msg);
    record_fail(s, id, msg[..]);
    return false;
}
