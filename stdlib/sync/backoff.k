// The K standard library: `sync.backoff` — pure-K bounded exponential backoff
// with deterministic SplitMix64 decorrelated jitter and formally verified
// overflow-free `[base_ms, max_ms]` delay bounds.

namespace backoff;

import std;

struct Policy {
    base_ms:      i64 = 100,
    max_ms:       i64 = 30000,
    max_attempts: i64 = 8,
}

struct State {
    policy:  Policy = Policy { .. },
    attempt: i64    = 0,
    cur_cap: i64    = 100,
    rng:     u64    = 0x9e3779b97f4a7c15,
}

fn backoff_valid_policy(base_ms: i64, max_ms: i64, max_attempts: i64) -> bool
    ensures valid: result == (1 <= base_ms && base_ms <= max_ms && max_ms <= 3600000 && 1 <= max_attempts && max_attempts <= 64)
{
    return 1 <= base_ms && base_ms <= max_ms && max_ms <= 3600000 && 1 <= max_attempts && max_attempts <= 64;
}

fn backoff_double_capped(cur: i64, max_ms: i64) -> i64
    requires 1 <= cur && cur <= max_ms && max_ms <= 3600000
    ensures bounded: cur <= result && result <= max_ms
{
    let dbl = cur * 2;
    if dbl > max_ms { return max_ms; }
    return dbl;
}

fn backoff_pick_jitter(base_ms: i64, cap_ms: i64, raw: i64) -> i64
    requires 1 <= base_ms && base_ms <= cap_ms && cap_ms <= 3600000 && 0 <= raw
    ensures in_range: base_ms <= result && result <= cap_ms
{
    let span = cap_ms - base_ms + 1;
    return base_ms + (raw % span);
}

fn init(base_ms: i64, max_ms: i64, max_attempts: i64, seed: u64 = 1) -> State {
    let ok = backoff_valid_policy(base_ms, max_ms, max_attempts);
    let b = if ok { base_ms } else { 100 };
    let m = if ok { max_ms } else { 30000 };
    let a = if ok { max_attempts } else { 8 };
    let s = if seed == 0 { 0x9e3779b97f4a7c15 } else { seed };
    return State {
        policy:  Policy { base_ms: b, max_ms: m, max_attempts: a },
        attempt: 0,
        cur_cap: b,
        rng:     s,
    };
}

fn reset(st: State&) {
    st.attempt = 0;
    st.cur_cap = st.policy.base_ms;
}

fn exhausted(st: const State&) -> bool {
    return st.attempt >= st.policy.max_attempts;
}

fn next_rand_nonneg(st: State&) -> i64 {
    st.rng += 0x9e3779b97f4a7c15;
    var z = st.rng;
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
    return ((z ^ (z >> 31)) & 0x7fffffffffffffff) as! i64;
}

// Compute the next retry delay in ms (returns -1 when attempts are exhausted).
fn next_delay_ms(st: State&) -> i64 {
    if exhausted(st) { return -1; }
    let r = next_rand_nonneg(st);
    let delay = backoff_pick_jitter(st.policy.base_ms, st.cur_cap, r);
    st.attempt += 1;
    st.cur_cap = backoff_double_capped(st.cur_cap, st.policy.max_ms);
    return delay;
}
