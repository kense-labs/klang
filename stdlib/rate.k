// The K standard library: `rate`: production resilience primitives:
//   - `TokenBucket`: deterministic nanosecond-precision token-bucket rate limiter
//   - `backoff_delay_ms` / `backoff_jitter_ms`: capped exponential backoff with AWS Full Jitter
//   - `CircuitBreaker`: 3-state (CLOSED -> OPEN -> HALF_OPEN) fault-isolation state machine

namespace rate;

import std;

// ============================================================================
// TokenBucket Rate Limiter (deterministic nanosecond clock)
// ============================================================================

struct TokenBucket {
    rate_per_sec: f64 = 0.0,
    burst:        f64 = 0.0,
    tokens:       f64 = 0.0,
    last_ns:      i64 = 0,
}

fn bucket_init(rate_per_sec: f64, burst: f64, now_ns: i64) -> TokenBucket {
    assert(rate_per_sec > 0.0 && burst >= 1.0);
    return TokenBucket {
        rate_per_sec: rate_per_sec,
        burst:        burst,
        tokens:       burst,
        last_ns:      now_ns,
    };
}

fn bucket_refill(b: TokenBucket&, now_ns: i64) {
    if now_ns > b.last_ns {
        let elapsed_s = ((now_ns - b.last_ns) as f64) / 1000000000.0;
        b.tokens = min(b.burst, b.tokens + elapsed_s * b.rate_per_sec);
        b.last_ns = now_ns;
    }
}

fn bucket_tokens(b: TokenBucket&, now_ns: i64) -> f64 {
    bucket_refill(b, now_ns);
    return b.tokens;
}

// Consume `n` tokens if available; returns true if permitted.
fn bucket_allow_n(b: TokenBucket&, n: f64, now_ns: i64) -> bool {
    if n <= 0.0 { return true; }
    bucket_refill(b, now_ns);
    if b.tokens >= n {
        b.tokens -= n;
        return true;
    }
    return false;
}

fn bucket_allow(b: TokenBucket&, now_ns: i64) -> bool {
    return bucket_allow_n(b, 1.0, now_ns);
}

// Nanoseconds to wait until `n` tokens would be available (0 if available now, -1 if n > burst).
fn bucket_wait_ns(b: TokenBucket&, n: f64, now_ns: i64) -> i64 {
    if n > b.burst { return -1; }
    bucket_refill(b, now_ns);
    if b.tokens >= n { return 0; }
    let need_s = (n - b.tokens) / b.rate_per_sec;
    return (need_s * 1000000000.0 + 0.999999) as! i64;
}

// ============================================================================
// Capped Exponential Backoff + AWS Full Jitter
// ============================================================================

// Computes `min(max_ms, base_ms * 2^attempt)` without integer overflow.
fn backoff_delay_ms(attempt: i64, base_ms: i64, max_ms: i64) -> i64
    ensures bounded: result >= 0 && (max_ms <= 0 || result <= max_ms)
{
    if base_ms <= 0 || max_ms <= 0 { return 0; }
    if attempt <= 0 { return if base_ms < max_ms { base_ms } else { max_ms }; }
    var d = if base_ms < max_ms { base_ms } else { max_ms };
    var i: i64 = 0;
    while i < attempt && d < max_ms
        invariant 0 <= i && i <= attempt && 1 <= d && d <= max_ms
        decreases attempt - i
    {
        if d > max_ms / 2 { return max_ms; }
        d *= 2;
        i += 1;
    }
    return d;
}

// AWS Full Jitter: uniform random delay in `[0, backoff_delay_ms(attempt, base_ms, max_ms)]`.
fn backoff_jitter_ms(attempt: i64, base_ms: i64, max_ms: i64, r: rng&) -> i64 {
    let cap = backoff_delay_ms(attempt, base_ms, max_ms);
    if cap <= 0 { return 0; }
    return (rand_u64(r) % ((cap + 1) as! u64)) as! i64;
}

// ============================================================================
// CircuitBreaker (CLOSED -> OPEN -> HALF_OPEN)
// ============================================================================

const CB_CLOSED:    i32 = 0;
const CB_OPEN:      i32 = 1;
const CB_HALF_OPEN: i32 = 2;

struct CircuitBreaker {
    state:             i32 = CB_CLOSED,
    failure_threshold: i64 = 5,
    success_threshold: i64 = 2,
    open_duration_ns:  i64 = 30000000000,
    consecutive_fails: i64 = 0,
    half_open_ok:      i64 = 0,
    opened_at_ns:      i64 = 0,
}

fn cb_init(failure_threshold: i64, success_threshold: i64, open_duration_ns: i64) -> CircuitBreaker
    requires failure_threshold > 0 && success_threshold > 0 && open_duration_ns > 0
    ensures closed: result.state == CB_CLOSED && result.failure_threshold == failure_threshold && result.success_threshold == success_threshold
{
    assert(failure_threshold > 0 && success_threshold > 0 && open_duration_ns > 0);
    return CircuitBreaker {
        state:             CB_CLOSED,
        failure_threshold: failure_threshold,
        success_threshold: success_threshold,
        open_duration_ns:  open_duration_ns,
    };
}

fn cb_state(cb: CircuitBreaker&) -> i32
    ensures exact: result == cb.state
{ return cb.state; }

// Returns true if a call may proceed at `now_ns` (transitions OPEN -> HALF_OPEN after cooldown).
fn cb_allow(cb: CircuitBreaker&, now_ns: i64) -> bool {
    if cb.state == CB_CLOSED || cb.state == CB_HALF_OPEN { return true; }
    if now_ns - cb.opened_at_ns >= cb.open_duration_ns {
        cb.state = CB_HALF_OPEN;
        cb.half_open_ok = 0;
        return true;
    }
    return false;
}

fn cb_on_success(cb: CircuitBreaker&)
    requires cb.state >= CB_CLOSED && cb.state <= CB_HALF_OPEN
    requires cb.success_threshold >= 1 && cb.half_open_ok >= 0 && cb.half_open_ok < 1000000000
    ensures reset_fails: cb.consecutive_fails == 0
    ensures valid_state: cb.state == CB_CLOSED || cb.state == CB_OPEN || cb.state == CB_HALF_OPEN
{
    cb.consecutive_fails = 0;
    if cb.state == CB_HALF_OPEN {
        cb.half_open_ok += 1;
        if cb.half_open_ok >= cb.success_threshold {
            cb.state = CB_CLOSED;
            cb.half_open_ok = 0;
        }
    }
}

fn cb_on_failure(cb: CircuitBreaker&, now_ns: i64)
    requires cb.state >= CB_CLOSED && cb.state <= CB_HALF_OPEN
    requires cb.failure_threshold >= 1 && cb.consecutive_fails >= 0 && cb.consecutive_fails < 1000000000
    ensures half_open_trips: old(cb.state) != CB_HALF_OPEN || (cb.state == CB_OPEN && cb.half_open_ok == 0 && cb.opened_at_ns == now_ns)
    ensures valid_state: cb.state == CB_CLOSED || cb.state == CB_OPEN || cb.state == CB_HALF_OPEN
{
    if cb.state == CB_HALF_OPEN {
        cb.state = CB_OPEN;
        cb.opened_at_ns = now_ns;
        cb.half_open_ok = 0;
        return;
    }
    cb.consecutive_fails += 1;
    if cb.consecutive_fails >= cb.failure_threshold {
        cb.state = CB_OPEN;
        cb.opened_at_ns = now_ns;
    }
}
