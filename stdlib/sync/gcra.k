// The K standard library: `sync.gcra` — pure-K Generic Cell Rate Algorithm
// (GCRA / virtual-scheduling TAT rate limiter) with formally verified emission
// interval, burst tolerance, TAT monotonicity, and retry-after invariants.

namespace gcra;

import std;

struct Limiter {
    emission_ns: i64 = 1000000,
    burst:       i64 = 1,
    tat_ns:      i64 = 0,
}

fn gcra_valid_params(emission_ns: i64, burst: i64) -> bool
    ensures valid: result == (emission_ns >= 1 && burst >= 1)
{
    return emission_ns >= 1 && burst >= 1;
}

fn gcra_burst_window(emission_ns: i64, burst: i64) -> i64
    requires 1 <= emission_ns && emission_ns <= 1000000000 && 1 <= burst && burst <= 1000000
    ensures pos: result == emission_ns * burst && result >= 1
{
    return emission_ns * burst;
}

fn gcra_next_tat(tat: i64, now_ns: i64, emission_ns: i64) -> i64
    requires 0 <= tat && tat <= 1000000000000 && 0 <= now_ns && now_ns <= 1000000000000 && 1 <= emission_ns && emission_ns <= 1000000000
    ensures advances: result >= tat + emission_ns && result >= now_ns + emission_ns
{
    let base = if tat > now_ns { tat } else { now_ns };
    return base + emission_ns;
}

fn gcra_retry_wait(allow_at: i64, now_ns: i64) -> i64
    requires 0 <= allow_at && allow_at <= 1000000000000 && 0 <= now_ns && now_ns <= 1000000000000
    ensures nonneg: result >= 0 && (now_ns >= allow_at || result == allow_at - now_ns)
{
    return if allow_at > now_ns { allow_at - now_ns } else { 0 };
}

fn init(lim: Limiter&, emission_ns: i64, burst: i64) -> bool {
    if !gcra_valid_params(emission_ns, burst) { return false; }
    lim.emission_ns = emission_ns;
    lim.burst = burst;
    lim.tat_ns = 0;
    return true;
}

fn allow(lim: Limiter&, now_ns: i64) -> bool {
    let tau = gcra_burst_window(lim.emission_ns, lim.burst);
    let new_tat = gcra_next_tat(lim.tat_ns, now_ns, lim.emission_ns);
    let allow_at = new_tat - tau;
    if now_ns < allow_at { return false; }
    lim.tat_ns = new_tat;
    return true;
}

fn retry_after_ns(lim: const Limiter&, now_ns: i64) -> i64 {
    let tau = gcra_burst_window(lim.emission_ns, lim.burst);
    let new_tat = gcra_next_tat(lim.tat_ns, now_ns, lim.emission_ns);
    let allow_at = new_tat - tau;
    if allow_at <= 0 { return 0; }
    return gcra_retry_wait(allow_at, now_ns);
}

fn reset(lim: Limiter&) {
    lim.tat_ns = 0;
}
