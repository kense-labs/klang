// The K standard library: `resilience` — enterprise fault-tolerance patterns:
// 1. `CircuitBreaker`: Closed -> Open -> Half-Open finite state machine with bounded probes
// 2. `backoff_delay_ms`: overflow-safe exponential backoff with optional deterministic full jitter
// 3. `RetryBudget`: Envoy/Finagle-style token budget preventing cascading retry storms

namespace resilience;

import std;
import time;

const CB_CLOSED:    i32 = 0;
const CB_OPEN:      i32 = 1;
const CB_HALF_OPEN: i32 = 2;

struct CircuitBreaker {
    state:               i32 = 0,
    fail_threshold:      i64 = 5,
    open_cooldown_ns:    i64 = 5000000000,
    half_open_max:       i64 = 1,
    consecutive_fails:   i64 = 0,
    half_open_in_flight: i64 = 0,
    open_until_ns:       i64 = 0,
}

fn cb_init(cb: CircuitBreaker&, fail_threshold: i64 = 5, open_cooldown_ms: i64 = 5000, half_open_max: i64 = 1) {
    cb.fail_threshold = if fail_threshold < 1 { 1 } else { fail_threshold };
    let cool_ms = if open_cooldown_ms < 1 { 1 } else { open_cooldown_ms };
    cb.open_cooldown_ns = cool_ms * 1000000;
    cb.half_open_max = if half_open_max < 1 { 1 } else { half_open_max };
    cb_reset(cb);
}

fn cb_reset(cb: CircuitBreaker&)
    ensures closed: cb.state == 0 && cb.consecutive_fails == 0 && cb.half_open_in_flight == 0 && cb.open_until_ns == 0
{
    cb.state = CB_CLOSED;
    cb.consecutive_fails = 0;
    cb.half_open_in_flight = 0;
    cb.open_until_ns = 0;
}

fn cb_state_at(cb: CircuitBreaker&, now_ns: i64) -> i32
    ensures state_ok: (cb.state == 1 && now_ns >= cb.open_until_ns && result == 2) || ((cb.state != 1 || now_ns < cb.open_until_ns) && result == cb.state)
{
    if cb.state == CB_OPEN && now_ns >= cb.open_until_ns {
        return CB_HALF_OPEN;
    }
    return cb.state;
}

fn cb_state(cb: CircuitBreaker&) -> i32 {
    return cb_state_at(cb, time::monotonic_ns());
}

// Check whether a request is permitted at timestamp `now_ns`; transitions Open -> Half-Open after cooldown.
fn cb_allow_at(cb: CircuitBreaker&, now_ns: i64) -> bool {
    if cb.state == CB_CLOSED { return true; }
    if cb.state == CB_OPEN {
        if now_ns < cb.open_until_ns { return false; }
        cb.state = CB_HALF_OPEN;
        cb.half_open_in_flight = 0;
    }
    if cb.half_open_in_flight >= cb.half_open_max { return false; }
    cb.half_open_in_flight += 1;
    return true;
}

fn cb_allow(cb: CircuitBreaker&) -> bool {
    return cb_allow_at(cb, time::monotonic_ns());
}

fn cb_record_success(cb: CircuitBreaker&) {
    cb.consecutive_fails = 0;
    if cb.state == CB_HALF_OPEN {
        cb.state = CB_CLOSED;
        cb.half_open_in_flight = 0;
        cb.open_until_ns = 0;
    }
}

fn cb_record_failure_at(cb: CircuitBreaker&, now_ns: i64) {
    if cb.state == CB_HALF_OPEN {
        cb.state = CB_OPEN;
        cb.half_open_in_flight = 0;
        cb.open_until_ns = now_ns + cb.open_cooldown_ns;
        return;
    }
    cb.consecutive_fails += 1;
    if cb.consecutive_fails >= cb.fail_threshold {
        cb.state = CB_OPEN;
        cb.open_until_ns = now_ns + cb.open_cooldown_ns;
    }
}

fn cb_record_failure(cb: CircuitBreaker&) {
    cb_record_failure_at(cb, time::monotonic_ns());
}

// ============================================================================
// Overflow-safe Exponential Backoff with Deterministic Full Jitter
// ============================================================================
// Computes `min(max_ms, base_ms * 2^attempt)` without `i64` overflow for any `attempt`.
// When `jitter_seed == 0`, returns the exact capped delay; otherwise applies SplitMix64 full jitter in `[0, cap]`.
fn backoff_delay_ms(base_ms: i64, max_ms: i64, attempt: i64, jitter_seed: u64 = 0) -> i64 {
    if base_ms <= 0 || max_ms <= 0 { return 0; }
    let eff_att = if attempt < 0 { 0 } else { attempt };
    var cap = if base_ms > max_ms { max_ms } else { base_ms };
    for _ in eff_att {
        if cap >= max_ms {
            cap = max_ms;
            break;
        }
        cap = if cap > max_ms / 2 { max_ms } else { cap * 2 };
    }
    if jitter_seed == 0 { return cap; }
    var z: u64 = jitter_seed + 0x9e3779b97f4a7c15;
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
    z = z ^ (z >> 31);
    return (z % ((cap + 1) as u64)) as! i64;
}

// ============================================================================
// RetryBudget — Envoy/Finagle-style Cascading Retry-Storm Guard
// ============================================================================
struct RetryBudget {
    tokens:     i64 = 100,
    max_tokens: i64 = 100,
    deposit:    i64 = 1,
    withdraw:   i64 = 5,
    invariant valid_budget: tokens >= 0 && max_tokens >= 1 && deposit >= 1 && withdraw >= 1 && tokens <= max_tokens,
}

fn budget_init(b: RetryBudget&, max_tokens: i64 = 100, deposit: i64 = 1, withdraw: i64 = 5)
    ensures pos_init: b.max_tokens >= 1 && b.deposit >= 1 && b.withdraw >= 1 && b.tokens == b.max_tokens
{
    b.max_tokens = if max_tokens < 1 { 1 } else { max_tokens };
    b.deposit = if deposit < 1 { 1 } else { deposit };
    b.withdraw = if withdraw < 1 { 1 } else { withdraw };
    b.tokens = b.max_tokens;
}

fn budget_deposit(b: RetryBudget&)
    ensures bounded: b.tokens >= old(b.tokens) && b.tokens <= b.max_tokens
{
    let rem = b.max_tokens - b.tokens;
    b.tokens += if b.deposit > rem { rem } else { b.deposit };
}

fn budget_try_retry(b: RetryBudget&) -> bool
    ensures spent: (old(b.tokens) < old(b.withdraw) && !result && b.tokens == old(b.tokens)) || (old(b.tokens) >= old(b.withdraw) && result && b.tokens == old(b.tokens) - old(b.withdraw))
{
    if b.tokens < b.withdraw { return false; }
    b.tokens -= b.withdraw;
    return true;
}

fn budget_tokens(b: RetryBudget&) -> i64
    ensures exact: result == b.tokens
{
    return b.tokens;
}

// Fluent UFCS API on `CircuitBreaker&` and `RetryBudget&`
fn configure(cb: CircuitBreaker&, fail_threshold: i64 = 5, open_cooldown_ms: i64 = 5000,
             half_open_max: i64 = 1) -> CircuitBreaker& {
    cb_init(cb, fail_threshold, open_cooldown_ms, half_open_max);
    return cb;
}

fn reset(cb: CircuitBreaker&) -> CircuitBreaker& {
    cb_reset(cb);
    return cb;
}

fn state(cb: CircuitBreaker&) -> i32 { return cb_state(cb); }
fn state_at(cb: CircuitBreaker&, now_ns: i64) -> i32 { return cb_state_at(cb, now_ns); }
fn allow(cb: CircuitBreaker&) -> bool { return cb_allow(cb); }
fn allow_at(cb: CircuitBreaker&, now_ns: i64) -> bool { return cb_allow_at(cb, now_ns); }

fn record_success(cb: CircuitBreaker&) -> CircuitBreaker& {
    cb_record_success(cb);
    return cb;
}

fn record_failure(cb: CircuitBreaker&) -> CircuitBreaker& {
    cb_record_failure(cb);
    return cb;
}

fn record_failure_at(cb: CircuitBreaker&, now_ns: i64) -> CircuitBreaker& {
    cb_record_failure_at(cb, now_ns);
    return cb;
}

fn configure(b: RetryBudget&, max_tokens: i64 = 100, deposit: i64 = 1, withdraw: i64 = 5) -> RetryBudget& {
    budget_init(b, max_tokens, deposit, withdraw);
    return b;
}

fn deposit(b: RetryBudget&) -> RetryBudget& {
    budget_deposit(b);
    return b;
}

fn try_retry(b: RetryBudget&) -> bool { return budget_try_retry(b); }
fn tokens(b: RetryBudget&) -> i64 { return budget_tokens(b); }
