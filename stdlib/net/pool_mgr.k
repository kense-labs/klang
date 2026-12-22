// The K standard library: `net.pool_mgr` — pure-K generic bounded connection
// pool state machine (`PoolState`, acquire/release/evict/health tracking, and
// utilization in basis points) with formally verified conservation invariants.

namespace pool_mgr;

import std;

struct PoolState {
    max_conns: i64 = 16,
    max_idle:  i64 = 8,
    active:    i64 = 0,
    idle:      i64 = 0,
    created:   i64 = 0,
    closed:    i64 = 0,
}

// Abstract live-connection count View & conservation refinement proofs (zero runtime overhead).
spec fn view(p: PoolState) -> int {
    return p.active + p.idle;
}

spec fn pool_step_reuse(p: PoolState) -> PoolState {
    return PoolState { max_conns: p.max_conns, max_idle: p.max_idle, active: p.active + 1, idle: p.idle - 1, created: p.created, closed: p.closed };
}

spec fn pool_step_new(p: PoolState) -> PoolState {
    return PoolState { max_conns: p.max_conns, max_idle: p.max_idle, active: p.active + 1, idle: 0, created: p.created + 1, closed: p.closed };
}

spec fn pool_step_release_idle(p: PoolState) -> PoolState {
    return PoolState { max_conns: p.max_conns, max_idle: p.max_idle, active: p.active - 1, idle: p.idle + 1, created: p.created, closed: p.closed };
}

spec fn pool_step_evict(p: PoolState, drop: i64) -> PoolState {
    return PoolState { max_conns: p.max_conns, max_idle: p.max_idle, active: p.active, idle: p.idle - drop, created: p.created, closed: p.closed + drop };
}

proof fn pool_view_acquire_reuse_refines(p: PoolState)
    requires 0 <= p.active && p.idle >= 1 && p.active + p.idle <= p.max_conns && p.max_conns <= 100000
    ensures total_conserved: pool_step_reuse(p).view() == p.view()
{}

proof fn pool_view_acquire_new_refines(p: PoolState)
    requires 0 <= p.active && p.idle == 0 && p.active < p.max_conns && p.max_conns <= 100000
    ensures total_inc: pool_step_new(p).view() == p.view() + 1 &&
                       pool_step_new(p).view() <= p.max_conns
{}

proof fn pool_view_release_idle_refines(p: PoolState)
    requires p.active >= 1 && 0 <= p.idle && p.idle < p.max_idle && p.max_idle <= p.max_conns && p.active + p.idle <= p.max_conns && p.max_conns <= 100000
    ensures total_conserved: pool_step_release_idle(p).view() == p.view()
{}

proof fn pool_view_evict_refines(p: PoolState, drop: i64)
    requires 0 <= p.active && 0 <= drop && drop <= p.idle && p.active + p.idle <= p.max_conns && p.max_conns <= 100000
    ensures total_dec: pool_step_evict(p, drop).view() == p.view() - drop
{}

fn pool_valid_bounds(max_conns: i64, max_idle: i64) -> bool
    ensures valid: result == (1 <= max_conns && max_conns <= 100000 && 0 <= max_idle && max_idle <= max_conns)
{
    return 1 <= max_conns && max_conns <= 100000 && 0 <= max_idle && max_idle <= max_conns;
}

fn pool_conservation(active: i64, idle: i64, max_conns: i64) -> bool
    requires 1 <= max_conns && max_conns <= 100000
    ensures ok: result == (0 <= active && active <= max_conns && 0 <= idle && idle <= max_conns && active + idle <= max_conns)
{
    return 0 <= active && active <= max_conns && 0 <= idle && idle <= max_conns && active + idle <= max_conns;
}

// Pool utilization in basis points (0..10000) via V23 scaled-ratio division.
fn pool_util_bps(active: i64, max_conns: i64) -> i64
    requires 0 <= active && active <= max_conns && 1 <= max_conns && max_conns <= 100000
    ensures bounded: 0 <= result && result <= 10000
{
    return (active * 10000) / max_conns;
}

fn init(max_conns: i64, max_idle: i64) -> PoolState {
    let ok = pool_valid_bounds(max_conns, max_idle);
    let mc = if ok { max_conns } else { 16 };
    let mi = if ok { max_idle } else { 8 };
    return PoolState { max_conns: mc, max_idle: mi, active: 0, idle: 0, created: 0, closed: 0 };
}

// Try to acquire a connection slot: returns 1 if reused from idle, 2 if new conn needed, 0 if full.
fn try_acquire(p: PoolState&) -> i64 {
    if p.idle > 0 {
        p.idle -= 1;
        p.active += 1;
        return 1;
    }
    if p.active + p.idle < p.max_conns {
        p.active += 1;
        p.created += 1;
        return 2;
    }
    return 0;
}

// Release an active connection: returns true if parked in idle pool, false if closed.
fn release(p: PoolState&, healthy: bool) -> bool {
    if p.active <= 0 { return false; }
    p.active -= 1;
    if healthy && p.idle < p.max_idle {
        p.idle += 1;
        return true;
    }
    p.closed += 1;
    return false;
}

// Evict up to `n` idle connections; returns actual evicted count.
fn evict_idle(p: PoolState&, n: i64) -> i64 {
    if n <= 0 || p.idle <= 0 { return 0; }
    let drop = if n < p.idle { n } else { p.idle };
    p.idle -= drop;
    p.closed += drop;
    return drop;
}

fn utilization_bps(p: const PoolState&) -> i64 {
    if !pool_conservation(p.active, p.idle, p.max_conns) { return 0; }
    return pool_util_bps(p.active, p.max_conns);
}
