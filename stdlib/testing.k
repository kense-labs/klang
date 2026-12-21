// The K standard library: `testing` — structured test suites with diagnostic
// assertion diffs and micro-benchmarking statistics (min/mean/P50/P95/P99/throughput).

namespace testing;

import std;
import fmt;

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
