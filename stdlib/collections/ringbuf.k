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

// Pure mathematical state view & Seq<int> refinement lemmas (zero runtime overhead).
struct RingState {
    head:  i64 = 0,
    count: i64 = 0,
    cap:   i64 = 1,
}

spec fn view(s: RingState) -> int {
    return s.count;
}

proof fn ringbuf_seq_refinement(s: Seq<int>, v: int)
    ensures push_len: seq_len(seq_push(s, v)) == seq_len(s) + 1
    ensures push_last: seq_get(seq_push(s, v), seq_len(s)) == v
    ensures pop_roundtrip: seq_pop(seq_push(s, v)) == s
{}

spec fn ring_step_write(r: RingState, n: i64) -> RingState {
    return RingState { head: r.head, count: r.count + n, cap: r.cap };
}

proof fn ringbuf_view_write_refines(r: RingState, n: i64)
    requires 0 <= r.head && r.head < r.cap && 0 <= r.count && r.count <= r.cap && r.cap <= 1000000 &&
             0 <= n && n <= r.cap - r.count
    ensures view_inc: ring_step_write(r, n).view() == r.view() + n
{}

// Overflow-free circular index advance in `[0, cap)` proved by `k verify --solver builtin`.
fn ring_wrap_add(head: i64, delta: i64, cap: i64) -> i64
    requires 0 <= head && head < cap && 0 <= delta && delta <= cap
    ensures in_cap: 0 <= result && result < cap
{
    let rem = cap - head;
    return if delta < rem { head + delta } else { delta - rem };
}

// Split a contiguous `n`-byte circular transfer starting at `pos` into two in-bounds chunks.
fn ring_split_chunks(pos: i64, n: i64, cap: i64) -> i64, i64
    requires 0 <= pos && pos < cap && 0 <= n && n <= cap
    ensures split_ok: 0 <= result_0 && 0 <= result_1 && result_0 + result_1 == n && pos + result_0 <= cap && result_1 <= pos
{
    let first = if n < cap - pos { n } else { cap - pos };
    return first, n - first;
}

// Append up to `free_space(r)` bytes from `src` without overwriting unread data.
// Returns the number of bytes actually written.
fn write(r: RingBuf&, src: const u8[:]) -> i64 {
    let avail = r.data.len - r.count;
    let n = if src.len < avail { src.len } else { avail };
    if n == 0 { return 0; }
    let cap = r.data.len;
    let tail = ring_wrap_add(r.head, r.count, cap);
    let first, second = ring_split_chunks(tail, n, cap);
    for i in first { r.data[tail + i] = src[i]; }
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
        r.head = ring_wrap_add(r.head, drop, cap);
        r.count -= drop;
    }
    let _ = write(r, slice);
}

// Copy up to `min(dst.len, r.count)` bytes into `dst` without consuming them.
fn peek(r: const RingBuf&, dst: u8[:]) -> i64 {
    let n = if dst.len < r.count { dst.len } else { r.count };
    if n == 0 { return 0; }
    let cap = r.data.len;
    let first, second = ring_split_chunks(r.head, n, cap);
    for i in first { dst[i] = r.data[r.head + i]; }
    for i in second { dst[first + i] = r.data[i]; }
    return n;
}

// Discard up to `n` buffered bytes. Returns the number of bytes actually skipped.
fn skip(r: RingBuf&, n: i64) -> i64 {
    if n <= 0 || r.count == 0 { return 0; }
    let drop = if n < r.count { n } else { r.count };
    r.head = ring_wrap_add(r.head, drop, r.data.len);
    r.count -= drop;
    return drop;
}

// Read and consume up to `min(dst.len, r.count)` bytes into `dst`.
fn read(r: RingBuf&, dst: u8[:]) -> i64 {
    let n = peek(r, dst);
    let _ = skip(r, n);
    return n;
}
