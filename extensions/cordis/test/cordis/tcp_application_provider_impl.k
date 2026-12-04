// Shared pure-K implementation for tcp.stream application test providers
// (replaces extensions/cordis/test/cordis/tcp_application_provider.cpp).

namespace tcp_application_provider_impl;

import std;
import os;
import ffi;
import cordis_tcp from "../../pkg";

var g_provider_id: u8[>..] = [];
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
    let line = str(phase, " ", g_provider_id[..], "\n");
    append_log(path[..], line[..]);
}

export raw "k_cordis_app_prov_start" fn prov_start(out_state: u64) -> i32 {
    if out_state != 0 { ffi::store_u64(out_state, 0); }
    event("start");
    var marker: u8[>..] = [];
    if env("K_TEST_CORDIS_MUTATION_MARKER", marker) && marker.len > 0 && stat_kind(marker[..], true) == 1 {
        var target: u8[>..] = [];
        if !env("K_TEST_CORDIS_MUTATION_INPUT", target) || target.len == 0 { exit(1); }
        if !write_file(target[..], "changed during provider startup") { exit(1); }
    }
    0
}

export raw "k_cordis_app_prov_stop" fn prov_stop(state: u64) {
    let _ = state;
    event("stop");
}

fn entry(provider_id: const u8[:]) -> u64 {
    if g_api_ptr == 0 {
        g_provider_id.clear();
        g_provider_id.append(provider_id);
        g_api_ptr = cordis_tcp::alloc_tcp_stream_api(c_fn_ptr(prov_start), c_fn_ptr(prov_stop));
    }
    g_api_ptr
}
