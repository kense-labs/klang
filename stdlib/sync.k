// The K standard library: `sync` — thread-safe atomics, mutex, and socket-wakeable CancelToken.
namespace sync;

import std;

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
