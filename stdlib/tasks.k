// Composable, non-blocking async task combinators.
//
// Built directly on `task_join` and `task_select<E>`, every combinator returns
// a non-blocking K task that can be nested freely inside other `async fn`s and
// `task_scope`s without blocking sibling tasks on the driving thread. Losing
// branches and outer cancellations propagate and drain immediately.
namespace tasks;

import os;

enum Timed<T> {
    Done { value: T },
    TimedOut,
}

enum TimedVoid {
    Done,
    TimedOut,
}

enum Race<T> {
    First { value: T },
    Second { value: T },
}

enum Select2<A, B> {
    First { value: A },
    Second { value: B },
}

enum Select3<A, B, C> {
    First { value: A },
    Second { value: B },
    Third { value: C },
}

// Void-returning delay helper, ready to pair with payload-less task_select arms.
async fn sleep_ms_async(ms: i64) {
    let _ = await delay_ms(ms);
}

// Non-blocking concurrent joins (nestable inside async fn and task_scope).

fn join2<A, B>(a: task<A>, b: task<B>) -> task<A, B> {
    return task_join(a, b);
}

fn join3<A, B, C>(a: task<A>, b: task<B>, c: task<C>) -> task<A, B, C> {
    return task_join(a, b, c);
}

fn join2_void(a: task<>, b: task<>) -> task<> {
    return task_join(a, b);
}

// Non-blocking deadline / timeout combinators.
// On expiry, `t` is cancelled and drained immediately before returning.

// Fixed-size result timeout: returns (value, true) or (default<T>(), false).
async fn timeout<T>(t: task<T>, ms: i64) -> T, bool {
    match await task_select<Timed<T>..>(t, sleep_ms_async(ms)) {
        Done d => { return d.value, true; },
        TimedOut => { return default<T>(), false; },
    }
}

// General timeout for fixed or variable-size non-resizable T (e.g. u8[], Packet, channel::Recv<T>..).
fn timeout_any<T>(t: task<T>, ms: i64) -> task<Timed<T>..> {
    return task_select<Timed<T>..>(t, sleep_ms_async(ms));
}

// Void task timeout: returns true if `t` finished before `ms`, false on timeout.
async fn timeout_void(t: task<>, ms: i64) -> bool {
    match await task_select<TimedVoid>(t, sleep_ms_async(ms)) {
        Done => { return true; },
        TimedOut => { return false; },
    }
}

async fn adapt_to_var_bytes(t: task<u8[>..]>) -> u8[] {
    let buf = await t;
    return buf;
}

// Resizable byte-buffer timeout: returns (bytes, true) or (empty, false).
async fn timeout_bytes(t: task<u8[>..]>, ms: i64) -> u8[>..], bool {
    var out: u8[>..] = [];
    match await task_select<Timed<u8[]>..>(adapt_to_var_bytes(t), sleep_ms_async(ms)) {
        Done d => {
            out.append(d.value);
            return out, true;
        },
        TimedOut => {
            return out, false;
        },
    }
}

// Non-blocking races and heterogeneous selects (losing branches cancel and drain immediately).

// Homogeneous 2-way race for fixed-size T: returns (winner_value, 0 or 1).
async fn race<T>(a: task<T>, b: task<T>) -> T, i32 {
    match await task_select<Race<T>..>(a, b) {
        First f => { return f.value, 0; },
        Second s => { return s.value, 1; },
    }
}

// Homogeneous 2-way race for fixed or variable-size non-resizable T.
fn race_any<T>(a: task<T>, b: task<T>) -> task<Race<T>..> {
    return task_select<Race<T>..>(a, b);
}

// Heterogeneous 2-way and 3-way select (fixed or variable-size non-resizable A, B, C).
fn select2<A, B>(a: task<A>, b: task<B>) -> task<Select2<A, B>..> {
    return task_select<Select2<A, B>..>(a, b);
}

fn select3<A, B, C>(a: task<A>, b: task<B>, c: task<C>) -> task<Select3<A, B, C>..> {
    return task_select<Select3<A, B, C>..>(a, b, c);
}
