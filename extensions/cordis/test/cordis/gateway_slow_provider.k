// Pure-K slow inference test provider for gateway drain/cancellation testing
// (replaces extensions/cordis/test/cordis/gateway_slow_provider.cpp).

import std;
import os;
import ffi;
import cordis_service from "../../pkg";

const INF_OK:            i32 = 0;
const INF_INVALID_INPUT: i32 = 1;

struct TensorInfo {
    rank:       u32    = 0,
    elements:   u32    = 0,
    dimensions: i64[8] = [0, 0, 0, 0, 0, 0, 0, 0],
}

struct InferenceLayout {
    input:  TensorInfo = TensorInfo {},
    output: TensorInfo = TensorInfo {},
}

fn log_event(ev: const u8[:]) {
    var cur: u8[>..] = [];
    if stat_kind("task.events", true) == 1 { let _ = read_file("task.events", cur); }
    cur.append(ev);
    cur.push('\n');
    let _ = write_file("task.events", cur[..]);
}

fn released(gate: const u8[:]) -> bool {
    stat_kind(gate, true) == 1
}

// Request layout (120 bytes):
//   0..63: k_foreign_task_ready
//  64:     v0 (f32), 68: v1 (f32)
//  72:     mutex (u64)
//  80:     worker (u64)
//  88:     waker_ctx (u64), 96: waker_sig (u64)
// 104:     cancelled (i32), 108: ready (i32), 112: published (i32)

export raw "k_gwslow_worker" fn slow_worker(req: u64) {
    let mu = ffi::load_u64(req + 72);
    loop {
        ffi::mutex_lock(mu);
        let gate = if ffi::load_i32(req + 104) != 0 { "release-drain" } else { "release-task" };
        if released(gate) {
            ffi::store_i32(req + 108, 1);
            cordis_service::wake_waker_at(req + 88, cordis_service::TASK_WAKE_READY);
            ffi::mutex_unlock(mu);
            return;
        }
        ffi::mutex_unlock(mu);
        sleep_ms(2);
    }
}

export raw "k_gwslow_poll" fn slow_poll(req: u64, res: u64) -> i32 {
    let mu = ffi::load_u64(req + 72);
    ffi::mutex_lock(mu);
    if ffi::load_i32(req + 108) != 0 {
        if res != 0 {
            ffi::store_i32(res, INF_OK);
            ffi::store_u32(res + 4, 2);
        }
        ffi::mutex_unlock(mu);
        return cordis_service::TASK_POLL_READY;
    }
    if ffi::load_u64(req + 80) == 0 {
        let th = ffi::thread_spawn_raw(c_fn_ptr(slow_worker), req);
        ffi::store_u64(req + 80, th);
        log_event("started");
    }
    ffi::mutex_unlock(mu);
    cordis_service::TASK_POLL_PENDING
}

export raw "k_gwslow_cancel" fn slow_cancel(req: u64) {
    let mu = ffi::load_u64(req + 72);
    ffi::mutex_lock(mu);
    ffi::store_i32(req + 104, 1);
    log_event("cancelled");
    ffi::mutex_unlock(mu);
}

export raw "k_gwslow_drain" fn slow_drain(req: u64) -> bool {
    let mu = ffi::load_u64(req + 72);
    ffi::mutex_lock(mu);
    let ok = ffi::load_u64(req + 80) == 0 || ffi::load_i32(req + 108) != 0;
    ffi::mutex_unlock(mu);
    ok
}

export raw "k_gwslow_arm" fn slow_arm(req: u64, waker: u64) -> bool {
    let mu = ffi::load_u64(req + 72);
    ffi::mutex_lock(mu);
    if waker != 0 && ffi::load_u64(waker + 8) != 0 {
        ffi::store_u64(req + 88, ffi::load_u64(waker));
        ffi::store_u64(req + 96, ffi::load_u64(waker + 8));
    }
    let park = ffi::load_i32(req + 108) == 0;
    ffi::mutex_unlock(mu);
    park
}

export raw "k_gwslow_finish" fn slow_finish(req: u64, state: i32, started: bool) {
    let _ = started;
    let th = ffi::load_u64(req + 80);
    if th != 0 {
        ffi::thread_join_raw(th);
        ffi::store_u64(req + 80, 0);
    }
    let pub_ok = state == cordis_service::TASK_SUCCEEDED;
    ffi::store_i32(req + 112, if pub_ok { 1 } else { 0 });
    log_event(if pub_ok { "completed" } else { "drained" });
}

var g_err_str: u64 = 0;
var g_api_ptr: u64 = 0;

export raw "k_gwslow_start" fn slow_start(out_st: u64) -> i32 {
    if out_st != 0 { ffi::store_u64(out_st, 0); }
    INF_OK
}

export raw "k_gwslow_stop" fn slow_stop(st: u64) {
    let _ = st;
    log_event("stopped");
}

export raw "k_gwslow_init_model" fn slow_init_model(st: u64, d: u64, n: u64, rt: u64) -> i32 {
    let _ = st; let _ = d; let _ = n; let _ = rt;
    INF_OK
}

export raw "k_gwslow_model_error" fn slow_model_error(st: u64) -> u64 {
    let _ = st;
    if g_err_str == 0 { g_err_str = cordis_service::heap_dup_str("gateway fixture"); }
    g_err_str
}

export raw "k_gwslow_layout" fn slow_layout(st: u64) -> InferenceLayout {
    let _ = st;
    var l = InferenceLayout {};
    l.input.rank = 1;
    l.input.elements = 3;
    l.input.dimensions[0] = 3;
    l.output.rank = 1;
    l.output.elements = 2;
    l.output.dimensions[0] = 2;
    l
}

export raw "k_gwslow_request" fn slow_request(st: u64, inp: u64, elems: u64, out_req: u64) -> i32 {
    let _ = st;
    if elems != 3 { return INF_INVALID_INPUT; }
    let r = ffi::alloc(120);
    let mu = ffi::mutex_new();
    ffi::store_f32(r + 64, ffi::load_f32(inp));
    ffi::store_f32(r + 68, ffi::load_f32(inp + 8));
    ffi::store_u64(r + 72, mu);
    ffi::store_u64(out_req, r);
    INF_OK
}

export raw "k_gwslow_task" fn slow_task(st: u64, req: u64) -> u64 {
    let _ = st;
    ffi::store_u32(req, cordis_service::FT_ABI_VERSION);
    ffi::store_u32(req + 4, cordis_service::FT_READY_SIZE);
    ffi::store_u64(req + 8, 8);
    ffi::store_u64(req + 16, req);
    ffi::store_u64(req + 24, c_fn_ptr(slow_poll));
    ffi::store_u64(req + 32, c_fn_ptr(slow_cancel));
    ffi::store_u64(req + 40, c_fn_ptr(slow_drain));
    ffi::store_u64(req + 48, c_fn_ptr(slow_finish));
    ffi::store_u64(req + 56, c_fn_ptr(slow_arm));
    req
}

export raw "k_gwslow_output" fn slow_output(st: u64, req: u64, out: u64, elems: u64) -> u32 {
    let _ = st;
    if ffi::load_i32(req + 112) == 0 || elems < 2 { return 0; }
    ffi::store_f32(out, ffi::load_f32(req + 64));
    ffi::store_f32(out + 4, ffi::load_f32(req + 68));
    2
}

export raw "k_gwslow_close" fn slow_close(st: u64, req: u64) {
    let _ = st;
    if req == 0 { return; }
    ffi::mutex_free(ffi::load_u64(req + 72));
    ffi::free(req);
}

export raw "k_cordis_inference_v1" fn entry() -> u64 {
    if g_api_ptr == 0 {
        let p = ffi::alloc(80);
        ffi::store_u32(p, 1);
        ffi::store_u32(p + 4, 80); // offsetof(k_cordis_inference_api, arena)
        ffi::store_u64(p + 8, c_fn_ptr(slow_start));
        ffi::store_u64(p + 16, c_fn_ptr(slow_stop));
        ffi::store_u64(p + 24, c_fn_ptr(slow_init_model));
        ffi::store_u64(p + 32, c_fn_ptr(slow_model_error));
        ffi::store_u64(p + 40, c_fn_ptr(slow_layout));
        ffi::store_u64(p + 48, c_fn_ptr(slow_request));
        ffi::store_u64(p + 56, c_fn_ptr(slow_task));
        ffi::store_u64(p + 64, c_fn_ptr(slow_output));
        ffi::store_u64(p + 72, c_fn_ptr(slow_close));
        g_api_ptr = p;
    }
    g_api_ptr
}
