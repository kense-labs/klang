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
struct Once {
    state: AtomicI64 = AtomicI64 { .. },
}

fn once_new() -> Once { return Once { state: atomic_i64_new(0) }; }

fn once_is_done(o: Once) -> bool { return atomic_i64_load(o.state) == 2; }

// Returns true for the single thread that must run initialization and then call `once_finish`.
// Concurrent callers wait until `once_finish` completes and then return false.
fn once_begin(o: Once) -> bool {
    if atomic_i64_load(o.state) == 2 { return false; }
    if atomic_i64_cas(o.state, 0, 1) { return true; }
    while atomic_i64_load(o.state) != 2 { sleep_ms(1); }
    return false;
}

fn once_finish(o: Once) { atomic_i64_store(o.state, 2); }

fn once_free(o: Once&) { atomic_i64_free(o.state); }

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

// Counting semaphore with strict permit conservation: 0 <= permits <= cap.
struct Semaphore {
    permits: AtomicI64 = AtomicI64 { .. },
    cap:     i64       = 0,
}

fn sem_new(initial: i64, cap: i64) -> Semaphore {
    let c = if cap < 1 { 1 } else { cap };
    var init = initial;
    if init < 0 { init = 0; }
    if init > c { init = c; }
    return Semaphore { permits: atomic_i64_new(init), cap: c };
}

fn sem_available(s: Semaphore) -> i64 { return atomic_i64_load(s.permits); }

fn sem_try_acquire(s: Semaphore) -> bool {
    loop {
        let cur = atomic_i64_load(s.permits);
        if cur <= 0 { return false; }
        if atomic_i64_cas(s.permits, cur, cur - 1) { return true; }
    }
}

fn sem_acquire(s: Semaphore, timeout_ms: i64 = -1) -> bool {
    if sem_try_acquire(s) { return true; }
    let deadline = if timeout_ms >= 0 { clock_ns() + timeout_ms * 1000000 } else { 0 };
    loop {
        if sem_try_acquire(s) { return true; }
        if timeout_ms >= 0 && clock_ns() >= deadline { return false; }
        sleep_ms(1);
    }
}

fn sem_release(s: Semaphore) -> bool {
    loop {
        let cur = atomic_i64_load(s.permits);
        if cur >= s.cap { return false; }
        if atomic_i64_cas(s.permits, cur, cur + 1) { return true; }
    }
}

fn sem_free(s: Semaphore&) {
    atomic_i64_free(s.permits);
    s.cap = 0;
}

// Reader-writer lock: state == 0 (unlocked), >0 (shared reader count), -1 (exclusive writer).
struct RwLock {
    state: AtomicI64 = AtomicI64 { .. },
}

fn rwlock_new() -> RwLock { return RwLock { state: atomic_i64_new(0) }; }

fn rwlock_try_read_lock(rw: RwLock) -> bool {
    loop {
        let cur = atomic_i64_load(rw.state);
        if cur < 0 { return false; }
        if atomic_i64_cas(rw.state, cur, cur + 1) { return true; }
    }
}

fn rwlock_read_lock(rw: RwLock) {
    while !rwlock_try_read_lock(rw) { sleep_ms(1); }
}

fn rwlock_read_unlock(rw: RwLock) -> bool {
    loop {
        let cur = atomic_i64_load(rw.state);
        if cur <= 0 { return false; }
        if atomic_i64_cas(rw.state, cur, cur - 1) { return true; }
    }
}

fn rwlock_try_write_lock(rw: RwLock) -> bool {
    return atomic_i64_cas(rw.state, 0, -1);
}

fn rwlock_write_lock(rw: RwLock) {
    while !rwlock_try_write_lock(rw) { sleep_ms(1); }
}

fn rwlock_write_unlock(rw: RwLock) -> bool {
    return atomic_i64_cas(rw.state, -1, 0);
}

fn rwlock_free(rw: RwLock&) { atomic_i64_free(rw.state); }
