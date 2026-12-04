// Pure-K test diagnostics provider implementation (replaces test/cordis/diagnostics.c).

namespace diagnostics_impl;

import std;
import os;
import ffi;

extern ptr fn call_emit_diag(fp: u64, ctx: u64, diag_ptr: u64) -> i32;

const K_CORDIS_ERROR:   u32 = 1;
const K_CORDIS_WARNING: u32 = 2;

fn record(event: const u8[:], provider: const u8[:]) {
    var path: u8[>..] = [];
    if !env("K_CORDIS_TEST_LOG", path) || path.len == 0 { return; }
    let line = str(event, " ", provider, "\n");
    let _ = append_file(path[..], line[..]);
}

fn do_start(out_state: u64, provider: const u8[:], start_status: i32) -> i32 {
    let st = ffi::alloc(8);
    if out_state != 0 { ffi::store_u64(out_state, st); }
    record("start", provider);
    if st != 0 { start_status } else { 7 }
}

fn do_stop(state: u64, provider: const u8[:]) {
    if state != 0 { ffi::free(state); }
    record("stop", provider);
}

fn do_inspect(state: u64, snapshot: u64, emit: u64, ctx: u64, provider: const u8[:]) {
    if state == 0 || snapshot == 0 || emit == 0 { return; }
    let root_len = ffi::load_u64(snapshot + 8);
    let src_ptr = ffi::load_u64(snapshot + 16);
    let src_cnt = ffi::load_u64(snapshot + 24);
    if root_len == 0 || src_cnt == 0 || src_ptr == 0 { return; }
    let src0_contents_len = ffi::load_u64(src_ptr + 24);
    if src0_contents_len == 0 { return; }

    let msg = str("diagnostics from ", provider);
    let d = ffi::alloc(40);
    if d == 0 { return; }
    defer ffi::free(d);

    // 1. Missing file index (-1) must be rejected by sink.
    ffi::store_i32(d, -1);
    ffi::store_i32(d + 4, 1);
    ffi::store_i32(d + 8, 1);
    ffi::store_i32(d + 12, 0);
    ffi::store_i32(d + 16, 0);
    ffi::store_u32(d + 20, K_CORDIS_WARNING);
    ffi::store_u64(d + 24, ffi::slice_ptr(msg[..]));
    ffi::store_u64(d + 32, msg.len as u64);
    if call_emit_diag(emit, ctx, d) != 0 { return; }

    // 2. Reversed end range must be rejected by sink.
    ffi::store_i32(d, 0);
    ffi::store_i32(d + 4, 2);
    ffi::store_i32(d + 8, 5);
    ffi::store_i32(d + 12, 1);
    ffi::store_i32(d + 16, 1);
    if call_emit_diag(emit, ctx, d) != 0 { return; }

    // 3. Valid diagnostic on file 0.
    ffi::store_i32(d, 0);
    ffi::store_i32(d + 4, 1);
    ffi::store_i32(d + 8, 1);
    ffi::store_i32(d + 12, 0);
    ffi::store_i32(d + 16, 0);
    var reject_v: u8[>..] = [];
    if env("K_CORDIS_TEST_REJECT", reject_v) {
        ffi::store_u32(d + 20, K_CORDIS_ERROR);
    } else {
        ffi::store_u32(d + 20, K_CORDIS_WARNING);
    }
    let _ = call_emit_diag(emit, ctx, d);

    // 4. Optional input tamper hook for changed_input tests.
    var replace_path: u8[>..] = [];
    if env("K_CORDIS_TEST_CHANGE_INPUT", replace_path) && replace_path.len > 0 {
        let _ = write_file(replace_path[..], "changed while the provider was active");
    }

    // 5. Observe compiler diagnostics if present.
    let diag_ptr = ffi::load_u64(snapshot + 32);
    let diag_cnt = ffi::load_u64(snapshot + 40);
    if diag_cnt > 0 && diag_ptr != 0 {
        let orig_sev = ffi::load_u32(diag_ptr + 20);
        let orig_msg_len = ffi::load_u64(diag_ptr + 32);
        if orig_sev != K_CORDIS_ERROR || orig_msg_len == 0 { return; }
        let obs = "observed compiler diagnostic";
        ffi::store_u64(d + 24, ffi::slice_ptr(obs));
        ffi::store_u64(d + 32, obs.len as u64);
        let _ = call_emit_diag(emit, ctx, d);
    }
}

fn make_api(abi: u32, start_fp: u64, stop_fp: u64, inspect_fp: u64) -> u64 {
    let api = ffi::alloc(32);
    if api == 0 { return 0; }
    ffi::store_u32(api, abi);
    ffi::store_u32(api + 4, 32);
    ffi::store_u64(api + 8, start_fp);
    ffi::store_u64(api + 16, stop_fp);
    ffi::store_u64(api + 24, inspect_fp);
    api
}
