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

// Cursors run modulo twice the capacity, distinguishing empty from full.
// Pad them apart to avoid sharing cache lines with the first payload.
fn open(capacity: i64) -> Ring {
    // Keep the entire allocation within a signed 32-bit byte count.
    if capacity <= 0 || capacity > (2147483647 - 256) / 8 { return default<Ring>(); }
    let p = ffi::alloc(256 + capacity * 8);
    if p == 0 { return default<Ring>(); }
    ffi::atomic_store_i64(p, 0);
    ffi::atomic_store_i64(p + 128, 0);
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
    return q.address + 256 + ((index * 8) as! u64);
}

// 1 sent, 0 full, -1 closed or unavailable.
fn try_send(q: Ring, value: i64) -> i32 {
    if q.address == 0 { return -1; }
    let tail = ffi::atomic_load_i64(q.address);
    if tail < 0 { return -1; }
    let head = ffi::atomic_load_i64(q.address + 128);
    if tail == head + q.capacity || head == tail + q.capacity { return 0; }
    ffi::atomic_store_i64(slot(q, tail), value);
    ffi::atomic_store_i64(q.address, advance(tail, q.capacity));
    return 1;
}

// Encode the final write cursor in the close marker, including when full.
fn close(q: Ring) {
    if q.address == 0 { return; }
    let tail = ffi::atomic_load_i64(q.address);
    if tail >= 0 { ffi::atomic_store_i64(q.address, -1 - tail); }
}

// 1 received, 0 empty, -1 closed and drained or unavailable.
fn try_recv(q: Ring) -> i64, i32 {
    if q.address == 0 { return 0, -1; }
    let head = ffi::atomic_load_i64(q.address + 128);
    let tail = ffi::atomic_load_i64(q.address);
    if head == tail { return 0, 0; }
    if tail < 0 && head == -1 - tail { return 0, -1; }
    let value = ffi::atomic_load_i64(slot(q, head));
    ffi::atomic_store_i64(q.address + 128, advance(head, q.capacity));
    return value, 1;
}
