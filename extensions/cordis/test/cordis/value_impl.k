// Shared pure-K test value provider implementation (replaces extensions/cordis/test/cordis/value.c).

namespace value_impl;

import std;
import os;
import ffi;

var g_provider:     u8[>..] = [];
var g_value:        i32     = 0;
var g_start_status: i32     = 0;
var g_api_ptr:      u64     = 0;

fn record(event: const u8[:]) {
    var path: u8[>..] = [];
    if !env("K_CORDIS_TEST_LOG", path) || path.len == 0 { return; }
    var existing: u8[>..] = [];
    if stat_kind(path[..], true) == 1 { let _ = read_file(path[..], existing); }
    existing.append(event);
    existing.push(' ');
    existing.append(g_provider[..]);
    existing.push('\n');
    let _ = write_file(path[..], existing[..]);
}

export raw "k_cordis_val_start" fn val_start(out_state: u64) -> i32 {
    let p = ffi::alloc(4);
    if p == 0 { return 7; }
    ffi::store_i32(p, g_value);
    if out_state != 0 { ffi::store_u64(out_state, p); }
    record("start");
    g_start_status
}

export raw "k_cordis_val_stop" fn val_stop(state: u64) {
    ffi::free(state);
    record("stop");
}

export raw "k_cordis_val_read" fn val_read(state: u64) -> i32 {
    ffi::load_i32(state)
}

fn entry(provider: const u8[:], val: i32, abi: u32, start_status: i32) -> u64 {
    if g_api_ptr == 0 {
        g_provider.clear();
        g_provider.append(provider);
        g_value = val;
        g_start_status = start_status;
        let p = ffi::alloc(32);
        ffi::store_u32(p, abi);
        ffi::store_u32(p + 4, 32);
        ffi::store_u64(p + 8, c_fn_ptr(val_start));
        ffi::store_u64(p + 16, c_fn_ptr(val_stop));
        ffi::store_u64(p + 24, c_fn_ptr(val_read));
        g_api_ptr = p;
    }
    g_api_ptr
}
