// Shared pure-K implementation for tcp.policy test providers (replaces tcp_application_policy.c).

namespace tcp_application_policy_impl;

import std;
import os;
import ffi;

var g_provider_id: u8[>..] = [];
var g_max_cap:     u32     = 1;
var g_api_ptr:     u64     = 0;

fn append_log(path: const u8[:], line: const u8[:]) {
    var existing: u8[>..] = [];
    if stat_kind(path, true) == 1 { let _ = read_file(path, existing); }
    existing.append(line);
    let _ = write_file(path, existing[..]);
}

fn event(phase: const u8[:]) {
    var path: u8[>..] = [];
    if !env("K_TEST_CORDIS_APPLICATION_LOG", path) || path.len == 0 { return; }
    let line = str(phase, " policy ", g_provider_id[..], "\n");
    append_log(path[..], line[..]);
}

fn mutate_target_library() {
    var marker: u8[>..] = [];
    if !env("K_TEST_CORDIS_LIBRARY_MUTATION_MARKER", marker) || marker.len == 0 { return; }
    if stat_kind(marker[..], true) != 1 { return; }
    var target: u8[>..] = [];
    var repl:   u8[>..] = [];
    if !env("K_TEST_CORDIS_MUTATION_LIBRARY", target) || target.len == 0 ||
       !env("K_TEST_CORDIS_MUTATION_LIBRARY_WITH", repl) || repl.len == 0 {
        exit(1);
    }
    var bytes: u8[>..] = [];
    if !read_file(repl[..], bytes) || !write_file(target[..], bytes[..]) {
        exit(1);
    }
}

export raw "k_cordis_test_pol_start" fn pol_start(out_state: u64) -> i32 {
    if out_state != 0 { ffi::store_u64(out_state, 0); }
    event("start");
    mutate_target_library();
    0
}

export raw "k_cordis_test_pol_stop" fn pol_stop(state: u64) {
    let _ = state;
    event("stop");
}

export raw "k_cordis_test_pol_max" fn pol_max(state: u64) -> u32 {
    let _ = state;
    g_max_cap
}

fn entry(provider_id: const u8[:], max_capacity: u32) -> u64 {
    if g_api_ptr == 0 {
        g_provider_id.clear();
        g_provider_id.append(provider_id);
        g_max_cap = max_capacity;
        let p = ffi::alloc(32);
        ffi::store_u32(p, 1);
        ffi::store_u32(p + 4, 32);
        ffi::store_u64(p + 8, c_fn_ptr(pol_start));
        ffi::store_u64(p + 16, c_fn_ptr(pol_stop));
        ffi::store_u64(p + 24, c_fn_ptr(pol_max));
        g_api_ptr = p;
    }
    g_api_ptr
}
