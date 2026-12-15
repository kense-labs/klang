// The K standard library: `collections.ringbuf`: Fixed-capacity circular byte
// ring buffer supporting stream I/O (`write`/`read`/`peek`/`skip`) and rolling
// overwrite mode (`write_overwrite`).

namespace ringbuf;

import std;

root struct RingBuf {
    data:  u8[>..] = [],
    head:  i64     = 0,
    count: i64     = 0,
}

// Initialize the ring buffer with `cap > 0` bytes capacity.
fn init(r: RingBuf&, cap: i64) -> bool {
    if cap <= 0 { return false; }
    r.data.resize(0);
    r.data.resize(cap, 0);
    r.head = 0;
    r.count = 0;
    return true;
}

fn capacity(r: const RingBuf&) -> i64 { return r.data.len; }
fn len(r: const RingBuf&) -> i64 { return r.count; }
fn free_space(r: const RingBuf&) -> i64 { return r.data.len - r.count; }
fn is_empty(r: const RingBuf&) -> bool { return r.count == 0; }
fn is_full(r: const RingBuf&) -> bool { return r.data.len > 0 && r.count == r.data.len; }

fn clear(r: RingBuf&) {
    r.head = 0;
    r.count = 0;
}

// Append up to `free_space(r)` bytes from `src` without overwriting unread data.
// Returns the number of bytes actually written.
fn write(r: RingBuf&, src: const u8[:]) -> i64 {
    let avail = r.data.len - r.count;
    let n = if src.len < avail { src.len } else { avail };
    if n == 0 { return 0; }
    let cap = r.data.len;
    let tail = (r.head + r.count) % cap;
    let first = if n < cap - tail { n } else { cap - tail };
    for i in first { r.data[tail + i] = src[i]; }
    let second = n - first;
    for i in second { r.data[i] = src[first + i]; }
    r.count += n;
    return n;
}

// Write all bytes of `src`, evicting the oldest unread bytes if capacity is exceeded.
fn write_overwrite(r: RingBuf&, src: const u8[:]) {
    let cap = r.data.len;
    if cap == 0 || src.len == 0 { return; }
    var slice = src;
    if slice.len >= cap {
        // Only the last `cap` bytes survive.
        slice = src[src.len - cap..];
        for i in cap { r.data[i] = slice[i]; }
        r.head = 0;
        r.count = cap;
        return;
    }
    let avail = cap - r.count;
    if slice.len > avail {
        let drop = slice.len - avail;
        r.head = (r.head + drop) % cap;
        r.count -= drop;
    }
    let _ = write(r, slice);
}

// Copy up to `min(dst.len, r.count)` bytes into `dst` without consuming them.
fn peek(r: const RingBuf&, dst: u8[:]) -> i64 {
    let n = if dst.len < r.count { dst.len } else { r.count };
    if n == 0 { return 0; }
    let cap = r.data.len;
    let first = if n < cap - r.head { n } else { cap - r.head };
    for i in first { dst[i] = r.data[r.head + i]; }
    let second = n - first;
    for i in second { dst[first + i] = r.data[i]; }
    return n;
}

// Discard up to `n` buffered bytes. Returns the number of bytes actually skipped.
fn skip(r: RingBuf&, n: i64) -> i64 {
    if n <= 0 || r.count == 0 { return 0; }
    let drop = if n < r.count { n } else { r.count };
    r.head = (r.head + drop) % r.data.len;
    r.count -= drop;
    return drop;
}

// Read and consume up to `min(dst.len, r.count)` bytes into `dst`.
fn read(r: RingBuf&, dst: u8[:]) -> i64 {
    let n = peek(r, dst);
    let _ = skip(r, n);
    return n;
}
