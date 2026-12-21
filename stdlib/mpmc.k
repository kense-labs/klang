// Native shared i64 ring. Requires real sequentially consistent atomics
// (Clang, GCC or MSVC). All copies borrow the same allocation. Do not
// modify the handle. Release once, after all users have stopped.
namespace mpmc;

import ffi;
import os;

// Give the owner time to publish a short run without repeatedly moving
// the shared cache line. Only contention triggers this bounded delay.
// A one- or two-slot queue needs the peer immediately.
fn backoff(capacity: i64) {
    if capacity <= 2 { return; }
    var steps = capacity / 2 + 3;
    if steps > 64 { steps = 64; }
    for i in steps { let _ = clock_ns(); }
}

// A second caller on the same side can leave the current owner and its
// peer to exchange several items. Bound clock probes even on coarse clocks.
fn peer_backoff() {
    let start = clock_ns();
    for i in 1024 {
        if clock_ns() - start >= 12000 { break; }
    }
}

struct Ring {
    address:  u64,
    capacity: i64,
}

// Low 28 bits hold the count, next 28 the head, bit 56 is closed.
// Both busy tags give exclusive access until publication. Only the
// retry policy needs to distinguish a writer from a reader.
// A repeated state is safe: no slot is touched before the CAS.
let STRIDE: i64 = 268435456;
let CLOSED: i64 = 72057594037927936;

let WRITING: i64 = -1;
let READING: i64 = -2;

// Losing a CAS can mean either side made progress. When the owner has
// already published, a net increase proves another writer ran, and a net
// decrease proves another reader ran. This snapshot is only a delay hint.
// It never grants ownership, even if the state has wrapped back to before.
fn same_side(before: i64, after: i64, role: i64) -> bool {
    if after < 0 { return after == role; }
    if after >= CLOSED { return false; }
    if role == WRITING { return after % STRIDE > before % STRIDE; }
    return after % STRIDE < before % STRIDE;
}

fn lost_race(p: u64, capacity: i64, before: i64, role: i64) {
    let after = ffi::atomic_load_i64(p);
    if same_side(before, after, role) { peer_backoff(); }
    else { backoff(capacity); }
}

// Keep the state and first slots on the same cache line. The borrowed
// handle retains the original allocation address, including on release.
fn state_address(raw: u64) -> u64 {
    return raw + ((128 - raw % 128) % 128);
}

// Short queues share one atomic word. Larger queues have one guard per
// side. Each 128-byte region holds a published cursor at offset zero,
// a cached peer cursor and the guard protecting local operations.
let SPLIT = 32;
let CACHED:   u64 = 8;
let GUARD:    u64 = 16;
let READ_POS: u64 = 128;
let DATA:     u64 = 256;

// A cursor runs modulo twice the capacity, distinguishing full from empty.
fn next_pos(pos: i64, cap: i64) -> i64 {
    if pos + 1 == 2 * cap { return 0; }
    return pos + 1;
}

fn cell(p: u64, pos: i64, cap: i64) -> u64 {
    var i = pos;
    if i >= cap { i -= cap; }
    return p + DATA + ((i * 8) as! u64);
}

fn full(tail: i64, head: i64, cap: i64) -> bool {
    return tail == head + cap || head == tail + cap;
}

// Wait outside the guard, giving the other end time to publish a run.
fn boundary_backoff(cap: i64) {
    var steps = cap / 8 + 2;
    if steps > 128 { steps = 128; }
    for i in steps { let _ = clock_ns(); }
}

// Only the writer holding the guard can advance the tail. A cached head
// may underestimate free space, so refresh it before reporting full.
fn wide_send(p: u64, cap: i64, value: i64) -> i32 {
    if !ffi::atomic_cas_i64(p + GUARD, 0, 1) {
        peer_backoff();
        return 0;
    }
    let tail = ffi::atomic_load_i64(p);
    if tail >= CLOSED { ffi::atomic_store_i64(p + GUARD, 0); return -1; }
    let cached = ffi::load_i64(p + CACHED);
    if full(tail, cached, cap) {
        let head = ffi::atomic_load_i64(p + READ_POS);
        if full(tail, head, cap) {
            ffi::atomic_store_i64(p + GUARD, 0);
            boundary_backoff(cap);
            return 0;
        }
        ffi::store_i64(p + CACHED, head);
    }
    ffi::store_i64(cell(p, tail, cap), value);
    ffi::atomic_store_i64(p, next_pos(tail, cap));
    ffi::atomic_store_i64(p + GUARD, 0);
    return 1;
}

// The cached tail only covers published slots. Reading the close bit and
// final tail together keeps any remaining messages available for draining.
fn wide_recv(p: u64, cap: i64) -> i64, i32 {
    let r = p + READ_POS;
    if !ffi::atomic_cas_i64(r + GUARD, 0, 1) {
        peer_backoff();
        return 0, 0;
    }
    let head = ffi::atomic_load_i64(r);
    if head == ffi::load_i64(r + CACHED) {
        let state = ffi::atomic_load_i64(p);
        let tail = state % CLOSED;
        if head == tail {
            ffi::atomic_store_i64(r + GUARD, 0);
            if state >= CLOSED { return 0, -1; }
            boundary_backoff(cap);
            return 0, 0;
        }
        ffi::store_i64(r + CACHED, tail);
    }
    let value = ffi::load_i64(cell(p, head, cap));
    ffi::atomic_store_i64(r, next_pos(head, cap));
    ffi::atomic_store_i64(r + GUARD, 0);
    return value, 1;
}

fn open(capacity: i64) -> Ring {
    if capacity <= 0 || capacity > 268435454 { return default<Ring>(); }
    var header = 136;
    if capacity >= SPLIT { header = 384; }
    let p = ffi::alloc(header + capacity * 8);
    if p == 0 { return default<Ring>(); }
    let base = state_address(p);
    ffi::atomic_store_i64(base, 0);
    if capacity >= SPLIT {
        ffi::atomic_store_i64(base + READ_POS, 0);
        ffi::atomic_store_i64(base + GUARD, 0);
        ffi::atomic_store_i64(base + READ_POS + GUARD, 0);
        ffi::store_i64(base + CACHED, 0);
        ffi::store_i64(base + READ_POS + CACHED, 0);
    }
    return Ring { address: p, capacity: capacity };
}

fn release(q: Ring) {
    if q.address != 0 { ffi::free(q.address); }
}

// 1 sent, 0 full or contended, -1 closed or invalid.
fn try_send(q: Ring, value: i64) -> i32 {
    let p = state_address(q.address);
    if p == 0 { return -1; }
    if q.capacity >= SPLIT { return wide_send(p, q.capacity, value); }
    let state = ffi::atomic_load_i64(p);
    if state >= CLOSED { return -1; }
    if state < 0 {
        if state == WRITING { peer_backoff(); }
        else { backoff(q.capacity); }
        return 0;
    }
    let count = state % STRIDE;
    if count == q.capacity { return 0; }
    var tail = state / STRIDE + count;
    if tail >= q.capacity { tail -= q.capacity; }
    if !ffi::atomic_cas_i64(p, state, WRITING) {
        lost_race(p, q.capacity, state, WRITING);
        return 0;
    }
    ffi::store_i64(p + ((8 + tail * 8) as! u64), value);
    ffi::atomic_store_i64(p, state + 1);
    return 1;
}

// 1 received, 0 empty or contended, -1 closed and drained or invalid.
fn try_recv(q: Ring) -> i64, i32 {
    let p = state_address(q.address);
    if p == 0 { return 0, -1; }
    if q.capacity >= SPLIT { return wide_recv(p, q.capacity); }
    let state = ffi::atomic_load_i64(p);
    if state < 0 {
        if state == READING { peer_backoff(); }
        else { backoff(q.capacity); }
        return 0, 0;
    }
    if state % STRIDE == 0 {
        if state >= CLOSED { return 0, -1; }
        return 0, 0;
    }
    let head = (state / STRIDE) % STRIDE;
    var next = state + STRIDE - 1;
    if head + 1 == q.capacity { next -= q.capacity * STRIDE; }
    if !ffi::atomic_cas_i64(p, state, READING) {
        lost_race(p, q.capacity, state, READING);
        return 0, 0;
    }
    let value = ffi::load_i64(p + ((8 + head * 8) as! u64));
    ffi::atomic_store_i64(p, next);
    return value, 1;
}

// May spin while a slot is owned. Any thread can close. Idempotent.
fn close(q: Ring) {
    let p = state_address(q.address);
    if p == 0 { return; }
    loop {
        let state = ffi::atomic_load_i64(p);
        if state >= CLOSED { return; }
        if q.capacity >= SPLIT {
            // Re-read after acquiring the writer guard. The earlier tail may be stale.
            if !ffi::atomic_cas_i64(p + GUARD, 0, 1) { continue; }
            let cur = ffi::atomic_load_i64(p);
            if cur < CLOSED { ffi::atomic_store_i64(p, cur + CLOSED); }
            ffi::atomic_store_i64(p + GUARD, 0);
            return;
        }
        if state >= 0 && ffi::atomic_cas_i64(p, state, state + CLOSED) { return; }
    }
}
