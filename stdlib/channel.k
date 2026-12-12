// Bounded FIFO async channels with backpressure and instant cancellation.
//
// ByteChannel transfers raw byte chunks with an optional per-chunk byte cap.
// Channel<T> transfers typed K values (primitives, structs, variable-size
// arrays, and payload enums) using K's built-in to_bytes/from_bytes framing.
// Channels are lightweight ref-counted handles: multiple concurrent tasks in a
// task_scope (or across OS threads) may share a handle freely, close() marks
// end-of-stream while letting receivers drain buffered items, and release()
// detaches the handle from the runtime table once all tasks are done with it.
namespace channel;

import os;

struct ByteChannel {
    id: u64,
}

struct Channel<T> {
    id: u64,
}

enum Recv<T> {
    Value { item: T },
    Empty,
    Closed,
}

struct ChanWaitTask {
    token: u64,
}

struct ChanSendTask {
    token: u64,
}

extern fn chan_open_raw(capacity: i64, max_chunk_bytes: i64) -> u64 = "k_os_chan_open";
extern fn chan_close_raw(id: u64) = "k_os_chan_close";
extern fn chan_release_raw(id: u64) = "k_os_chan_release";
extern fn chan_is_closed_raw(id: u64) -> bool = "k_os_chan_is_closed";
extern fn chan_len_raw(id: u64) -> i64 = "k_os_chan_len";
extern fn chan_capacity_raw(id: u64) -> i64 = "k_os_chan_capacity";
extern fn chan_try_send_raw(id: u64, data: const u8[:]) -> i32 = "k_os_chan_try_send";
extern fn chan_try_recv_raw(id: u64, out: u8[>..]&) -> i32 = "k_os_chan_try_recv";
extern fn chan_send_open(id: u64, data: const u8[:]) -> own ChanSendTask = "k_os_chan_send_open";
extern fn chan_send_discard(task: own ChanSendTask) = "k_os_chan_send_discard";
extern fn chan_wait_open(id: u64, kind: i32) -> own ChanWaitTask = "k_os_chan_wait_open";
extern fn chan_wait_discard(task: own ChanWaitTask) = "k_os_chan_wait_discard";

// Raw byte-chunk channels.

fn open_bytes(capacity: i64, max_chunk_bytes: i64 = 1048576) -> ByteChannel {
    return ByteChannel { id: chan_open_raw(capacity, max_chunk_bytes) };
}

fn close(ch: ByteChannel) {
    chan_close_raw(ch.id);
}

fn release(ch: ByteChannel) {
    chan_release_raw(ch.id);
}

fn is_closed(ch: ByteChannel) -> bool {
    return chan_is_closed_raw(ch.id);
}

fn len(ch: ByteChannel) -> i64 {
    return chan_len_raw(ch.id);
}

fn capacity(ch: ByteChannel) -> i64 {
    return chan_capacity_raw(ch.id);
}

// Non-blocking send: 1 sent, 0 full, -1 closed / oversized / invalid.
fn try_send(ch: ByteChannel, data: const u8[:]) -> i32 {
    return chan_try_send_raw(ch.id, data);
}

// Non-blocking receive into `out`: 1 received, 0 empty, -1 closed and empty.
fn try_recv(ch: ByteChannel, out: u8[>..]&) -> i32 {
    return chan_try_recv_raw(ch.id, out);
}

// Suspends while the channel is full; copies `data` into the task so callers
// need not keep `data` borrowed across awaits. Returns false on close/error.
fn send_async(ch: ByteChannel, data: const u8[:]) -> task<bool> {
    return native_task<bool>(chan_send_open(ch.id, data));
}

// Suspends while empty; appends the next chunk to `out` and returns true,
// or false once closed and drained.
async fn recv_async(ch: ByteChannel, out: u8[>..]&) -> bool {
    loop {
        let r = chan_try_recv_raw(ch.id, out);
        if r > 0 { return true; }
        if r < 0 { return false; }
        let w = await native_task<i32>(chan_wait_open(ch.id, 2));
        if w < 0 {
            return chan_try_recv_raw(ch.id, out) > 0;
        }
    }
}

// Owned-result receive: takes no borrowed output buffer and boxes into task<u8[>..], bool>.
async fn recv_async(ch: ByteChannel) -> u8[>..], bool {
    var out: u8[>..] = [];
    loop {
        let r = chan_try_recv_raw(ch.id, out);
        if r > 0 { return out, true; }
        if r < 0 { return out, false; }
        let w = await native_task<i32>(chan_wait_open(ch.id, 2));
        if w < 0 {
            if chan_try_recv_raw(ch.id, out) > 0 { return out, true; }
            return out, false;
        }
    }
}

// Generic typed channels.

fn open<T>(capacity: i64, max_item_bytes: i64 = 0) -> Channel<T> {
    return Channel<T> { id: chan_open_raw(capacity, max_item_bytes) };
}

fn close<T>(ch: Channel<T>) {
    chan_close_raw(ch.id);
}

fn release<T>(ch: Channel<T>) {
    chan_release_raw(ch.id);
}

fn is_closed<T>(ch: Channel<T>) -> bool {
    return chan_is_closed_raw(ch.id);
}

fn len<T>(ch: Channel<T>) -> i64 {
    return chan_len_raw(ch.id);
}

fn capacity<T>(ch: Channel<T>) -> i64 {
    return chan_capacity_raw(ch.id);
}

// Non-blocking typed send: 1 sent, 0 full, -1 closed / oversized / invalid.
fn try_send<T>(ch: Channel<T>, value: T) -> i32 {
    let raw = to_bytes([copy(value)]);
    return chan_try_send_raw(ch.id, raw);
}

// Async typed send with backpressure; works for both fixed-size and
// variable-size types T and returns an explicit task<bool>.
fn send_async<T>(ch: Channel<T>, value: T) -> task<bool> {
    let raw = to_bytes([copy(value)]);
    return native_task<bool>(chan_send_open(ch.id, raw));
}

// Non-blocking typed receive for fixed-size types T:
// returns (value, 1) on success, (default<T>(), 0) if empty, (default<T>(), -1) if closed.
fn try_recv<T>(ch: Channel<T>) -> T, i32 {
    var raw: u8[>..] = [];
    let r = chan_try_recv_raw(ch.id, raw);
    if r <= 0 { return default<T>(), r; }
    let back, ok = from_bytes<T[>..]>(raw);
    if !ok || back.len != 1 { return default<T>(), -1; }
    for elem in back {
        return copy(elem), 1;
    }
    return default<T>(), -1;
}

// Async typed receive for fixed-size types T:
// returns (value, true) or (default<T>(), false) once closed and drained.
async fn recv_async<T>(ch: Channel<T>) -> T, bool {
    var closing = false;
    loop {
        // Keep the decode buffer local to try_recv. Only the handle and
        // close state survive suspension. Poll again after a close wakeup
        // to drain messages queued before the channel was closed.
        {
            let value, status = try_recv<T>(ch);
            if status > 0 { return value, true; }
            if status < 0 || closing { return default<T>(), false; }
        }
        let ready = await native_task<i32>(chan_wait_open(ch.id, 2));
        closing = ready < 0;
    }
}

// Non-blocking receive supporting both fixed-size and variable-size types T.
fn try_recv_any<T>(ch: Channel<T>) -> Recv<T>.. {
    var raw: u8[>..] = [];
    let r = chan_try_recv_raw(ch.id, raw);
    if r == 0 { return Recv<T>.Empty; }
    if r < 0 { return Recv<T>.Closed; }
    let back, ok = from_bytes<T[>..]>(raw);
    if !ok || back.len != 1 { return Recv<T>.Closed; }
    for elem in back {
        return Recv<T>.Value { item: copy(elem) };
    }
    return Recv<T>.Closed;
}

// Async receive supporting both fixed-size and variable-size types T.
async fn recv_any_async<T>(ch: Channel<T>) -> Recv<T>.. {
    var closing = false;
    loop {
        // Decode directly into the return value. The input is dead before
        // suspension, so a waiting receiver needs no persistent byte array.
        {
            var raw: u8[>..] = [];
            let status = chan_try_recv_raw(ch.id, raw);
            if status > 0 {
                let back, ok = from_bytes<T[>..]>(raw);
                if ok && back.len == 1 {
                    for elem in back {
                        return Recv<T>.Value { item: copy(elem) };
                    }
                }
                return Recv<T>.Closed;
            }
            if status < 0 || closing { return Recv<T>.Closed; }
        }
        let ready = await native_task<i32>(chan_wait_open(ch.id, 2));
        closing = ready < 0;
    }
}

// Leave the channel lock available to the peer. Bound the number of
// clock reads even on systems with coarse monotonic clocks.
fn handoff_pause() {
    let start = clock_ns();
    for i in 64 {
        if clock_ns() - start >= 1600 { break; }
    }
}

// Dedicated OS threads only. Keep the encoded frame across attempts.
// A full queue has not accepted the frame, so it is safe to retry.
fn send_blocking<T>(ch: Channel<T>, value: T) -> bool {
    let raw = to_bytes([copy(value)]);
    for i in 8 {
        let r = chan_try_send_raw(ch.id, raw);
        if r != 0 { return r > 0; }
        handoff_pause();
    }
    return native_task<bool>(chan_send_open(ch.id, raw)).join();
}

// As with recv_async, this is for fixed-size T. Only an empty queue
// permits retry. Closed, invalid and malformed results are terminal.
fn recv_blocking<T>(ch: Channel<T>) -> T, bool {
    for i in 8 {
        let value, r = try_recv<T>(ch);
        if r != 0 { return value, r > 0; }
        handoff_pause();
    }
    return recv_async(ch).join();
}
