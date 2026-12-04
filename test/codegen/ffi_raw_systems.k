// Systems FFI: extern ptr fn, export raw fn, c_fn_ptr, re-entrant callbacks,
// raw C heap/memory access, mutexes, and 64-bit atomics.

import std;
import ffi;

extern ptr fn call_i32_2(fp: u64, a: i32, b: i32) -> i32;
extern ptr fn call_cb_runner(fp: u64, cb: u64, ctx: u64, x: i32) -> i32;

export raw "k_test_sysffi_add" fn raw_add(a: i32, b: i32) -> i32 {
    a + b
}

export raw "k_test_sysffi_cb" fn raw_cb(ctx: u64, x: i32) -> i32 {
    // Exercise local growable allocation inside a re-entrant raw callback.
    let tag = str("v=", x);
    let _ = ffi::write_bytes(ctx, tag[..]);
    ffi::store_i32(ctx + 32, tag.len as! i32);
    x * 3
}

export raw "k_test_sysffi_runner" fn raw_runner(cb: u64, ctx: u64, x: i32) -> i32 {
    let keep = str("outer-", x);
    let r = call_i32_2(cb, ctx as! i32, x);
    let _ = keep.len;
    r
}

extern ptr fn call_cb_u64_i32(fp: u64, ctx: u64, x: i32) -> i32;

export raw "k_test_sysffi_dispatch" fn raw_dispatch(cb: u64, ctx: u64, x: i32) -> i32 {
    var outer = str("outer-", x);
    let r = call_cb_u64_i32(cb, ctx, x + 1);
    outer.append("-done");
    if outer.len > 0 { return r + outer.len as! i32; }
    r
}

fn main() {
    // 1. Direct indirect call via c_fn_ptr + extern ptr fn
    let add_fp = c_fn_ptr(raw_add);
    assert(add_fp != 0);
    let s = call_i32_2(add_fp, 19, 23);

    // 2. Re-entrant callback (K -> extern ptr -> export raw -> extern ptr -> export raw)
    let buf = ffi::alloc(64);
    assert(buf != 0);
    defer ffi::free(buf);
    let disp_fp = c_fn_ptr(raw_dispatch);
    let cb_fp = c_fn_ptr(raw_cb);
    let r = call_cb_runner(disp_fp, cb_fp, buf, 7);
    let n = ffi::load_i32(buf + 32);
    let msg = ffi::bytes(buf, n);

    // 3. Raw memory load/store + atomics + mutex
    ffi::store_u64(buf + 40, 100);
    let old = ffi::atomic_add_i64(buf + 40, 25);
    let cas_ok = ffi::atomic_cas_i64(buf + 40, 125, 200);
    let cur = ffi::atomic_load_i64(buf + 40);
    let mu = ffi::mutex_new();
    ffi::mutex_lock(mu);
    ffi::mutex_unlock(mu);
    ffi::mutex_free(mu);

    print(s, " ", r, " ", msg, " ", old, " ", cas_ok, " ", cur);
}
