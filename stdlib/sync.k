// The K standard library: `sync` — thread-safe atomics, mutex, and socket-wakeable CancelToken.
namespace sync;

import std;
import os;

extern fn raw_atomic_new(init: i64) -> u64 = "k_sync_atomic_new";
extern fn raw_atomic_load(h: u64) -> i64 = "k_sync_atomic_load";
extern fn raw_atomic_store(h: u64, v: i64) = "k_sync_atomic_store";
extern fn raw_atomic_fetch_add(h: u64, delta: i64) -> i64 = "k_sync_atomic_fetch_add";
extern fn raw_atomic_cas(h: u64, expected: i64, desired: i64) -> bool = "k_sync_atomic_cas";
extern fn raw_atomic_free(h: u64) = "k_sync_atomic_free";

extern fn raw_mutex_new() -> u64 = "k_ffi_mutex_new";
extern fn raw_mutex_lock(h: u64) = "k_ffi_mutex_lock";
extern fn raw_mutex_unlock(h: u64) = "k_ffi_mutex_unlock";
extern fn raw_mutex_free(h: u64) = "k_ffi_mutex_free";

extern fn raw_cond_new() -> u64 = "k_ffi_cond_new";
extern fn raw_cond_wait(cv: u64, mu: u64) = "k_ffi_cond_wait";
extern fn raw_cond_timedwait_ms(cv: u64, mu: u64, ms: i64) -> bool = "k_ffi_cond_timedwait_ms";
extern fn raw_cond_signal(cv: u64) = "k_ffi_cond_signal";
extern fn raw_cond_broadcast(cv: u64) = "k_ffi_cond_broadcast";
extern fn raw_cond_free(cv: u64) = "k_ffi_cond_free";

extern fn raw_cancel_new() -> u64 = "k_sync_cancel_new";
extern fn raw_cancel_clone(tok: u64) -> u64 = "k_sync_cancel_clone";
extern fn raw_cancel_trigger(tok: u64) = "k_sync_cancel_trigger";
extern fn raw_cancel_is_canceled(tok: u64) -> bool = "k_sync_cancel_is_canceled";
extern fn raw_cancel_mark_done(tok: u64) = "k_sync_cancel_mark_done";
extern fn raw_cancel_wait_done(tok: u64, timeout_ms: i64) -> bool = "k_sync_cancel_wait_done";
extern fn raw_cancel_poll_fd(tok: u64) -> i64 = "k_sync_cancel_poll_fd";
extern fn raw_cancel_release(tok: u64) = "k_sync_cancel_release";

struct AtomicI64 { h: u64 = 0 }
struct AtomicBool { h: u64 = 0 }
struct Mutex { h: u64 = 0 }
struct Condvar { h: u64 = 0 }
struct CancelToken { h: u64 = 0 }

fn atomic_i64_new(init: i64 = 0) -> AtomicI64 { return AtomicI64 { h: raw_atomic_new(init) }; }
fn atomic_i64_load(a: AtomicI64) -> i64 { return raw_atomic_load(a.h); }
fn atomic_i64_store(a: AtomicI64, v: i64) { raw_atomic_store(a.h, v); }
fn atomic_i64_fetch_add(a: AtomicI64, delta: i64) -> i64 { return raw_atomic_fetch_add(a.h, delta); }
fn atomic_i64_cas(a: AtomicI64, expected: i64, desired: i64) -> bool { return raw_atomic_cas(a.h, expected, desired); }
fn atomic_i64_free(a: AtomicI64&) { raw_atomic_free(a.h); a.h = 0; }

fn atomic_bool_new(init: bool = false) -> AtomicBool { return AtomicBool { h: raw_atomic_new(if init { 1 } else { 0 }) }; }
fn atomic_bool_load(a: AtomicBool) -> bool { return raw_atomic_load(a.h) != 0; }
fn atomic_bool_store(a: AtomicBool, v: bool) { raw_atomic_store(a.h, if v { 1 } else { 0 }); }
fn atomic_bool_cas(a: AtomicBool, expected: bool, desired: bool) -> bool {
    return raw_atomic_cas(a.h, if expected { 1 } else { 0 }, if desired { 1 } else { 0 });
}
fn atomic_bool_free(a: AtomicBool&) { raw_atomic_free(a.h); a.h = 0; }

fn mutex_new() -> Mutex { return Mutex { h: raw_mutex_new() }; }
fn mutex_lock(m: Mutex) { raw_mutex_lock(m.h); }
fn mutex_unlock(m: Mutex) { raw_mutex_unlock(m.h); }
fn mutex_free(m: Mutex&) { raw_mutex_free(m.h); m.h = 0; }

fn cond_new() -> Condvar { return Condvar { h: raw_cond_new() }; }
fn cond_wait(c: Condvar, m: Mutex) { raw_cond_wait(c.h, m.h); }
fn cond_timedwait_ms(c: Condvar, m: Mutex, ms: i64) -> bool { return raw_cond_timedwait_ms(c.h, m.h, ms); }
fn cond_signal(c: Condvar) { raw_cond_signal(c.h); }
fn cond_broadcast(c: Condvar) { raw_cond_broadcast(c.h); }
fn cond_free(c: Condvar&) { raw_cond_free(c.h); c.h = 0; }

fn cancel_token_new() -> CancelToken { return CancelToken { h: raw_cancel_new() }; }
fn cancel_token_none() -> CancelToken { return CancelToken { h: 0 }; }
fn cancel_token_valid(t: CancelToken) -> bool { return t.h != 0; }
fn cancel_token_clone(t: CancelToken) -> CancelToken { return CancelToken { h: raw_cancel_clone(t.h) }; }
fn cancel_token_cancel(t: CancelToken) { raw_cancel_trigger(t.h); }
fn cancel_token_is_canceled(t: CancelToken) -> bool { return raw_cancel_is_canceled(t.h); }
fn cancel_token_mark_done(t: CancelToken) { raw_cancel_mark_done(t.h); }
fn cancel_token_wait_done(t: CancelToken, timeout_ms: i64) -> bool { return raw_cancel_wait_done(t.h, timeout_ms); }
fn cancel_token_poll_fd(t: CancelToken) -> i64 { return raw_cancel_poll_fd(t.h); }
fn cancel_token_release(t: CancelToken&) { raw_cancel_release(t.h); t.h = 0; }

// ============================================================================
// Pure-K Composite Concurrency Primitives (formally verified in SyncPrimitives.tla)
// ============================================================================

// Thread-safe one-time initialization guard (0=uninit, 1=running, 2=done).
// Fast path is a single lock-free atomic load; waiters block with zero polling on OS Condvar.
struct Once {
    mu:    Mutex     = Mutex { .. },
    cv:    Condvar   = Condvar { .. },
    state: AtomicI64 = AtomicI64 { .. },
}

fn once_new() -> Once {
    return Once { mu: mutex_new(), cv: cond_new(), state: atomic_i64_new(0) };
}

fn once_is_done(o: Once) -> bool { return atomic_i64_load(o.state) == 2; }

// Returns true for the single thread that must run initialization and then call `once_finish`.
// Concurrent callers block on the OS Condvar until `once_finish` broadcasts, then return false.
fn once_begin(o: Once) -> bool {
    if atomic_i64_load(o.state) == 2 { return false; }
    mutex_lock(o.mu);
    let cur = atomic_i64_load(o.state);
    if cur == 0 {
        atomic_i64_store(o.state, 1);
        mutex_unlock(o.mu);
        return true;
    }
    while atomic_i64_load(o.state) != 2 { cond_wait(o.cv, o.mu); }
    mutex_unlock(o.mu);
    return false;
}

fn once_finish(o: Once) {
    mutex_lock(o.mu);
    atomic_i64_store(o.state, 2);
    cond_broadcast(o.cv);
    mutex_unlock(o.mu);
}

fn once_free(o: Once&) {
    cond_free(o.cv);
    mutex_free(o.mu);
    atomic_i64_free(o.state);
}

// WaitGroup barrier: waits until all `wg_add(n)` workers call `wg_done()`.
struct WaitGroup {
    mu:       Mutex       = Mutex { .. },
    count:    AtomicI64   = AtomicI64 { .. },
    done_tok: CancelToken = CancelToken { .. },
}

fn wg_new() -> WaitGroup {
    let tok = cancel_token_new();
    cancel_token_mark_done(tok);
    return WaitGroup { mu: mutex_new(), count: atomic_i64_new(0), done_tok: tok };
}

fn wg_count(wg: WaitGroup) -> i64 { return atomic_i64_load(wg.count); }

fn wg_add(wg: WaitGroup&, delta: i64) -> bool {
    if delta <= 0 { return false; }
    mutex_lock(wg.mu);
    let prev = atomic_i64_load(wg.count);
    if prev == 0 {
        cancel_token_release(wg.done_tok);
        wg.done_tok = cancel_token_new();
    }
    atomic_i64_store(wg.count, prev + delta);
    mutex_unlock(wg.mu);
    return true;
}

fn wg_done(wg: WaitGroup) -> bool {
    mutex_lock(wg.mu);
    let cur = atomic_i64_load(wg.count);
    if cur <= 0 {
        mutex_unlock(wg.mu);
        return false;
    }
    let next = cur - 1;
    atomic_i64_store(wg.count, next);
    if next == 0 { cancel_token_mark_done(wg.done_tok); }
    mutex_unlock(wg.mu);
    return true;
}

fn wg_wait(wg: WaitGroup, timeout_ms: i64 = -1) -> bool {
    if atomic_i64_load(wg.count) == 0 { return true; }
    return cancel_token_wait_done(wg.done_tok, timeout_ms);
}

fn wg_free(wg: WaitGroup&) {
    cancel_token_release(wg.done_tok);
    atomic_i64_free(wg.count);
    mutex_free(wg.mu);
}

// Counting semaphore with strict permit conservation (`0 <= permits <= cap`)
// and zero-latency OS Condvar blocking wakeups.
struct Semaphore {
    mu:      Mutex     = Mutex { .. },
    cv:      Condvar   = Condvar { .. },
    permits: AtomicI64 = AtomicI64 { .. },
    cap:     i64       = 0,
}

fn sem_new(initial: i64, cap: i64) -> Semaphore {
    let c = if cap < 1 { 1 } else { cap };
    var init = initial;
    if init < 0 { init = 0; }
    if init > c { init = c; }
    return Semaphore { mu: mutex_new(), cv: cond_new(), permits: atomic_i64_new(init), cap: c };
}

fn sem_available(s: Semaphore) -> i64 { return atomic_i64_load(s.permits); }

fn sem_try_acquire(s: Semaphore) -> bool {
    mutex_lock(s.mu);
    let cur = atomic_i64_load(s.permits);
    if cur <= 0 {
        mutex_unlock(s.mu);
        return false;
    }
    atomic_i64_store(s.permits, cur - 1);
    mutex_unlock(s.mu);
    return true;
}

fn sem_acquire(s: Semaphore, timeout_ms: i64 = -1) -> bool {
    mutex_lock(s.mu);
    let deadline = if timeout_ms > 0 { clock_ns() + timeout_ms * 1000000 } else { 0 };
    while atomic_i64_load(s.permits) <= 0 {
        if timeout_ms == 0 {
            mutex_unlock(s.mu);
            return false;
        }
        if timeout_ms < 0 {
            cond_wait(s.cv, s.mu);
        } else {
            let rem = deadline - clock_ns();
            if rem <= 0 {
                mutex_unlock(s.mu);
                return false;
            }
            let wait_ms = (rem + 999999) / 1000000;
            let _ = cond_timedwait_ms(s.cv, s.mu, wait_ms);
        }
    }
    let cur = atomic_i64_load(s.permits);
    atomic_i64_store(s.permits, cur - 1);
    mutex_unlock(s.mu);
    return true;
}

fn sem_release(s: Semaphore) -> bool {
    mutex_lock(s.mu);
    let cur = atomic_i64_load(s.permits);
    if cur >= s.cap {
        mutex_unlock(s.mu);
        return false;
    }
    atomic_i64_store(s.permits, cur + 1);
    cond_signal(s.cv);
    mutex_unlock(s.mu);
    return true;
}

fn sem_free(s: Semaphore&) {
    cond_free(s.cv);
    mutex_free(s.mu);
    atomic_i64_free(s.permits);
    s.cap = 0;
}

// Writer-fair reader-writer lock (`state == 0` unlocked, `>0` shared readers, `-1` exclusive writer)
// with zero-latency OS Condvar wakeups and writer starvation prevention (`wait_w`).
struct RwLock {
    mu:     Mutex     = Mutex { .. },
    cv:     Condvar   = Condvar { .. },
    state:  AtomicI64 = AtomicI64 { .. },
    wait_w: AtomicI64 = AtomicI64 { .. },
}

fn rwlock_new() -> RwLock {
    return RwLock {
        mu:     mutex_new(),
        cv:     cond_new(),
        state:  atomic_i64_new(0),
        wait_w: atomic_i64_new(0),
    };
}

fn rwlock_try_read_lock(rw: RwLock) -> bool {
    mutex_lock(rw.mu);
    let cur = atomic_i64_load(rw.state);
    if cur < 0 || atomic_i64_load(rw.wait_w) > 0 {
        mutex_unlock(rw.mu);
        return false;
    }
    atomic_i64_store(rw.state, cur + 1);
    mutex_unlock(rw.mu);
    return true;
}

fn rwlock_read_lock(rw: RwLock) {
    mutex_lock(rw.mu);
    while atomic_i64_load(rw.state) < 0 || atomic_i64_load(rw.wait_w) > 0 {
        cond_wait(rw.cv, rw.mu);
    }
    let cur = atomic_i64_load(rw.state);
    atomic_i64_store(rw.state, cur + 1);
    mutex_unlock(rw.mu);
}

fn rwlock_read_unlock(rw: RwLock) -> bool {
    mutex_lock(rw.mu);
    let cur = atomic_i64_load(rw.state);
    if cur <= 0 {
        mutex_unlock(rw.mu);
        return false;
    }
    let next = cur - 1;
    atomic_i64_store(rw.state, next);
    if next == 0 { cond_broadcast(rw.cv); }
    mutex_unlock(rw.mu);
    return true;
}

fn rwlock_try_write_lock(rw: RwLock) -> bool {
    mutex_lock(rw.mu);
    if atomic_i64_load(rw.state) != 0 {
        mutex_unlock(rw.mu);
        return false;
    }
    atomic_i64_store(rw.state, -1);
    mutex_unlock(rw.mu);
    return true;
}

fn rwlock_write_lock(rw: RwLock) {
    mutex_lock(rw.mu);
    let w = atomic_i64_load(rw.wait_w);
    atomic_i64_store(rw.wait_w, w + 1);
    while atomic_i64_load(rw.state) != 0 {
        cond_wait(rw.cv, rw.mu);
    }
    atomic_i64_store(rw.wait_w, atomic_i64_load(rw.wait_w) - 1);
    atomic_i64_store(rw.state, -1);
    mutex_unlock(rw.mu);
}

fn rwlock_write_unlock(rw: RwLock) -> bool {
    mutex_lock(rw.mu);
    if atomic_i64_load(rw.state) != -1 {
        mutex_unlock(rw.mu);
        return false;
    }
    atomic_i64_store(rw.state, 0);
    cond_broadcast(rw.cv);
    mutex_unlock(rw.mu);
    return true;
}

fn rwlock_free(rw: RwLock&) {
    cond_free(rw.cv);
    mutex_free(rw.mu);
    atomic_i64_free(rw.state);
    atomic_i64_free(rw.wait_w);
}
