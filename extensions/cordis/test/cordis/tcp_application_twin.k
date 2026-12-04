// Pure-K twin stream provider for TOCTOU snapshot-isolation testing
// (replaces extensions/cordis/test/cordis/tcp_application_twin.cpp).
// Writes K_TEST_CORDIS_TWIN_LOADED if ever executed.

import std;
import os;
import ffi;
import cordis_tcp from "../../pkg";

var g_twin_api: u64 = 0;

fn mark_loaded() {
    var path: u8[>..] = [];
    if env("K_TEST_CORDIS_TWIN_LOADED", path) && path.len > 0 {
        let _ = write_file(path[..], "twin image executed");
    }
}

export raw "k_cordis_twin_start" fn twin_start(out_state: u64) -> i32 {
    if out_state != 0 { ffi::store_u64(out_state, 0); }
    mark_loaded();
    0
}

export raw "k_cordis_twin_stop" fn twin_stop(state: u64) {
    let _ = state;
}

export raw "k_cordis_tcp_stream_v1" fn entry() -> u64 {
    mark_loaded();
    if g_twin_api == 0 {
        g_twin_api = cordis_tcp::alloc_tcp_stream_api(c_fn_ptr(twin_start), c_fn_ptr(twin_stop));
    }
    g_twin_api
}
