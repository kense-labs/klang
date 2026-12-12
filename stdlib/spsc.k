// Native single-producer, single-consumer i64 ring. Requires real atomic
// operations (Clang, GCC or MSVC). A handle borrows one shared allocation.
// Only the producer sends and closes. Only the consumer receives.
// Release exactly once after both threads stop. Never use a released copy.
namespace spsc;

import ffi;

struct Ring {
    address: u64,
    capacity: i64,
}

// Each thread keeps its own cursor and a conservative bound on the
// opposite cursor. Only the two published cursors are shared atomics.
let SHARED_HEAD: u64 = 128;
let SEEN_HEAD: u64 = 256;
let LOCAL_TAIL: u64 = 264;
let SEEN_TAIL: u64 = 384;
let LOCAL_HEAD: u64 = 392;
let HEADER = 512;

// Cursors run modulo twice the capacity, distinguishing empty from full.
// Pad them apart to avoid sharing cache lines with the first payload.
fn open(capacity: i64) -> Ring {
    // Preserve the original maximum of 268435423 elements.
    if capacity <= 0 || capacity > 268435423 { return default<Ring>(); }
    let p = ffi::alloc(HEADER + capacity * 8);
    if p == 0 { return default<Ring>(); }
    ffi::atomic_store_i64(p, 0);
    ffi::atomic_store_i64(p + SHARED_HEAD, 0);
    ffi::store_i64(p + SEEN_HEAD, 0);
    ffi::store_i64(p + SEEN_TAIL, 0);
    ffi::store_i64(p + LOCAL_TAIL, 0);
    ffi::store_i64(p + LOCAL_HEAD, 0);
    return Ring { address: p, capacity: capacity };
}

fn release(q: Ring) {
    if q.address != 0 { ffi::free(q.address); }
}

fn advance(cursor: i64, capacity: i64) -> i64 {
    if cursor + 1 == capacity * 2 { return 0; }
    return cursor + 1;
}

fn slot(q: Ring, cursor: i64) -> u64 {
    var index = cursor;
    if index >= q.capacity { index -= q.capacity; }
    return q.address + HEADER + ((index * 8) as! u64);
}

// 1 sent, 0 full, -1 closed or unavailable.
fn try_send(q: Ring, value: i64) -> i32 {
    if q.address == 0 { return -1; }
    let tail = ffi::load_i64(q.address + LOCAL_TAIL);
    if tail < 0 { return -1; }
    let cached = ffi::load_i64(q.address + SEEN_HEAD);
    if tail == cached + q.capacity || cached == tail + q.capacity {
        let head = ffi::atomic_load_i64(q.address + SHARED_HEAD);
        if tail == head + q.capacity || head == tail + q.capacity { return 0; }
        ffi::store_i64(q.address + SEEN_HEAD, head);
    }
    // A retired slot belongs exclusively to the writer until publication.
    ffi::store_i64(slot(q, tail), value);
    let next = advance(tail, q.capacity);
    ffi::store_i64(q.address + LOCAL_TAIL, next);
    ffi::atomic_store_i64(q.address, next);
    return 1;
}

// Encode the final write cursor in the close marker, including when full.
fn close(q: Ring) {
    if q.address == 0 { return; }
    let tail = ffi::load_i64(q.address + LOCAL_TAIL);
    if tail >= 0 {
        ffi::store_i64(q.address + LOCAL_TAIL, -1 - tail);
        ffi::atomic_store_i64(q.address, -1 - tail);
    }
}

// 1 received, 0 empty, -1 closed and drained or unavailable.
fn try_recv(q: Ring) -> i64, i32 {
    if q.address == 0 { return 0, -1; }
    let head = ffi::load_i64(q.address + LOCAL_HEAD);
    let cached = ffi::load_i64(q.address + SEEN_TAIL);
    if head == cached {
        let tail = ffi::atomic_load_i64(q.address);
        if head == tail { return 0, 0; }
        if tail < 0 && head == -1 - tail { return 0, -1; }
        if tail < 0 { ffi::store_i64(q.address + SEEN_TAIL, -1 - tail); }
        else { ffi::store_i64(q.address + SEEN_TAIL, tail); }
    }
    // The acquire of the published tail covers this whole prefix.
    let value = ffi::load_i64(slot(q, head));
    let next = advance(head, q.capacity);
    ffi::store_i64(q.address + LOCAL_HEAD, next);
    ffi::atomic_store_i64(q.address + SHARED_HEAD, next);
    return value, 1;
}
