// Pure-K mock inference provider (replaces extensions/cordis/test/cordis/mock_inference.cpp).

import std;
import os;
import ffi;
import cordis_service from "../../pkg";

const INF_OK:            i32 = 0;
const INF_INVALID_INPUT: i32 = 1;
const INF_BUSY:          i32 = 2;
const INF_FAILED:        i32 = 3;

struct TensorInfo {
    rank:       u32    = 0,
    elements:   u32    = 0,
    dimensions: i64[8] = [0, 0, 0, 0, 0, 0, 0, 0],
}

struct InferenceLayout {
    input:  TensorInfo = TensorInfo {},
    output: TensorInfo = TensorInfo {},
}

// Request layout (72 bytes):
//   0..55: k_foreign_task (56B)
//  56:     value (f32)
//  60:     null_task (i32)
//  64:     completed (i32)
//
// State layout (24 bytes):
//   0: ready (i32), 4: pad
//   8: err_ptr (u64)
//  16: arena_bytes (u64)

var g_err_msg: u64 = 0;
var g_api_ptr: u64 = 0;

export raw "k_mock_inf_poll" fn mock_poll(frame: u64, result: u64) -> i32 {
    ffi::store_i32(frame + 64, 1);
    if result != 0 {
        ffi::store_i32(result, INF_OK);
        ffi::store_u32(result + 4, 1);
    }
    cordis_service::TASK_POLL_READY
}

export raw "k_mock_inf_cancel" fn mock_cancel(frame: u64) { let _ = frame; }
export raw "k_mock_inf_drain" fn mock_drain(frame: u64) -> bool { let _ = frame; true }
export raw "k_mock_inf_finish" fn mock_finish(frame: u64, st: i32, started: bool) {
    let _ = frame; let _ = st; let _ = started;
}

export raw "k_mock_inf_start" fn mock_start(out_state: u64) -> i32 {
    var v: u8[>..] = [];
    if env("K_MOCK_INF_FAIL_START", v) && v.len > 0 { return 1; }
    v.clear();
    if env("K_MOCK_INF_MUTATE_MODEL", v) && v.len > 0 {
        var cur: u8[>..] = [];
        if stat_kind(v[..], true) == 1 { let _ = read_file(v[..], cur); }
        cur.push('!');
        let _ = write_file(v[..], cur[..]);
    }
    let st = ffi::alloc(24);
    if st == 0 { return 1; }
    ffi::store_u64(st + 16, 4096);
    if out_state != 0 { ffi::store_u64(out_state, st); }
    0
}

export raw "k_mock_inf_stop" fn mock_stop(state: u64) {
    ffi::free(state);
}

export raw "k_mock_inf_init_model" fn mock_init_model(state: u64, data: u64, length: u64, rt: u64) -> i32 {
    let _ = rt;
    if length == 10 {
        var b: u8[>..] = [];
        let _ = ffi::bytes(data, 10, b);
        if cordis_graph::bytes_eq(b[..], "FAIL_MODEL") {
            if g_err_msg == 0 { g_err_msg = cordis_service::heap_dup_str("mock rejected model"); }
            ffi::store_u64(state + 8, g_err_msg);
            return INF_FAILED;
        }
    }
    ffi::store_i32(state, 1);
    ffi::store_u64(state + 8, 0);
    INF_OK
}

export raw "k_mock_inf_model_error" fn mock_model_error(state: u64) -> u64 {
    ffi::load_u64(state + 8)
}

export raw "k_mock_inf_layout" fn mock_layout(state: u64) -> InferenceLayout {
    let _ = state;
    var l = InferenceLayout {};
    l.input.rank = 1;
    l.input.elements = 1;
    l.input.dimensions[0] = 1;
    l.output.rank = 1;
    l.output.elements = 1;
    l.output.dimensions[0] = 1;
    l
}

export raw "k_mock_inf_request" fn mock_request(state: u64, input: u64, elems: u64, out_req: u64) -> i32 {
    let _ = state;
    if elems != 1 { return INF_INVALID_INPUT; }
    let x = ffi::load_f32(input);
    if x == -1.0 { return INF_BUSY; }
    if x == -2.0 { return INF_INVALID_INPUT; }
    if x == -3.0 { return INF_FAILED; }
    if x == -4.0 {
        ffi::store_u64(out_req, 0);
        return INF_OK;
    }
    let r = ffi::alloc(72);
    if r == 0 { return INF_FAILED; }
    ffi::store_u32(r, cordis_service::FT_ABI_VERSION);
    ffi::store_u32(r + 4, cordis_service::FT_BASE_SIZE);
    ffi::store_u64(r + 8, 8);
    ffi::store_u64(r + 16, r);
    ffi::store_u64(r + 24, c_fn_ptr(mock_poll));
    ffi::store_u64(r + 32, c_fn_ptr(mock_cancel));
    ffi::store_u64(r + 40, c_fn_ptr(mock_drain));
    ffi::store_u64(r + 48, c_fn_ptr(mock_finish));
    ffi::store_f32(r + 56, x * 2.0);
    ffi::store_i32(r + 60, if x == -5.0 { 1 } else { 0 });
    ffi::store_u64(out_req, r);
    INF_OK
}

export raw "k_mock_inf_task" fn mock_task(state: u64, req: u64) -> u64 {
    let _ = state;
    if req == 0 || ffi::load_i32(req + 60) != 0 { return 0; }
    req
}

export raw "k_mock_inf_output" fn mock_output(state: u64, req: u64, out: u64, elems: u64) -> u32 {
    let _ = state;
    if req == 0 || out == 0 || elems < 1 { return 0; }
    ffi::store_f32(out, ffi::load_f32(req + 56));
    1
}

export raw "k_mock_inf_close" fn mock_close(state: u64, req: u64) {
    let _ = state;
    ffi::free(req);
}

export raw "k_mock_inf_arena" fn mock_arena(state: u64, out: u64) -> i32 {
    if out == 0 { return 0; }
    ffi::store_u64(out, ffi::load_u64(state + 16));
    ffi::store_u64(out + 8, 1024);
    ffi::store_u64(out + 16, 2048);
    1
}

export raw "k_cordis_inference_v1" fn entry() -> u64 {
    if g_api_ptr == 0 {
        let p = ffi::alloc(88);
        ffi::store_u32(p, 1);
        ffi::store_u32(p + 4, 88);
        ffi::store_u64(p + 8, c_fn_ptr(mock_start));
        ffi::store_u64(p + 16, c_fn_ptr(mock_stop));
        ffi::store_u64(p + 24, c_fn_ptr(mock_init_model));
        ffi::store_u64(p + 32, c_fn_ptr(mock_model_error));
        ffi::store_u64(p + 40, c_fn_ptr(mock_layout));
        ffi::store_u64(p + 48, c_fn_ptr(mock_request));
        ffi::store_u64(p + 56, c_fn_ptr(mock_task));
        ffi::store_u64(p + 64, c_fn_ptr(mock_output));
        ffi::store_u64(p + 72, c_fn_ptr(mock_close));
        ffi::store_u64(p + 80, c_fn_ptr(mock_arena));
        g_api_ptr = p;
    }
    g_api_ptr
}
