// Pure-K ONNX Runtime CPU inference provider (`libk_cordis_onnx`)
// (replaces extensions/cordis/src/onnx_inference.cpp).

namespace onnx_inference;

import std;
import os;
import ffi;
import cordis_service from "../pkg";

const IDX_GetErrorMessage:                i64 = 0;
const IDX_ReleaseStatus:                  i64 = 1;
const IDX_CreateEnv:                      i64 = 2;
const IDX_ReleaseEnv:                     i64 = 3;
const IDX_DisableTelemetryEvents:         i64 = 4;
const IDX_CreateSessionOptions:           i64 = 5;
const IDX_ReleaseSessionOptions:          i64 = 6;
const IDX_SetSessionExecutionMode:        i64 = 7;
const IDX_SetIntraOpNumThreads:           i64 = 8;
const IDX_SetInterOpNumThreads:           i64 = 9;
const IDX_CreateSessionFromArray:         i64 = 10;
const IDX_ReleaseSession:                 i64 = 11;
const IDX_SessionGetInputCount:           i64 = 12;
const IDX_SessionGetOutputCount:          i64 = 13;
const IDX_SessionGetInputTypeInfo:        i64 = 14;
const IDX_SessionGetOutputTypeInfo:       i64 = 15;
const IDX_ReleaseTypeInfo:                i64 = 16;
const IDX_CastTypeInfoToTensorInfo:       i64 = 17;
const IDX_GetTensorElementType:           i64 = 18;
const IDX_GetDimensionsCount:             i64 = 19;
const IDX_GetDimensions:                  i64 = 20;
const IDX_GetAllocatorWithDefaultOptions: i64 = 21;
const IDX_SessionGetInputName:            i64 = 22;
const IDX_SessionGetOutputName:           i64 = 23;
const IDX_CreateCpuMemoryInfo:            i64 = 24;
const IDX_ReleaseMemoryInfo:              i64 = 25;
const IDX_CreateRunOptions:               i64 = 26;
const IDX_ReleaseRunOptions:              i64 = 27;
const IDX_RunOptionsSetTerminate:         i64 = 28;
const IDX_CreateTensorWithDataAsOrtValue: i64 = 29;
const IDX_ReleaseValue:                   i64 = 30;
const IDX_Run:                            i64 = 31;
const IDX_CreateAllocator:                i64 = 32;
const IDX_ReleaseAllocator:               i64 = 33;
const IDX_AllocatorGetStats:              i64 = 34;
const IDX_GetKeyValue:                    i64 = 35;
const IDX_ReleaseKeyValuePairs:           i64 = 36;

var g_ort_ver:       u32  = 0;
var g_ort_has_arena: bool = false;
var g_ort_off: u64[37] = [
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

fn ort_fn(api: u64, idx: i64) -> u64 {
    ffi::load_u64(api + g_ort_off[idx])
}

const INF_ABI:             u32 = 1;
const INF_MAX_RANK:        u32 = 8;
const INF_MAX_ELEMENTS:    u32 = 1048576;
const INF_MAX_MODEL_BYTES: u64 = 67108864;

const INF_OK:            i32 = 0;
const INF_INVALID_INPUT: i32 = 1;
const INF_BUSY:          i32 = 2;
const INF_FAILED:        i32 = 3;
const INF_CANCELLED:     i32 = 4;

const ORT_LOGGING_LEVEL_ERROR:             i32 = 3;
const ORT_SEQUENTIAL:                      i32 = 0;
const ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT: i32 = 1;
const ORT_ARENA_ALLOCATOR:                 i32 = 1;
const ORT_MEM_TYPE_DEFAULT:                i32 = 0;

struct TensorInfo {
    rank:       u32    = 0,
    elements:   u32    = 0,
    dimensions: i64[8] = [0, 0, 0, 0, 0, 0, 0, 0],
}

struct InferenceLayout {
    input:  TensorInfo = TensorInfo {},
    output: TensorInfo = TensorInfo {},
}

// ---- Indirect C-ABI callers into OrtApi vtable ------------------------------

extern ptr fn call_ort_get_api_base(fp: u64) -> u64;
extern ptr fn call_ort_get_api(fp: u64, ver: u32) -> u64;
extern ptr fn call_ort_get_err_msg(fp: u64, st: u64) -> u64;
extern ptr fn call_ort_release_1(fp: u64, obj: u64);
extern ptr fn call_ort_alloc_free(fp: u64, alloc: u64, ptr: u64);
extern ptr fn call_ort_create_env(fp: u64, lvl: i32, logid: u64, out: u64) -> u64;
extern ptr fn call_ort_status_1(fp: u64, a: u64) -> u64;
extern ptr fn call_ort_status_2(fp: u64, a: u64, b: u64) -> u64;
extern ptr fn call_ort_status_i32(fp: u64, a: u64, v: i32) -> u64;
extern ptr fn call_ort_create_session_arr(fp: u64, env: u64, data: u64, len: u64, opts: u64, out: u64) -> u64;
extern ptr fn call_ort_sess_type_info(fp: u64, sess: u64, idx: u64, out: u64) -> u64;
extern ptr fn call_ort_get_dims(fp: u64, shape: u64, dims: u64, rank: u64) -> u64;
extern ptr fn call_ort_sess_name(fp: u64, sess: u64, idx: u64, alloc: u64, out: u64) -> u64;
extern ptr fn call_ort_cpu_mem(fp: u64, alloc_type: i32, mem_type: i32, out: u64) -> u64;
extern ptr fn call_ort_create_alloc(fp: u64, sess: u64, mem: u64, out: u64) -> u64;
extern ptr fn call_ort_get_kv(fp: u64, kvp: u64, key: u64) -> u64;
extern ptr fn call_ort_create_tensor(fp: u64, mem: u64, data: u64, bytes: u64, dims: u64, rank: u64, elem_type: i32, out: u64) -> u64;
extern ptr fn call_ort_run(fp: u64, sess: u64, run_opts: u64, in_names: u64, ins: u64, in_len: u64, out_names: u64, out_len: u64, outs: u64) -> u64;

fn ort_check(api: u64, st: u64, err_out: u8[>..]&) -> bool {
    if st == 0 { return true; }
    let mp = call_ort_get_err_msg(ort_fn(api, IDX_GetErrorMessage), st);
    err_out.clear();
    if mp != 0 { let _ = ffi::cstr(mp, err_out); }
    call_ort_release_1(ort_fn(api, IDX_ReleaseStatus), st);
    false
}

// Model heap struct (224 bytes):
//   0: rt_handle (u64)
//   8: api (u64)
//  16: env (u64)
//  24: session (u64)
//  32: memory (u64)
//  40: input_name_cstr (u64)
//  48: output_name_cstr (u64)
//  56..199: layout (144B: input 72B + output 72B)
//    input:  56=rank(u32), 60=elems(u32), 64..127=dims[8](i64)
//    output: 128=rank(u32), 132=elems(u32), 136..199=dims[8](i64)
//
// Provider heap struct (24 bytes):
//   0: model (u64)
//   8: err_cstr (u64)
//  16: busy (i32)

fn model_destroy(m: u64) {
    if m == 0 { return; }
    let api = ffi::load_u64(m + 8);
    let mem = ffi::load_u64(m + 32);
    let sess = ffi::load_u64(m + 24);
    let env = ffi::load_u64(m + 16);
    if api != 0 {
        if mem != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseMemoryInfo), mem); }
        if sess != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseSession), sess); }
        if env != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseEnv), env); }
    }
    ffi::free(ffi::load_u64(m + 40));
    ffi::free(ffi::load_u64(m + 48));
    let rt = ffi::load_u64(m);
    if rt != 0 { ffi::dlclose(rt); }
    ffi::free(m);
}

fn read_tensor_info(api: u64, sess: u64, is_input: bool, dst_base: u64, err: u8[>..]&) -> bool {
    let slot = ffi::alloc(16);
    let fp = ort_fn(api, if is_input { IDX_SessionGetInputTypeInfo } else { IDX_SessionGetOutputTypeInfo });
    let st = call_ort_sess_type_info(fp, sess, 0, slot);
    let tinfo = ffi::load_u64(slot);
    if !ort_check(api, st, err) {
        if tinfo != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseTypeInfo), tinfo); }
        ffi::free(slot);
        return false;
    }
    ffi::store_u64(slot, 0);
    let st2 = call_ort_status_2(ort_fn(api, IDX_CastTypeInfoToTensorInfo), tinfo, slot);
    let shape = ffi::load_u64(slot);
    var ok = ort_check(api, st2, err);
    if ok && shape == 0 {
        err.clear(); err.append("the model input and output must be tensors");
        ok = false;
    }
    if ok {
        ffi::store_i32(slot, 0);
        let st3 = call_ort_status_2(ort_fn(api, IDX_GetTensorElementType), shape, slot);
        ok = ort_check(api, st3, err);
        if ok && ffi::load_i32(slot) != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT {
            err.clear(); err.append("the model input and output must be float32");
            ok = false;
        }
    }
    var rank: u64 = 0;
    if ok {
        ffi::store_u64(slot, 0);
        let st4 = call_ort_status_2(ort_fn(api, IDX_GetDimensionsCount), shape, slot);
        ok = ort_check(api, st4, err);
        rank = ffi::load_u64(slot);
        if ok && rank > INF_MAX_RANK {
            err.clear(); err.append("model tensor rank exceeds the ABI limit");
            ok = false;
        }
    }
    if ok {
        ffi::store_u32(dst_base, rank as! u32);
        var elems: u32 = 1;
        if rank > 0 {
            let st5 = call_ort_get_dims(ort_fn(api, IDX_GetDimensions), shape, dst_base + 8, rank);
            ok = ort_check(api, st5, err);
        }
        var d: u64 = 0;
        while ok && d < rank {
            let axis = ffi::load_i64(dst_base + 8 + d * 8);
            if axis <= 0 || axis > INF_MAX_ELEMENTS / elems {
                err.clear(); err.append("model shapes must be fixed, positive and within the tensor element limit");
                ok = false;
            } else {
                elems = elems * (axis as! u32);
            }
            d += 1;
        }
        if ok { ffi::store_u32(dst_base + 4, elems); }
    }
    call_ort_release_1(ort_fn(api, IDX_ReleaseTypeInfo), tinfo);
    ffi::free(slot);
    ok
}

fn read_io_name(api: u64, sess: u64, alloc: u64, is_input: bool, out_cstr: u64&, err: u8[>..]&) -> bool {
    out_cstr = 0;
    let slot = ffi::alloc(8);
    let fp = ort_fn(api, if is_input { IDX_SessionGetInputName } else { IDX_SessionGetOutputName });
    let st = call_ort_sess_name(fp, sess, 0, alloc, slot);
    let p = ffi::load_u64(slot);
    ffi::free(slot);
    if !ort_check(api, st, err) {
        if p != 0 { call_ort_alloc_free(ffi::load_u64(alloc + 16), alloc, p); }
        return false;
    }
    var tmp: u8[>..] = [];
    if p != 0 {
        let _ = ffi::cstr(p, tmp);
        call_ort_alloc_free(ffi::load_u64(alloc + 16), alloc, p);
    }
    out_cstr = cordis_service::heap_dup_str(tmp[..]);
    true
}

fn model_create(rt_path: const u8[:], data: u64, length: u64, out_model: u64&, err: u8[>..]&) -> bool {
    out_model = 0;
    err.clear();
    let rt = ffi::dlopen(rt_path);
    if rt == 0 {
        var why: u8[>..] = [];
        ffi::dlerror(why);
        err.append("cannot load ");
        err.append(rt_path);
        err.append(": ");
        err.append(if why.len > 0 { why[..] } else { "unknown error" });
        return false;
    }
    let base_fp = ffi::dlsym(rt, "OrtGetApiBase");
    if base_fp == 0 {
        ffi::dlclose(rt);
        err.append("the locked runtime has no OrtGetApiBase entry");
        return false;
    }
    let base = call_ort_get_api_base(base_fp);
    let api = if base != 0 { call_ort_get_api(ffi::load_u64(base), g_ort_ver) } else { 0 };
    if api == 0 {
        ffi::dlclose(rt);
        err.append("the locked ONNX Runtime does not support the compiled C API version");
        return false;
    }
    let m = ffi::alloc(208);
    if m == 0 {
        ffi::dlclose(rt);
        err.append("out of memory");
        return false;
    }
    ffi::store_u64(m, rt);
    ffi::store_u64(m + 8, api);

    let slot = ffi::alloc(16);
    let logid = cordis_service::heap_dup_str("k-cordis");
    var ok = ort_check(api, call_ort_create_env(ort_fn(api, IDX_CreateEnv), ORT_LOGGING_LEVEL_ERROR, logid, slot), err);
    ffi::free(logid);
    if ok { ffi::store_u64(m + 16, ffi::load_u64(slot)); }
    if ok { ok = ort_check(api, call_ort_status_1(ort_fn(api, IDX_DisableTelemetryEvents), ffi::load_u64(m + 16)), err); }

    var opts: u64 = 0;
    if ok {
        ffi::store_u64(slot, 0);
        ok = ort_check(api, call_ort_status_1(ort_fn(api, IDX_CreateSessionOptions), slot), err);
        opts = ffi::load_u64(slot);
    }
    if ok { ok = ort_check(api, call_ort_status_i32(ort_fn(api, IDX_SetSessionExecutionMode), opts, ORT_SEQUENTIAL), err); }
    if ok { ok = ort_check(api, call_ort_status_i32(ort_fn(api, IDX_SetIntraOpNumThreads), opts, 1), err); }
    if ok { ok = ort_check(api, call_ort_status_i32(ort_fn(api, IDX_SetInterOpNumThreads), opts, 1), err); }
    if ok {
        ffi::store_u64(slot, 0);
        ok = ort_check(api, call_ort_create_session_arr(ort_fn(api, IDX_CreateSessionFromArray),
                                                        ffi::load_u64(m + 16), data, length, opts, slot), err);
        if ok { ffi::store_u64(m + 24, ffi::load_u64(slot)); }
    }
    if opts != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseSessionOptions), opts); }

    if ok {
        ffi::store_u64(slot, 0);
        ffi::store_u64(slot + 8, 0);
        let sess = ffi::load_u64(m + 24);
        ok = ort_check(api, call_ort_status_2(ort_fn(api, IDX_SessionGetInputCount), sess, slot), err) &&
             ort_check(api, call_ort_status_2(ort_fn(api, IDX_SessionGetOutputCount), sess, slot + 8), err);
        if ok && (ffi::load_u64(slot) != 1 || ffi::load_u64(slot + 8) != 1) {
            err.clear(); err.append("the inference ABI requires exactly one input and one output");
            ok = false;
        }
    }
    if ok { ok = read_tensor_info(api, ffi::load_u64(m + 24), true, m + 56, err); }
    if ok { ok = read_tensor_info(api, ffi::load_u64(m + 24), false, m + 128, err); }

    var def_alloc: u64 = 0;
    if ok {
        ffi::store_u64(slot, 0);
        ok = ort_check(api, call_ort_status_1(ort_fn(api, IDX_GetAllocatorWithDefaultOptions), slot), err);
        def_alloc = ffi::load_u64(slot);
    }
    if ok {
        var in_nm:  u64 = 0;
        var out_nm: u64 = 0;
        ok = read_io_name(api, ffi::load_u64(m + 24), def_alloc, true, in_nm, err);
        ffi::store_u64(m + 40, in_nm);
        if ok {
            ok = read_io_name(api, ffi::load_u64(m + 24), def_alloc, false, out_nm, err);
            ffi::store_u64(m + 48, out_nm);
        }
    }
    if ok {
        ffi::store_u64(slot, 0);
        ok = ort_check(api, call_ort_cpu_mem(ort_fn(api, IDX_CreateCpuMemoryInfo),
                                             ORT_ARENA_ALLOCATOR, ORT_MEM_TYPE_DEFAULT, slot), err);
        if ok { ffi::store_u64(m + 32, ffi::load_u64(slot)); }
    }
    ffi::free(slot);
    if !ok {
        model_destroy(m);
        return false;
    }
    out_model = m;
    true
}

fn parse_u64_cstr(p: u64, out: u64&) -> bool {
    if p == 0 { return false; }
    var s: u8[>..] = [];
    let _ = ffi::cstr(p, s);
    if s.len == 0 { return false; }
    var v: u64 = 0;
    for i in 0..s.len {
        let c = s[i];
        if c < '0' || c > '9' { return false; }
        let d = (c - '0') as u64;
        if v > (18446744073709551615 - d) / 10 { return false; }
        v = v * 10 + d;
    }
    out = v;
    true
}

fn model_arena(m: u64, out_buf: u64) -> bool {
    if !g_ort_has_arena || m == 0 || out_buf == 0 { return false; }
    let api = ffi::load_u64(m + 8);
    let sess = ffi::load_u64(m + 24);
    let mem = ffi::load_u64(m + 32);
    let slot = ffi::alloc(16);
    var dummy: u8[>..] = [];
    var ok = ort_check(api, call_ort_create_alloc(ort_fn(api, IDX_CreateAllocator), sess, mem, slot), dummy);
    let alloc = ffi::load_u64(slot);
    var kvp: u64 = 0;
    if ok {
        ffi::store_u64(slot, 0);
        ok = ort_check(api, call_ort_status_2(ort_fn(api, IDX_AllocatorGetStats), alloc, slot), dummy);
        kvp = ffi::load_u64(slot);
    }
    var r_tot: u64 = 0;
    var r_in:  u64 = 0;
    var r_max: u64 = 0;
    if ok && kvp != 0 {
        let gkv = ort_fn(api, IDX_GetKeyValue);
        let k1 = cordis_service::heap_dup_str("TotalAllocated");
        let k2 = cordis_service::heap_dup_str("InUse");
        let k3 = cordis_service::heap_dup_str("MaxInUse");
        ok = parse_u64_cstr(call_ort_get_kv(gkv, kvp, k1), r_tot) &&
             parse_u64_cstr(call_ort_get_kv(gkv, kvp, k2), r_in) &&
             parse_u64_cstr(call_ort_get_kv(gkv, kvp, k3), r_max);
        ffi::free(k1);
        ffi::free(k2);
        ffi::free(k3);
    } else {
        ok = false;
    }
    if kvp != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseKeyValuePairs), kvp); }
    if alloc != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseAllocator), alloc); }
    ffi::free(slot);
    if ok {
        ffi::store_u64(out_buf, r_tot);
        ffi::store_u64(out_buf + 8, r_in);
        ffi::store_u64(out_buf + 16, r_max);
    }
    ok
}

fn model_run(m: u64, run_opts: u64, in_ptr: u64, out_ptr: u64) -> bool {
    let api = ffi::load_u64(m + 8);
    let sess = ffi::load_u64(m + 24);
    let mem = ffi::load_u64(m + 32);
    let in_rank = ffi::load_u32(m + 56) as u64;
    let in_elems = ffi::load_u32(m + 60) as u64;
    let out_rank = ffi::load_u32(m + 128) as u64;
    let out_elems = ffi::load_u32(m + 132) as u64;
    let ct_fp = ort_fn(api, IDX_CreateTensorWithDataAsOrtValue);
    let rv_fp = ort_fn(api, IDX_ReleaseValue);

    let box = ffi::alloc(48); // 0:in_val, 8:out_val, 16:res_val, 24:from_p, 32:to_p
    var dummy: u8[>..] = [];
    var ok = ort_check(api, call_ort_create_tensor(ct_fp, mem, in_ptr, in_elems * 4, m + 64, in_rank,
                                                   ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, box), dummy);
    if ok {
        ok = ort_check(api, call_ort_create_tensor(ct_fp, mem, out_ptr, out_elems * 4, m + 136, out_rank,
                                                   ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, box + 8), dummy);
    }
    let in_v = ffi::load_u64(box);
    let out_v = ffi::load_u64(box + 8);
    if ok {
        ffi::store_u64(box + 16, out_v);
        ffi::store_u64(box + 24, ffi::load_u64(m + 40));
        ffi::store_u64(box + 32, ffi::load_u64(m + 48));
        let st = call_ort_run(ort_fn(api, IDX_Run), sess, run_opts,
                              box + 24, box, 1, box + 32, 1, box + 16);
        let res_v = ffi::load_u64(box + 16);
        if res_v != 0 && res_v != out_v { call_ort_release_1(rv_fp, res_v); }
        ok = ort_check(api, st, dummy) && res_v == out_v;
    }
    if out_v != 0 { call_ort_release_1(rv_fp, out_v); }
    if in_v != 0 { call_ort_release_1(rv_fp, in_v); }
    ffi::free(box);
    ok
}

// Request heap struct (152 bytes):
//   0..63: k_foreign_task_ready
//  64:     provider (u64)
//  72:     model (u64)
//  80:     in_buf (u64)
//  88:     out_buf (u64)
//  96:     run_opts (u64)
// 104:     mutex (u64)
// 112:     worker (u64)
// 120:     waker_ctx (u64), 128: waker_sig (u64)
// 136:     flags (u32): b0=owner_open, b1=claimed, b2=task_live, b3=done, b4=cancelled, b5=published
// 140:     result (i32)

const RF_OWNER_OPEN: u32 = 1;
const RF_CLAIMED:    u32 = 2;
const RF_TASK_LIVE:  u32 = 4;
const RF_DONE:       u32 = 8;
const RF_CANCELLED:  u32 = 16;
const RF_PUBLISHED:  u32 = 32;

fn req_destroy(r: u64) {
    if r == 0 { return; }
    let prov = ffi::load_u64(r + 64);
    let m = ffi::load_u64(r + 72);
    let ro = ffi::load_u64(r + 96);
    if ro != 0 && m != 0 {
        let api = ffi::load_u64(m + 8);
        call_ort_release_1(ort_fn(api, IDX_ReleaseRunOptions), ro);
    }
    ffi::mutex_free(ffi::load_u64(r + 104));
    ffi::free(ffi::load_u64(r + 80));
    ffi::free(ffi::load_u64(r + 88));
    ffi::free(r);
    if prov != 0 { ffi::atomic_store_i64(prov + 16, 0); }
}

export raw "k_onnx_worker" fn onnx_worker(r: u64) {
    let ok = model_run(ffi::load_u64(r + 72), ffi::load_u64(r + 96), ffi::load_u64(r + 80), ffi::load_u64(r + 88));
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    ffi::store_i32(r + 140, if ok { INF_OK } else { INF_FAILED });
    ffi::store_u32(r + 136, ffi::load_u32(r + 136) | RF_DONE);
    cordis_service::wake_waker_at(r + 120, cordis_service::TASK_WAKE_READY);
    ffi::mutex_unlock(mu);
}

export raw "k_onnx_poll" fn onnx_poll(r: u64, dest: u64) -> i32 {
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    let fl = ffi::load_u32(r + 136);
    if (fl & (RF_CANCELLED | RF_DONE)) == 0 && ffi::load_u64(r + 112) == 0 {
        let th = ffi::thread_spawn_raw(c_fn_ptr(onnx_worker), r);
        if th != 0 { ffi::store_u64(r + 112, th); }
        else { ffi::store_u32(r + 136, fl | RF_DONE); }
    }
    let fl2 = ffi::load_u32(r + 136);
    if (fl2 & RF_DONE) == 0 && ffi::load_u64(r + 112) != 0 {
        ffi::mutex_unlock(mu);
        return cordis_service::TASK_POLL_PENDING;
    }
    let st = if (fl2 & RF_CANCELLED) != 0 { INF_CANCELLED } else { ffi::load_i32(r + 140) };
    let m = ffi::load_u64(r + 72);
    let written = if st == INF_OK { ffi::load_u32(m + 132) } else { 0 };
    if dest != 0 {
        ffi::store_i32(dest, st);
        ffi::store_u32(dest + 4, written);
    }
    ffi::mutex_unlock(mu);
    cordis_service::TASK_POLL_READY
}

fn onnx_cancel_impl(r: u64) {
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    let fl = ffi::load_u32(r + 136);
    if (fl & RF_CANCELLED) != 0 {
        ffi::mutex_unlock(mu);
        return;
    }
    ffi::store_u32(r + 136, fl | RF_CANCELLED);
    if ffi::load_u64(r + 112) != 0 && (fl & RF_DONE) == 0 {
        let api = ffi::load_u64(ffi::load_u64(r + 72) + 8);
        let st = call_ort_status_1(ort_fn(api, IDX_RunOptionsSetTerminate), ffi::load_u64(r + 96));
        if st != 0 { call_ort_release_1(ort_fn(api, IDX_ReleaseStatus), st); }
    }
    ffi::mutex_unlock(mu);
}

export raw "k_onnx_cancel" fn onnx_cancel(r: u64) { onnx_cancel_impl(r); }

export raw "k_onnx_drain" fn onnx_drain(r: u64) -> bool {
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    let ok = ffi::load_u64(r + 112) == 0 || (ffi::load_u32(r + 136) & RF_DONE) != 0;
    ffi::mutex_unlock(mu);
    ok
}

export raw "k_onnx_arm" fn onnx_arm(r: u64, waker: u64) -> bool {
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    if waker != 0 && ffi::load_u64(waker + 8) != 0 {
        ffi::store_u64(r + 120, ffi::load_u64(waker));
        ffi::store_u64(r + 128, ffi::load_u64(waker + 8));
    }
    let park = ffi::load_u64(r + 112) != 0 && (ffi::load_u32(r + 136) & RF_DONE) == 0;
    ffi::mutex_unlock(mu);
    park
}

export raw "k_onnx_finish" fn onnx_finish(r: u64, state: i32, started: bool) {
    let _ = started;
    let th = ffi::load_u64(r + 112);
    if th != 0 {
        ffi::thread_join_raw(th);
        ffi::store_u64(r + 112, 0);
    }
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    ffi::store_u64(r + 120, 0);
    ffi::store_u64(r + 128, 0);
    var fl = ffi::load_u32(r + 136) & (~RF_TASK_LIVE);
    if state == cordis_service::TASK_SUCCEEDED && ffi::load_i32(r + 140) == INF_OK && (fl & RF_CANCELLED) == 0 {
        fl = fl | RF_PUBLISHED;
    }
    ffi::store_u32(r + 136, fl);
    let should_destroy = (fl & RF_OWNER_OPEN) == 0;
    ffi::mutex_unlock(mu);
    if should_destroy { req_destroy(r); }
}

// ---- Provider C-ABI entrypoints ---------------------------------------------

var g_default_err: u64 = 0;
var g_api_ptr:     u64 = 0;

fn set_prov_err(prov: u64, msg: const u8[:]) {
    let old = ffi::load_u64(prov + 8);
    if old != 0 { ffi::free(old); }
    ffi::store_u64(prov + 8, if msg.len > 0 { cordis_service::heap_dup_str(msg) } else { 0 });
}

export raw "k_onnx_start" fn onnx_start(out_st: u64) -> i32 {
    let p = ffi::alloc(24);
    if out_st != 0 { ffi::store_u64(out_st, p); }
    if p != 0 { INF_OK } else { INF_FAILED }
}

export raw "k_onnx_stop" fn onnx_stop(st: u64) {
    if st == 0 { return; }
    model_destroy(ffi::load_u64(st));
    ffi::free(ffi::load_u64(st + 8));
    ffi::free(st);
}

export raw "k_onnx_init_model" fn onnx_init_model(st: u64, data: u64, length: u64, rt: u64) -> i32 {
    if st == 0 { return INF_FAILED; }
    var rt_path: u8[>..] = [];
    if rt != 0 { let _ = ffi::cstr(rt, rt_path); }
    if ffi::load_u64(st) != 0 || data == 0 || length == 0 || length > INF_MAX_MODEL_BYTES || rt_path.len == 0 {
        set_prov_err(st, "expected one bounded ONNX model and a locked ONNX Runtime library");
        return INF_INVALID_INPUT;
    }
    var m:   u64     = 0;
    var err: u8[>..] = [];
    if !model_create(rt_path[..], data, length, m, err) {
        set_prov_err(st, err[..]);
        return INF_FAILED;
    }
    ffi::store_u64(st, m);
    INF_OK
}

export raw "k_onnx_model_error" fn onnx_model_error(st: u64) -> u64 {
    if st != 0 {
        let p = ffi::load_u64(st + 8);
        if p != 0 { return p; }
    }
    if g_default_err == 0 { g_default_err = cordis_service::heap_dup_str("ONNX Runtime initialization failed"); }
    g_default_err
}

export raw "k_onnx_layout" fn onnx_layout(st: u64) -> InferenceLayout {
    var l = InferenceLayout {};
    if st == 0 { return l; }
    let m = ffi::load_u64(st);
    if m == 0 { return l; }
    l.input.rank = ffi::load_u32(m + 56);
    l.input.elements = ffi::load_u32(m + 60);
    for i in 0..8 { l.input.dimensions[i] = ffi::load_i64(m + 64 + ((i * 8) as u64)); }
    l.output.rank = ffi::load_u32(m + 128);
    l.output.elements = ffi::load_u32(m + 132);
    for i in 0..8 { l.output.dimensions[i] = ffi::load_i64(m + 136 + ((i * 8) as u64)); }
    l
}

export raw "k_onnx_request" fn onnx_request(st: u64, inp: u64, elems: u64, out_req: u64) -> i32 {
    if out_req != 0 { ffi::store_u64(out_req, 0); }
    if st == 0 || out_req == 0 { return INF_INVALID_INPUT; }
    let m = ffi::load_u64(st);
    if m == 0 || inp == 0 || elems != ffi::load_u32(m + 60) { return INF_INVALID_INPUT; }
    if !ffi::atomic_cas_i64(st + 16, 0, 1) { return INF_BUSY; }
    let api = ffi::load_u64(m + 8);
    let slot = ffi::alloc(8);
    var dummy: u8[>..] = [];
    let ro_ok = slot != 0 && ort_check(api, call_ort_status_1(ort_fn(api, IDX_CreateRunOptions), slot), dummy);
    let ro = if slot != 0 { ffi::load_u64(slot) } else { 0 };
    ffi::free(slot);
    if !ro_ok || ro == 0 {
        ffi::atomic_store_i64(st + 16, 0);
        return INF_FAILED;
    }
    let in_bytes = (ffi::load_u32(m + 60) as i64) * 4;
    let out_bytes = (ffi::load_u32(m + 132) as i64) * 4;
    let r = ffi::alloc(152);
    let in_b = ffi::alloc(in_bytes);
    let out_b = ffi::alloc(out_bytes);
    let mu = ffi::mutex_new();
    if r == 0 || in_b == 0 || out_b == 0 || mu == 0 {
        if mu != 0 { ffi::mutex_free(mu); }
        ffi::free(out_b); ffi::free(in_b); ffi::free(r);
        call_ort_release_1(ort_fn(api, IDX_ReleaseRunOptions), ro);
        ffi::atomic_store_i64(st + 16, 0);
        return INF_FAILED;
    }
    ffi::memcpy(in_b, inp, in_bytes);
    ffi::store_u64(r + 64, st);
    ffi::store_u64(r + 72, m);
    ffi::store_u64(r + 80, in_b);
    ffi::store_u64(r + 88, out_b);
    ffi::store_u64(r + 96, ro);
    ffi::store_u64(r + 104, mu);
    ffi::store_u32(r + 136, RF_OWNER_OPEN);
    ffi::store_i32(r + 140, INF_FAILED);
    ffi::store_u64(out_req, r);
    INF_OK
}

export raw "k_onnx_task" fn onnx_task(st: u64, r: u64) -> u64 {
    let _ = st;
    if r == 0 { return 0; }
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    let fl = ffi::load_u32(r + 136);
    if (fl & RF_CLAIMED) != 0 {
        ffi::mutex_unlock(mu);
        return 0;
    }
    ffi::store_u32(r + 136, fl | RF_CLAIMED | RF_TASK_LIVE);
    ffi::store_u32(r, cordis_service::FT_ABI_VERSION);
    ffi::store_u32(r + 4, cordis_service::FT_READY_SIZE);
    ffi::store_u64(r + 8, 8);
    ffi::store_u64(r + 16, r);
    ffi::store_u64(r + 24, c_fn_ptr(onnx_poll));
    ffi::store_u64(r + 32, c_fn_ptr(onnx_cancel));
    ffi::store_u64(r + 40, c_fn_ptr(onnx_drain));
    ffi::store_u64(r + 48, c_fn_ptr(onnx_finish));
    ffi::store_u64(r + 56, c_fn_ptr(onnx_arm));
    ffi::mutex_unlock(mu);
    r
}

export raw "k_onnx_output" fn onnx_output(st: u64, r: u64, out: u64, elems: u64) -> u32 {
    let _ = st;
    if r == 0 || out == 0 { return 0; }
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    let pub_ok = (ffi::load_u32(r + 136) & RF_PUBLISHED) != 0;
    ffi::mutex_unlock(mu);
    if !pub_ok { return 0; }
    let m = ffi::load_u64(r + 72);
    let n = ffi::load_u32(m + 132);
    if elems < n { return 0; }
    ffi::memcpy(out, ffi::load_u64(r + 88), (n as i64) * 4);
    n
}

export raw "k_onnx_close" fn onnx_close(st: u64, r: u64) {
    let _ = st;
    if r == 0 { return; }
    let mu = ffi::load_u64(r + 104);
    ffi::mutex_lock(mu);
    let fl = ffi::load_u32(r + 136) & (~RF_OWNER_OPEN);
    ffi::store_u32(r + 136, fl);
    let live = (fl & RF_TASK_LIVE) != 0;
    ffi::mutex_unlock(mu);
    if live { onnx_cancel_impl(r); }
    else { req_destroy(r); }
}

export raw "k_onnx_arena" fn onnx_arena(st: u64, out: u64) -> i32 {
    if st == 0 || out == 0 { return 0; }
    if model_arena(ffi::load_u64(st), out) { 1 } else { 0 }
}

fn entry_with_abi(ort_ver: u32, offs: const u64[:], has_arena: bool) -> u64 {
    if g_api_ptr == 0 {
        g_ort_ver = ort_ver;
        g_ort_has_arena = has_arena;
        for i in 0..37 {
            g_ort_off[i] = if i < offs.len { offs[i] } else { 0 };
        }
        let p = ffi::alloc(88);
        ffi::store_u32(p, INF_ABI);
        ffi::store_u32(p + 4, 88);
        ffi::store_u64(p + 8, c_fn_ptr(onnx_start));
        ffi::store_u64(p + 16, c_fn_ptr(onnx_stop));
        ffi::store_u64(p + 24, c_fn_ptr(onnx_init_model));
        ffi::store_u64(p + 32, c_fn_ptr(onnx_model_error));
        ffi::store_u64(p + 40, c_fn_ptr(onnx_layout));
        ffi::store_u64(p + 48, c_fn_ptr(onnx_request));
        ffi::store_u64(p + 56, c_fn_ptr(onnx_task));
        ffi::store_u64(p + 64, c_fn_ptr(onnx_output));
        ffi::store_u64(p + 72, c_fn_ptr(onnx_close));
        ffi::store_u64(p + 80, c_fn_ptr(onnx_arena));
        g_api_ptr = p;
    }
    g_api_ptr
}
