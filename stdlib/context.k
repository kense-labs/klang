// The K standard library: `context` — structured request context with cascading
// cancellation trees, monotonic deadline tightening, inherited request metadata,
// and W3C Trace Context (`traceparent`) propagation.

namespace context;

import std;
import os;
import sync;
import time;
import hex;

const ERR_NONE:     i32 = 0;
const ERR_CANCELED: i32 = 1;
const ERR_DEADLINE: i32 = 2;

const MAX_ANCESTORS: i64 = 8;

struct KvSpan {
    k_off: i64 = 0,
    k_len: i64 = 0,
    v_off: i64 = 0,
    v_len: i64 = 0,
}

// Structured request context. Own cancellation token plus cloned ancestor tokens
// allow O(depth) cascading parent-to-child cancellation with zero background threads.
root struct Context {
    tok:          sync::CancelToken    = sync::CancelToken { .. },
    ancestors:    sync::CancelToken[8] = [sync::CancelToken { .. }; 8],
    anc_len:      i64                  = 0,
    has_deadline: bool                 = false,
    deadline_ns:  i64                  = 0,
    kv_pool:      u8[>..]              = [],
    kvs:          KvSpan[>..]          = [],
}

fn free_ctx(c: Context&) {
    if sync::cancel_token_valid(c.tok) { sync::cancel_token_release(c.tok); }
    for i in c.anc_len {
        if sync::cancel_token_valid(c.ancestors[i]) { sync::cancel_token_release(c.ancestors[i]); }
    }
    c.anc_len = 0;
    c.has_deadline = false;
    c.deadline_ns = 0;
    c.kv_pool.clear();
    c.kvs.clear();
}

// Initialize a root background context (never canceled, no deadline).
fn background(out: Context&) {
    free_ctx(out);
}

fn inherit_parent(parent: Context&, out: Context&) {
    free_ctx(out);
    var n: i64 = 0;
    if sync::cancel_token_valid(parent.tok) && n < MAX_ANCESTORS {
        out.ancestors[n] = sync::cancel_token_clone(parent.tok);
        n += 1;
    }
    for i in parent.anc_len {
        if n >= MAX_ANCESTORS { break; }
        if sync::cancel_token_valid(parent.ancestors[i]) {
            out.ancestors[n] = sync::cancel_token_clone(parent.ancestors[i]);
            n += 1;
        }
    }
    out.anc_len = n;
    out.has_deadline = parent.has_deadline;
    out.deadline_ns = parent.deadline_ns;
    out.kv_pool.append(parent.kv_pool[..]);
    for i in parent.kvs.len { out.kvs.push(parent.kvs[i]); }
}

// Derive a cancelable child context from `parent`. Canceling `parent` also cancels `out`.
fn with_cancel(parent: Context&, out: Context&) {
    inherit_parent(parent, out);
    out.tok = sync::cancel_token_new();
}

// Derive a child context with monotonic deadline `deadline_ns` (never looser than `parent`).
fn with_deadline(parent: Context&, deadline_ns: i64, out: Context&) {
    with_cancel(parent, out);
    if !out.has_deadline || deadline_ns < out.deadline_ns {
        out.has_deadline = true;
        out.deadline_ns = deadline_ns;
    }
}

// Derive a child context that expires after `timeout_ms` milliseconds from now.
fn with_timeout(parent: Context&, timeout_ms: i64, out: Context&) {
    let clamped = if timeout_ms < 0 { 0 } else { timeout_ms };
    with_deadline(parent, time::monotonic_ns() + clamped * 1000000, out);
}

// Trigger cancellation on `c` (and transitively on all derived child contexts).
fn cancel_ctx(c: Context&) {
    if sync::cancel_token_valid(c.tok) { sync::cancel_token_cancel(c.tok); }
}

// Inspect context status: `ERR_NONE`, `ERR_CANCELED`, or `ERR_DEADLINE`.
fn err(c: Context&) -> i32 {
    if sync::cancel_token_valid(c.tok) && sync::cancel_token_is_canceled(c.tok) {
        return ERR_CANCELED;
    }
    for i in c.anc_len {
        if sync::cancel_token_valid(c.ancestors[i]) && sync::cancel_token_is_canceled(c.ancestors[i]) {
            return ERR_CANCELED;
        }
    }
    if c.has_deadline && time::monotonic_ns() >= c.deadline_ns {
        return ERR_DEADLINE;
    }
    return ERR_NONE;
}

fn is_done(c: Context&) -> bool { return err(c) != ERR_NONE; }

// Remaining budget in milliseconds (`0, true` if deadline passed; `0, false` if no deadline).
fn remaining_ms(c: Context&) -> i64, bool {
    if !c.has_deadline { return 0, false; }
    let rem = c.deadline_ns - time::monotonic_ns();
    if rem <= 0 { return 0, true; }
    return (rem + 999999) / 1000000, true;
}

// Attach or shadow a request-scoped key-value metadata entry on `c`.
fn with_value(c: Context&, key: const u8[:], val: const u8[:]) {
    let ko = c.kv_pool.len;
    c.kv_pool.append(key);
    let vo = c.kv_pool.len;
    c.kv_pool.append(val);
    c.kvs.push(KvSpan { k_off: ko, k_len: key.len, v_off: vo, v_len: val.len });
}

// Look up the most recently bound value for `key` on `c` (appending to `out`).
fn get_value(c: Context&, key: const u8[:], out: u8[>..]&) -> bool {
    var i = c.kvs.len;
    while i > 0 {
        i -= 1;
        let sp = c.kvs[i];
        if c.kv_pool[sp.k_off..sp.k_off + sp.k_len] == key {
            out.append(c.kv_pool[sp.v_off..sp.v_off + sp.v_len]);
            return true;
        }
    }
    return false;
}

// ============================================================================
// W3C Trace Context (`traceparent`: `00-<32hex trace_id>-<16hex span_id>-<2hex flags>`)
// ============================================================================

struct TraceContext {
    trace_id: u8[16] = [0; 16],
    span_id:  u8[8]  = [0; 8],
    flags:    u8     = 1,
}

fn is_all_zero(b: const u8[:]) -> bool {
    var acc: u8 = 0;
    for i in b.len { acc |= b[i]; }
    return acc == 0;
}

fn parse_lower_hex_byte(hi: u8, lo: u8) -> u8, bool {
    let h: i32 = if hi >= '0' && hi <= '9' { hi - '0' }
        else if hi >= 'a' && hi <= 'f' { 10 + (hi - 'a') }
        else { -1 };
    let l: i32 = if lo >= '0' && lo <= '9' { lo - '0' }
        else if lo >= 'a' && lo <= 'f' { 10 + (lo - 'a') }
        else { -1 };
    if h < 0 || l < 0 { return 0, false; }
    return ((h << 4) | l) as! u8, true;
}

// Parse strict W3C `traceparent` header (55 lowercase hex/hyphen bytes; rejects `ff` version & all-zero IDs).
fn parse_traceparent(hdr: const u8[:], out: TraceContext&) -> bool {
    if hdr.len != 55 || hdr[2] != '-' || hdr[35] != '-' || hdr[52] != '-' { return false; }
    let ver, ok_v = parse_lower_hex_byte(hdr[0], hdr[1]);
    if !ok_v || ver == 0xff { return false; }
    var tc = TraceContext { .. };
    for i in 16 {
        let b, ok = parse_lower_hex_byte(hdr[3 + i * 2], hdr[4 + i * 2]);
        if !ok { return false; }
        tc.trace_id[i] = b;
    }
    for i in 8 {
        let b, ok = parse_lower_hex_byte(hdr[36 + i * 2], hdr[37 + i * 2]);
        if !ok { return false; }
        tc.span_id[i] = b;
    }
    let fl, ok_f = parse_lower_hex_byte(hdr[53], hdr[54]);
    if !ok_f { return false; }
    if is_all_zero(tc.trace_id[..]) || is_all_zero(tc.span_id[..]) { return false; }
    tc.flags = fl;
    out = tc;
    return true;
}

// Format a `TraceContext` into canonical 55-byte W3C `traceparent` format.
fn format_traceparent(tc: const TraceContext&, out: u8[>..]&) {
    out.append("00-");
    hex::encode(out, tc.trace_id[..]);
    out.push('-');
    hex::encode(out, tc.span_id[..]);
    out.push('-');
    var fl: u8[1] = [tc.flags];
    hex::encode(out, fl[..]);
}

// Generate a CSPRNG root W3C TraceContext with guaranteed non-zero trace_id and span_id.
fn new_root_trace(sampled: bool = true) -> TraceContext, bool {
    var tc = TraceContext { flags: if sampled { 1 } else { 0 } };
    if !random_bytes(tc.trace_id[..]) || !random_bytes(tc.span_id[..]) { return tc, false; }
    if is_all_zero(tc.trace_id[..]) { tc.trace_id[15] = 1; }
    if is_all_zero(tc.span_id[..]) { tc.span_id[7] = 1; }
    return tc, true;
}

// Derive a child span inheriting `parent.trace_id` and `parent.flags` with a fresh CSPRNG `span_id`.
fn child_span(parent: const TraceContext&) -> TraceContext, bool {
    var tc = parent;
    if !random_bytes(tc.span_id[..]) { return tc, false; }
    if is_all_zero(tc.span_id[..]) { tc.span_id[7] = 1; }
    return tc, true;
}
