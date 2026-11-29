"""End-to-end tests for stdlib/tensor.k and DLPack v0.8 / v1.0 C ABI exchange:
1. Official DLPack v0.8 (DLManagedTensor) and v1.0 (DLManagedTensorVersioned)
   binary layout parity verified via C _Static_assert and Python ctypes.
2. Zero-copy K -> C -> K and C -> K -> C exchange (identical data pointers,
   transposed/sliced views, NULL-strides import, v1.0 READ_ONLY enforcement,
   non-CPU Metal device tensor preservation, exact single deleter invocation).
3. Async device completion event ownership (ABI v1 foreign task with a worker
   thread): keeps a K-exported tensor buffer alive until the simulated device
   completion event finishes, including on K request cancellation (tasks::timeout
   and task_scope.cancel) and unstarted cancellation.
4. Direct Python ctypes DLPack consumer reading K-exported shared-library
   DLManagedTensor / DLManagedTensorVersioned capsules and invoking deleter.
5. Multi-backend verification: JIT, native build, --standalone, and 32-bit WASI
   C emission.
"""
import ctypes
import os
import subprocess
import sys
from pathlib import Path

import toolchain as tc

LIB_SUFFIX = ".dll" if tc.IS_WINDOWS else ".dylib" if tc.IS_MACOS else ".so"
LIB_PREFIX = "" if tc.IS_WINDOWS else "lib"

DLPACK_PEER_C = r'''
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include "runtime_tasks.h"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#define DLP_EXPORT __declspec(dllexport)
#else
#include <pthread.h>
#include <unistd.h>
#define DLP_EXPORT
#endif

/* ---- Official DLPack v0.8 & v1.0 C ABI structures (dmlc/dlpack) ---- */
typedef enum {
    kDLCPU = 1,
    kDLCUDA = 2,
    kDLMetal = 8
} DLDeviceType;

typedef struct {
    int32_t device_type;
    int32_t device_id;
} DLDevice;

typedef enum {
    kDLInt = 0,
    kDLUInt = 1,
    kDLFloat = 2,
    kDLBfloat = 4,
    kDLBool = 6
} DLDataTypeCode;

typedef struct {
    uint8_t code;
    uint8_t bits;
    uint16_t lanes;
} DLDataType;

typedef struct {
    void *data;
    DLDevice device;
    int32_t ndim;
    DLDataType dtype;
    int64_t *shape;
    int64_t *strides;
    uint64_t byte_offset;
} DLTensor;

typedef struct DLManagedTensor {
    DLTensor dl_tensor;
    void *manager_ctx;
    void (*deleter)(struct DLManagedTensor *self);
} DLManagedTensor;

typedef struct {
    uint32_t major;
    uint32_t minor;
} DLPackVersion;

#define DLPACK_FLAG_BITMASK_READ_ONLY (1ULL << 0)

typedef struct DLManagedTensorVersioned {
    DLPackVersion version;
    void *manager_ctx;
    void (*deleter)(struct DLManagedTensorVersioned *self);
    uint64_t flags;
    DLTensor dl_tensor;
} DLManagedTensorVersioned;

/* Compile-time ABI checks on 64-bit hosts. */
typedef char chk_dev[sizeof(DLDevice) == 8 ? 1 : -1];
typedef char chk_dt[sizeof(DLDataType) == 4 ? 1 : -1];
typedef char chk_t64[(sizeof(void *) != 8 || sizeof(DLTensor) == 48) ? 1 : -1];
typedef char chk_v0_64[(sizeof(void *) != 8 || sizeof(DLManagedTensor) == 64) ? 1 : -1];
typedef char chk_v1_64[(sizeof(void *) != 8 || sizeof(DLManagedTensorVersioned) == 80) ? 1 : -1];
typedef char chk_v1_off_flags[(sizeof(void *) != 8 || offsetof(DLManagedTensorVersioned, flags) == 24) ? 1 : -1];
typedef char chk_v1_off_tensor[(sizeof(void *) != 8 || offsetof(DLManagedTensorVersioned, dl_tensor) == 32) ? 1 : -1];

/* ---- Accounting ---- */
static int32_t g_foreign_created = 0;
static int32_t g_foreign_deleted = 0;
static int32_t g_device_completed = 0;
static int32_t g_device_cancelled_completed = 0;
static int32_t g_device_freed_early = 0;
static int32_t g_device_uaf = 0;
static int32_t g_device_deleters = 0;

DLP_EXPORT void dlp_reset_stats(void) {
    g_foreign_created = 0;
    g_foreign_deleted = 0;
    g_device_completed = 0;
    g_device_cancelled_completed = 0;
    g_device_freed_early = 0;
    g_device_uaf = 0;
    g_device_deleters = 0;
}

DLP_EXPORT int32_t dlp_foreign_created(void) { return g_foreign_created; }
DLP_EXPORT int32_t dlp_foreign_deleted(void) { return g_foreign_deleted; }
DLP_EXPORT int32_t dlp_device_completed(void) { return g_device_completed; }
DLP_EXPORT int32_t dlp_device_cancelled_completed(void) { return g_device_cancelled_completed; }
DLP_EXPORT int32_t dlp_device_freed_early(void) { return g_device_freed_early; }
DLP_EXPORT int32_t dlp_device_uaf(void) { return g_device_uaf; }
DLP_EXPORT int32_t dlp_device_deleters(void) { return g_device_deleters; }

/* ---- Foreign DLPack v0.8 producer (CPU, optional NULL strides) ---- */
typedef struct {
    DLManagedTensor mt;
    int64_t shape[2];
    int64_t strides[2];
    float *buf;
} ForeignCpuV0;

static void foreign_cpu_v0_deleter(DLManagedTensor *self) {
    ForeignCpuV0 *ctx = (ForeignCpuV0 *)self->manager_ctx;
    if (!ctx) return;
    g_foreign_deleted++;
    free(ctx->buf);
    free(ctx);
}

DLP_EXPORT uint64_t dlp_make_foreign_v0(int32_t rows, int32_t cols, int32_t null_strides) {
    ForeignCpuV0 *ctx = (ForeignCpuV0 *)calloc(1, sizeof(*ctx));
    if (!ctx) return 0;
    size_t n = (size_t)rows * (size_t)cols;
    ctx->buf = (float *)calloc(n ? n : 1, sizeof(float));
    if (!ctx->buf) { free(ctx); return 0; }
    for (size_t i = 0; i < n; i++) ctx->buf[i] = (float)(i + 1) * 10.0f;
    ctx->shape[0] = rows;
    ctx->shape[1] = cols;
    ctx->strides[0] = cols;
    ctx->strides[1] = 1;
    ctx->mt.dl_tensor.data = ctx->buf;
    ctx->mt.dl_tensor.device.device_type = kDLCPU;
    ctx->mt.dl_tensor.device.device_id = 0;
    ctx->mt.dl_tensor.ndim = 2;
    ctx->mt.dl_tensor.dtype.code = kDLFloat;
    ctx->mt.dl_tensor.dtype.bits = 32;
    ctx->mt.dl_tensor.dtype.lanes = 1;
    ctx->mt.dl_tensor.shape = ctx->shape;
    ctx->mt.dl_tensor.strides = null_strides ? NULL : ctx->strides;
    ctx->mt.dl_tensor.byte_offset = 0;
    ctx->mt.manager_ctx = ctx;
    ctx->mt.deleter = foreign_cpu_v0_deleter;
    g_foreign_created++;
    return (uint64_t)(uintptr_t)&ctx->mt;
}

/* ---- Foreign DLPack v1.0 producer (simulated non-CPU Metal device) ---- */
typedef struct {
    DLManagedTensorVersioned mt;
    int64_t shape[2];
    int64_t strides[2];
} ForeignMetalV1;

static void foreign_metal_v1_deleter(DLManagedTensorVersioned *self) {
    ForeignMetalV1 *ctx = (ForeignMetalV1 *)self->manager_ctx;
    if (!ctx) return;
    g_foreign_deleted++;
    free(ctx);
}

DLP_EXPORT uint64_t dlp_make_metal_v1(int32_t device_id, int32_t rows, int32_t cols) {
    ForeignMetalV1 *ctx = (ForeignMetalV1 *)calloc(1, sizeof(*ctx));
    if (!ctx) return 0;
    ctx->shape[0] = rows;
    ctx->shape[1] = cols;
    ctx->strides[0] = cols;
    ctx->strides[1] = 1;
    ctx->mt.version.major = 1;
    ctx->mt.version.minor = 0;
    ctx->mt.manager_ctx = ctx;
    ctx->mt.deleter = foreign_metal_v1_deleter;
    ctx->mt.flags = 0;
    /* Non-dereferenceable sentinel GPU handle address. */
    ctx->mt.dl_tensor.data = (void *)(uintptr_t)0x00000000DEAD0040ULL;
    ctx->mt.dl_tensor.device.device_type = kDLMetal;
    ctx->mt.dl_tensor.device.device_id = device_id;
    ctx->mt.dl_tensor.ndim = 2;
    ctx->mt.dl_tensor.dtype.code = kDLFloat;
    ctx->mt.dl_tensor.dtype.bits = 16;
    ctx->mt.dl_tensor.dtype.lanes = 1;
    ctx->mt.dl_tensor.shape = ctx->shape;
    ctx->mt.dl_tensor.strides = ctx->strides;
    ctx->mt.dl_tensor.byte_offset = 64;
    g_foreign_created++;
    return (uint64_t)(uintptr_t)&ctx->mt;
}

/* ---- C consumer of K-exported DLPack v0.8 (in-place strided scale) ---- */
DLP_EXPORT uint64_t dlp_scale_v0_and_return(uint64_t ptr, float factor) {
    DLManagedTensor *mt = (DLManagedTensor *)(uintptr_t)ptr;
    if (!mt) return 0;
    DLTensor *t = &mt->dl_tensor;
    if (t->device.device_type != kDLCPU || t->ndim != 2 ||
        t->dtype.code != kDLFloat || t->dtype.bits != 32 || t->dtype.lanes != 1) {
        if (mt->deleter) mt->deleter(mt);
        return 0;
    }
    int64_t s0 = t->strides ? t->strides[0] : t->shape[1];
    int64_t s1 = t->strides ? t->strides[1] : 1;
    uint8_t *base = (uint8_t *)t->data + t->byte_offset;
    for (int64_t i = 0; i < t->shape[0]; i++) {
        for (int64_t j = 0; j < t->shape[1]; j++) {
            float *elem = (float *)(base + (size_t)((i * s0 + j * s1) * 4));
            *elem *= factor;
        }
    }
    /* Hand ownership straight back to K zero-copy! */
    return ptr;
}

/* ---- C consumer of K-exported DLPack v1.0 (verifies fields + calls deleter) ---- */
DLP_EXPORT int32_t dlp_verify_v1_cpu_and_delete(uint64_t ptr, uint64_t expected_data,
                                                int32_t exp_r, int32_t exp_c,
                                                int64_t exp_s0, int64_t exp_s1,
                                                uint64_t exp_off, uint64_t exp_flags,
                                                float *out_sum) {
    DLManagedTensorVersioned *mt = (DLManagedTensorVersioned *)(uintptr_t)ptr;
    if (!mt) return -1;
    int32_t ok = 1;
    if (mt->version.major != 1 || mt->version.minor != 0) ok = -2;
    if ((mt->flags & exp_flags) != exp_flags) ok = -3;
    DLTensor *t = &mt->dl_tensor;
    if ((uint64_t)(uintptr_t)t->data != expected_data) ok = -4;
    if (t->device.device_type != kDLCPU || t->ndim != 2) ok = -5;
    if (t->shape[0] != exp_r || t->shape[1] != exp_c) ok = -6;
    if (!t->strides || t->strides[0] != exp_s0 || t->strides[1] != exp_s1) ok = -7;
    if (t->byte_offset != exp_off) ok = -8;
    float sum = 0.0f;
    if (ok == 1) {
        uint8_t *base = (uint8_t *)t->data + t->byte_offset;
        for (int64_t i = 0; i < exp_r; i++) {
            for (int64_t j = 0; j < exp_c; j++) {
                float v;
                memcpy(&v, base + (size_t)((i * exp_s0 + j * exp_s1) * 4), sizeof(float));
                sum += v;
            }
        }
    }
    if (out_sum) *out_sum = sum;
    if (mt->deleter) mt->deleter(mt);
    return ok;
}

DLP_EXPORT int32_t dlp_verify_v1_metal_and_delete(uint64_t ptr, int32_t exp_dev_id,
                                                  int32_t exp_r, int32_t exp_c,
                                                  int64_t exp_s0, int64_t exp_s1) {
    DLManagedTensorVersioned *mt = (DLManagedTensorVersioned *)(uintptr_t)ptr;
    if (!mt) return -1;
    int32_t ok = 1;
    DLTensor *t = &mt->dl_tensor;
    if (mt->version.major != 1) ok = -2;
    if (t->device.device_type != kDLMetal || t->device.device_id != exp_dev_id) ok = -3;
    if ((uint64_t)(uintptr_t)t->data != 0x00000000DEAD0040ULL) ok = -4;
    if (t->byte_offset != 64 || t->ndim != 2) ok = -5;
    if (t->shape[0] != exp_r || t->shape[1] != exp_c) ok = -6;
    if (!t->strides || t->strides[0] != exp_s0 || t->strides[1] != exp_s1) ok = -7;
    if (mt->deleter) mt->deleter(mt);
    return ok;
}

/* ---- Simulated Asynchronous Device Kernel with Completion Event (ABI v1) ---- */
static void dlp_sleep_ms(int32_t ms) {
    if (ms <= 0) return;
#ifdef _WIN32
    Sleep((DWORD)ms);
#else
    usleep((useconds_t)ms * 1000u);
#endif
}

typedef struct {
    k_foreign_task_ready task;
    DLManagedTensor *dl;
    float scale;
    int32_t delay_ms;
    int launched;
    int device_done;
    int cancelled;
    int buffer_released;
    int ownership_returned;
    k_task_waker waker;
    int has_waker;
#ifdef _WIN32
    CRITICAL_SECTION mu;
    HANDLE thread;
#else
    pthread_mutex_t mu;
    pthread_t thread;
#endif
} DeviceScaleOp;

static void dlp_lock(DeviceScaleOp *op) {
#ifdef _WIN32
    EnterCriticalSection(&op->mu);
#else
    pthread_mutex_lock(&op->mu);
#endif
}

static void dlp_unlock(DeviceScaleOp *op) {
#ifdef _WIN32
    LeaveCriticalSection(&op->mu);
#else
    pthread_mutex_unlock(&op->mu);
#endif
}

#ifdef _WIN32
static DWORD WINAPI dlp_device_worker(LPVOID arg)
#else
static void *dlp_device_worker(void *arg)
#endif
{
    DeviceScaleOp *op = (DeviceScaleOp *)arg;
    /* Simulate multi-phase asynchronous device execution accessing the tensor
       buffer throughout its flight, even if the K caller cancels mid-flight! */
    int32_t step = op->delay_ms / 4;
    if (step < 1) step = 1;
    for (int phase = 0; phase < 4; phase++) {
        dlp_sleep_ms(step);
        dlp_lock(op);
        if (op->buffer_released) {
            g_device_uaf++;
            dlp_unlock(op);
            break;
        }
        DLTensor *t = &op->dl->dl_tensor;
        if (phase == 3 && t->device.device_type == kDLCPU &&
            t->dtype.code == kDLFloat && t->dtype.bits == 32 && t->ndim == 1) {
            int64_t st = t->strides ? t->strides[0] : 1;
            uint8_t *base = (uint8_t *)t->data + t->byte_offset;
            for (int64_t i = 0; i < t->shape[0]; i++) {
                float *p = (float *)(base + (size_t)(i * st * 4));
                *p *= op->scale;
            }
        }
        dlp_unlock(op);
    }

    dlp_lock(op);
    op->device_done = 1;
    g_device_completed++;
    if (op->cancelled) g_device_cancelled_completed++;
    k_task_waker w = op->waker;
    int wake = op->has_waker;
    op->has_waker = 0;
    dlp_unlock(op);

    if (wake) k_task_wake(w);
#ifdef _WIN32
    return 0;
#else
    return NULL;
#endif
}

static k_task_poll dlp_dev_poll(void *frame, void *result) {
    DeviceScaleOp *op = (DeviceScaleOp *)frame;
    dlp_lock(op);
    if (!op->launched) {
        op->launched = 1;
        dlp_unlock(op);
#ifdef _WIN32
        op->thread = CreateThread(NULL, 0, dlp_device_worker, op, 0, NULL);
#else
        pthread_create(&op->thread, NULL, dlp_device_worker, op);
#endif
        return K_TASK_POLL_PENDING;
    }
    int done = op->device_done;
    if (done) {
        uint64_t ptr = (uint64_t)(uintptr_t)op->dl;
        op->ownership_returned = 1;
        memcpy(result, &ptr, sizeof(uint64_t));
    }
    dlp_unlock(op);
    return done ? K_TASK_POLL_READY : K_TASK_POLL_PENDING;
}

static bool dlp_dev_arm(void *frame, const k_task_waker *waker) {
    DeviceScaleOp *op = (DeviceScaleOp *)frame;
    dlp_lock(op);
    if (op->device_done) {
        dlp_unlock(op);
        return false;
    }
    if (waker && waker->signal) {
        op->waker = *waker;
        op->has_waker = 1;
    }
    dlp_unlock(op);
    return true;
}

static void dlp_dev_cancel(void *frame) {
    DeviceScaleOp *op = (DeviceScaleOp *)frame;
    dlp_lock(op);
    op->cancelled = 1;
    dlp_unlock(op);
}

static bool dlp_dev_drain(void *frame) {
    DeviceScaleOp *op = (DeviceScaleOp *)frame;
    dlp_lock(op);
    /* CRITICAL M3 INVARIANT: Keep the tensor buffer alive until the device
       completion event fires! Do not report drained while device_done == 0. */
    bool done = !op->launched || op->device_done != 0;
    dlp_unlock(op);
    return done;
}

static void dlp_dev_finish(void *frame, k_task_state terminal, bool started) {
    (void)started;
    DeviceScaleOp *op = (DeviceScaleOp *)frame;
    if (op->launched) {
#ifdef _WIN32
        WaitForSingleObject(op->thread, INFINITE);
        CloseHandle(op->thread);
#else
        pthread_join(op->thread, NULL);
#endif
    }
    dlp_lock(op);
    if (op->launched && !op->device_done) g_device_freed_early++;
    int release_now = (terminal != K_TASK_SUCCEEDED || !op->ownership_returned);
    if (release_now && op->dl) {
        op->buffer_released = 1;
    }
    dlp_unlock(op);

    if (release_now && op->dl) {
        if (op->dl->deleter) {
            op->dl->deleter(op->dl);
            g_device_deleters++;
        }
        op->dl = NULL;
    }
#ifdef _WIN32
    DeleteCriticalSection(&op->mu);
#else
    pthread_mutex_destroy(&op->mu);
#endif
    free(op);
}

DLP_EXPORT uint64_t dlp_device_scale_open(uint64_t dl_v0_ptr, float scale, int32_t delay_ms) {
    DeviceScaleOp *op = (DeviceScaleOp *)calloc(1, sizeof(*op));
    if (!op) return 0;
    op->dl = (DLManagedTensor *)(uintptr_t)dl_v0_ptr;
    op->scale = scale;
    op->delay_ms = delay_ms;
#ifdef _WIN32
    InitializeCriticalSection(&op->mu);
#else
    pthread_mutex_init(&op->mu, NULL);
#endif
    op->task.base.abi_version = K_FOREIGN_TASK_ABI_VERSION;
    op->task.base.struct_size = (uint32_t)sizeof(k_foreign_task_ready);
    op->task.base.result_size = sizeof(uint64_t);
    op->task.base.frame = op;
    op->task.base.poll = dlp_dev_poll;
    op->task.base.request_cancel = dlp_dev_cancel;
    op->task.base.drain = dlp_dev_drain;
    op->task.base.finish = dlp_dev_finish;
    op->task.arm = dlp_dev_arm;
    return (uint64_t)(uintptr_t)&op->task.base;
}

DLP_EXPORT void dlp_device_scale_discard(uint64_t token) {
    if (!token) return;
    const k_foreign_task *t = k_foreign_task_get(token);
    if (t && t->finish) t->finish(t->frame, K_TASK_CANCELLED, false);
}
'''

DLPACK_E2E_K = r'''
import tensor;
import tasks;

struct DeviceScaleTask { token: u64 }

extern "lib/dlpack_peer" {
    fn reset_stats() = "dlp_reset_stats";
    fn foreign_created() -> i32 = "dlp_foreign_created";
    fn foreign_deleted() -> i32 = "dlp_foreign_deleted";
    fn device_completed() -> i32 = "dlp_device_completed";
    fn device_cancelled_completed() -> i32 = "dlp_device_cancelled_completed";
    fn device_freed_early() -> i32 = "dlp_device_freed_early";
    fn device_uaf() -> i32 = "dlp_device_uaf";
    fn device_deleters() -> i32 = "dlp_device_deleters";

    fn make_foreign_v0(rows: i32, cols: i32, null_strides: i32) -> u64 = "dlp_make_foreign_v0";
    fn make_metal_v1(device_id: i32, rows: i32, cols: i32) -> u64 = "dlp_make_metal_v1";
    fn scale_v0_and_return(ptr: u64, factor: f32) -> u64 = "dlp_scale_v0_and_return";
    fn verify_v1_cpu_and_delete(ptr: u64, expected_data: u64, exp_r: i32, exp_c: i32,
                                exp_s0: i64, exp_s1: i64, exp_off: u64, exp_flags: u64,
                                out_sum: f32&) -> i32 = "dlp_verify_v1_cpu_and_delete";
    fn verify_v1_metal_and_delete(ptr: u64, exp_dev_id: i32, exp_r: i32, exp_c: i32,
                                  exp_s0: i64, exp_s1: i64) -> i32 = "dlp_verify_v1_metal_and_delete";

    fn device_scale_open(dl_v0_ptr: u64, scale: f32, delay_ms: i32) -> own DeviceScaleTask = "dlp_device_scale_open";
    fn device_scale_discard(task: own DeviceScaleTask) = "dlp_device_scale_discard";
}

fn device_scale_raw(t: own tensor::ManagedTensor, scale: f32, delay_ms: i32) -> task<u64> {
    let dl_in = tensor::into_dlpack_v0(t);
    return native_task<u64>(device_scale_open(dl_in, scale, delay_ms));
}

async fn run_device_scale(op: task<u64>) -> own tensor::ManagedTensor {
    let dl_out = await op;
    return tensor::from_dlpack_v0(dl_out);
}

async fn run_device_scale_sum(op: task<u64>) -> f32 {
    let res = await run_device_scale(op);
    defer tensor::release(res);
    let v = tensor::view(res);
    var acc: f32 = 0.0;
    for i in v.shape[0] {
        let x, ok = tensor::get_f32(res, v, [i]);
        if ok { acc += x; }
    }
    return acc;
}

async fn run_all() {
    reset_stats();

    // 1. K -> C -> K zero-copy transposed v0.8 roundtrip.
    let k1 = tensor::from_f32([2, 3], [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]);
    let v1 = tensor::view(k1);
    let ptr1 = v1.data_ptr;
    let tv1, tok1 = tensor::transpose(v1, 0, 1);
    assert(tok1);
    let dl_back = scale_v0_and_return(tensor::into_dlpack_v0(k1, tv1), 2.5);
    let k1_back = tensor::from_dlpack_v0(dl_back);
    let v1_back = tensor::view(k1_back);
    let e21, ok21 = tensor::get_f32(k1_back, v1_back, [2, 1]);
    print("kck ", v1_back.data_ptr == ptr1, " ", ok21, " ", e21);
    tensor::release(k1_back);

    // 2. C (NULL strides) -> K -> sliced + READ_ONLY v1.0 -> C (chained deleter).
    let fptr = make_foreign_v0(2, 4, 1);
    let ft = tensor::from_dlpack_v0(fptr);
    let fv = tensor::view(ft);
    let fdata = fv.data_ptr;
    // Slice columns [1..4:2] -> columns 1 and 3: values (20, 40) and (60, 80).
    let fsv, fsok = tensor::slice_axis(fv, 1, 1, 4, 2);
    assert(fsok);
    // Mutate [0, 0] of slice (col 1 of row 0) from 20.0 -> 25.0 before read-only export.
    assert(tensor::set_f32(ft, fsv, [0, 0], 25.0));
    let dl1 = tensor::into_dlpack_v1(ft, fsv, true);
    var sum1: f32 = 0.0;
    let v1_rc = verify_v1_cpu_and_delete(dl1, fdata, 2, 2, 4, 2, 4, tensor::FLAG_READ_ONLY, sum1);
    print("ckc_v1 ", v1_rc, " ", sum1, " ", foreign_created(), " ", foreign_deleted());

    // 3. Foreign non-CPU Metal device v1.0 tensor: host reads/writes refused,
    //    metadata transposed and re-exported zero-copy, deleter invoked once.
    let mptr = make_metal_v1(3, 4, 5);
    let mt = tensor::from_dlpack_v1(mptr);
    let mv = tensor::view(mt);
    var scratch: u8[4] = [0, 0, 0, 0];
    let host_r = tensor::read_bytes(mt, 64, scratch);
    let host_w = tensor::write_bytes(mt, 64, scratch);
    let mtv, mtok = tensor::transpose(mv, 0, 1);
    assert(mtok);
    let md_out = tensor::into_dlpack_v1(mt, mtv, false);
    let m_rc = verify_v1_metal_and_delete(md_out, 3, 5, 4, 1, 5);
    print("metal ", mv.device.kind, " ", mv.device.id, " ", host_r, " ", host_w, " ", m_rc, " ", foreign_created(), " ", foreign_deleted());

    // 4. Async device kernel: normal completion returns same zero-copy buffer.
    let d1 = tensor::from_f32([4], [1.0, 2.0, 3.0, 4.0]);
    let d1_ptr = tensor::view(d1).data_ptr;
    let d1_out = await run_device_scale(device_scale_raw(d1, 10.0, 20));
    let d1_v = tensor::view(d1_out);
    let d1_e3, d1_ok = tensor::get_f32(d1_out, d1_v, [3]);
    print("dev_ok ", d1_v.data_ptr == d1_ptr, " ", d1_ok, " ", d1_e3, " ", device_completed(), " ", device_uaf(), " ", device_freed_early());
    tensor::release(d1_out);

    // 5. Async device kernel CANCELLED mid-flight via tasks::timeout!
    //    Buffer MUST stay alive until the simulated device completion event fires,
    //    and ONLY THEN invoke the DLPack deleter (zero UAF, zero early free).
    let d2 = tensor::from_f32([4], [2.0, 4.0, 6.0, 8.0]);
    let _, done2 = await tasks::timeout(run_device_scale_sum(device_scale_raw(d2, 3.0, 80)), 15);
    let timed_out = !done2;
    print("dev_timeout ", timed_out, " ", device_completed(), " ", device_cancelled_completed(),
          " ", device_freed_early(), " ", device_uaf(), " ", device_deleters());

    // 6. Async device kernel CANCELLED via explicit task_scope.cancel(0) mid-flight!
    let d3 = tensor::from_f32([4], [5.0, 6.0, 7.0, 8.0]);
    task_scope(run_device_scale_sum(device_scale_raw(d3, 2.0, 60))) { scope =>
        assert(scope.step());
        scope.cancel(0);
    }
    print("dev_scope_cancel ", device_completed(), " ", device_cancelled_completed(),
          " ", device_freed_early(), " ", device_uaf(), " ", device_deleters());

    // 7. Unstarted device task cancelled via erased task<f32>.cancel() releases
    //    the exported DLPack buffer cleanly with zero leak.
    let d4 = tensor::from_f32([4], [1.0, 1.0, 1.0, 1.0]);
    let unstarted: task<f32> = run_device_scale_sum(device_scale_raw(d4, 5.0, 40));
    unstarted.cancel();
    print("dev_unstarted ", device_completed(), " ", device_freed_early(), " ", device_uaf(), " ", device_deleters());
}

fn main() {
    run_all().join();
}
'''

EXPECTED_E2E = [
    "kck true true 15.0",
    "ckc_v1 1 205.0 1 1",
    "metal 8 3 false false 1 2 2",
    "dev_ok true true 40.0 1 0 0",
    "dev_timeout true 2 1 0 0 1",
    "dev_scope_cancel 3 2 0 0 2",
    "dev_unstarted 3 0 0 3",
]

PYTHON_EXPORT_K = r'''
import tensor;

export fn dl_export_v0_transposed() -> u64 {
    let t = tensor::from_f32([2, 3], [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]);
    let v = tensor::view(t);
    let tv, ok = tensor::transpose(v, 0, 1);
    assert(ok);
    return tensor::into_dlpack_v0(t, tv);
}

export fn dl_export_v1_sliced_ro() -> u64 {
    let t = tensor::from_f32([2, 4], [10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0]);
    let v = tensor::view(t);
    let sv, ok = tensor::slice_axis(v, 1, 1, 4, 2);
    assert(ok);
    return tensor::into_dlpack_v1(t, sv, true);
}
'''

WASI_CHECK_K = r'''
import tensor;

fn main() {
    let t = tensor::from_i32([2, 2], [1, 2, 3, 4]);
    defer tensor::release(t);
    let v = tensor::view(t);
    let tv, ok = tensor::transpose(v, 0, 1);
    let x, xok = tensor::get_i32(t, tv, [1, 0]);
    print(ok, " ", xok, " ", x);
}
'''


def _verify_python_ctypes_dlpack(shared_lib: Path):
    """Load the K-compiled shared library directly from Python via ctypes and
    validate DLManagedTensor (v0.8) and DLManagedTensorVersioned (v1.0)
    binary layouts, values, and deleter invocation."""
    class DLDevice(ctypes.Structure):
        _fields_ = [("device_type", ctypes.c_int32), ("device_id", ctypes.c_int32)]

    class DLDataType(ctypes.Structure):
        _fields_ = [("code", ctypes.c_uint8), ("bits", ctypes.c_uint8), ("lanes", ctypes.c_uint16)]

    class DLTensor(ctypes.Structure):
        _fields_ = [
            ("data", ctypes.c_void_p),
            ("device", DLDevice),
            ("ndim", ctypes.c_int32),
            ("dtype", DLDataType),
            ("shape", ctypes.POINTER(ctypes.c_int64)),
            ("strides", ctypes.POINTER(ctypes.c_int64)),
            ("byte_offset", ctypes.c_uint64),
        ]

    class DLManagedTensor(ctypes.Structure):
        pass

    DELETER_V0 = ctypes.CFUNCTYPE(None, ctypes.POINTER(DLManagedTensor))
    DLManagedTensor._fields_ = [
        ("dl_tensor", DLTensor),
        ("manager_ctx", ctypes.c_void_p),
        ("deleter", DELETER_V0),
    ]

    class DLPackVersion(ctypes.Structure):
        _fields_ = [("major", ctypes.c_uint32), ("minor", ctypes.c_uint32)]

    class DLManagedTensorVersioned(ctypes.Structure):
        pass

    DELETER_V1 = ctypes.CFUNCTYPE(None, ctypes.POINTER(DLManagedTensorVersioned))
    DLManagedTensorVersioned._fields_ = [
        ("version", DLPackVersion),
        ("manager_ctx", ctypes.c_void_p),
        ("deleter", DELETER_V1),
        ("flags", ctypes.c_uint64),
        ("dl_tensor", DLTensor),
    ]

    if ctypes.sizeof(ctypes.c_void_p) == 8:
        assert ctypes.sizeof(DLTensor) == 48, f"DLTensor size {ctypes.sizeof(DLTensor)}"
        assert ctypes.sizeof(DLManagedTensor) == 64, f"DLManagedTensor size {ctypes.sizeof(DLManagedTensor)}"
        assert ctypes.sizeof(DLManagedTensorVersioned) == 80, f"DLManagedTensorVersioned size {ctypes.sizeof(DLManagedTensorVersioned)}"

    lib = ctypes.CDLL(str(shared_lib))
    lib.k_init.argtypes = [ctypes.c_int, ctypes.c_void_p]
    lib.k_init.restype = None
    lib.k_init(0, None)
    lib.dl_export_v0_transposed.argtypes = []
    lib.dl_export_v0_transposed.restype = ctypes.c_uint64
    lib.dl_export_v1_sliced_ro.argtypes = []
    lib.dl_export_v1_sliced_ro.restype = ctypes.c_uint64

    # 1. Inspect v0.8 transposed (3, 2) with strides (1, 3).
    ptr0 = lib.dl_export_v0_transposed()
    if not ptr0:
        raise RuntimeError("Python ctypes: dl_export_v0_transposed returned NULL")
    mt0_ptr = ctypes.cast(ctypes.c_void_p(ptr0), ctypes.POINTER(DLManagedTensor))
    mt0 = mt0_ptr.contents
    t0 = mt0.dl_tensor
    if t0.device.device_type != 1 or t0.device.device_id != 0:
        raise RuntimeError(f"v0 device mismatch: ({t0.device.device_type}, {t0.device.device_id})")
    if t0.ndim != 2 or (t0.shape[0], t0.shape[1]) != (3, 2):
        raise RuntimeError(f"v0 shape mismatch: ndim={t0.ndim} shape=({t0.shape[0]}, {t0.shape[1]})")
    if (t0.strides[0], t0.strides[1]) != (1, 3):
        raise RuntimeError(f"v0 strides mismatch: ({t0.strides[0]}, {t0.strides[1]})")
    if (t0.dtype.code, t0.dtype.bits, t0.dtype.lanes) != (2, 32, 1):
        raise RuntimeError(f"v0 dtype mismatch: ({t0.dtype.code}, {t0.dtype.bits}, {t0.dtype.lanes})")
    if t0.data % 64 != 0:
        raise RuntimeError(f"v0 data pointer not 64-byte aligned: {hex(t0.data)}")
    vals0 = []
    for i in range(3):
        for j in range(2):
            addr = t0.data + t0.byte_offset + (i * t0.strides[0] + j * t0.strides[1]) * 4
            vals0.append(ctypes.c_float.from_address(addr).value)
    if vals0 != [1.0, 4.0, 2.0, 5.0, 3.0, 6.0]:
        raise RuntimeError(f"v0 transposed values mismatch: {vals0}")
    mt0.deleter(mt0_ptr)

    # 2. Inspect v1.0 sliced (2, 2) with strides (4, 2), byte_offset 4, READ_ONLY flag.
    ptr1 = lib.dl_export_v1_sliced_ro()
    if not ptr1:
        raise RuntimeError("Python ctypes: dl_export_v1_sliced_ro returned NULL")
    mt1_ptr = ctypes.cast(ctypes.c_void_p(ptr1), ctypes.POINTER(DLManagedTensorVersioned))
    mt1 = mt1_ptr.contents
    if (mt1.version.major, mt1.version.minor) != (1, 0):
        raise RuntimeError(f"v1 version mismatch: ({mt1.version.major}, {mt1.version.minor})")
    if (mt1.flags & 1) != 1:
        raise RuntimeError(f"v1 READ_ONLY flag missing: {mt1.flags}")
    t1 = mt1.dl_tensor
    if t1.ndim != 2 or (t1.shape[0], t1.shape[1]) != (2, 2):
        raise RuntimeError(f"v1 shape mismatch: ({t1.shape[0]}, {t1.shape[1]})")
    if (t1.strides[0], t1.strides[1]) != (4, 2) or t1.byte_offset != 4:
        raise RuntimeError(f"v1 strides/offset mismatch: ({t1.strides[0]}, {t1.strides[1]}), off={t1.byte_offset}")
    vals1 = []
    for i in range(2):
        for j in range(2):
            addr = t1.data + t1.byte_offset + (i * t1.strides[0] + j * t1.strides[1]) * 4
            vals1.append(ctypes.c_float.from_address(addr).value)
    if vals1 != [20.0, 40.0, 60.0, 80.0]:
        raise RuntimeError(f"v1 sliced values mismatch: {vals1}")
    mt1.deleter(mt1_ptr)

    lib.k_exit.argtypes = []
    lib.k_exit.restype = None
    lib.k_exit()


def check_tensor_dlpack(exe, cc, base, *, jit=True, extra=()):
    """Run all DLPack C ABI, async device completion, Python ctypes, and WASI checks."""
    base = (Path(base) / "tensor-dlpack").resolve()
    libdir = base / "lib"
    libdir.mkdir(parents=True, exist_ok=True)
    if not cc:
        return

    def run(argv, cwd=base):
        r = subprocess.run([str(a) for a in argv], cwd=cwd, capture_output=True,
                           text=True, errors="replace", timeout=120)
        if tc.sanitizer_failure(r.stderr):
            raise RuntimeError(r.stdout + r.stderr)
        return r.returncode, r.stdout, r.stderr

    # 1. Build the C DLPack v0.8 / v1.0 & async device completion peer dylib.
    peer_c = base / "dlpack_peer.c"
    tc.write_text(peer_c, DLPACK_PEER_C)
    peer_lib = libdir / (LIB_PREFIX + "dlpack_peer" + LIB_SUFFIX)
    link_extra = list(extra)
    if not tc.IS_WINDOWS and not tc.IS_MACOS:
        link_extra.append("-lpthread")
    ok, log = cc.compile_shared(peer_c, peer_lib, opt=1, extra=link_extra,
                                includes=[tc.REPO_ROOT / "src" / "runtime"])
    if not ok:
        raise RuntimeError(f"building dlpack_peer:\n{log}")

    # 2. Run the full K <-> C DLPack & async device completion E2E program across
    #    JIT, native build, and --standalone.
    e2e_k = base / "dlpack_e2e.k"
    tc.write_text(e2e_k, DLPACK_E2E_K)

    if jit and not extra:
        code, out, err = run([exe, "run", e2e_k])
        if code != 0 or out.splitlines() != EXPECTED_E2E:
            raise RuntimeError(f"dlpack_e2e.k (jit) exit {code}:\nexpected: {EXPECTED_E2E}\ngot: {out.splitlines()}\nstderr:\n{err}")

    native_bin = base / ("dlpack_e2e_native" + tc.EXE_SUFFIX)
    code, out, err = run([exe, "build", "--cc", cc.cc, "-o", native_bin, e2e_k])
    if code != 0:
        raise RuntimeError(f"dlpack_e2e.k (build) exit {code}:\n{out}{err}")
    code, out, err = run([native_bin])
    if code != 0 or out.splitlines() != EXPECTED_E2E:
        raise RuntimeError(f"dlpack_e2e.k (native) exit {code}:\nexpected: {EXPECTED_E2E}\ngot: {out.splitlines()}\nstderr:\n{err}")

    standalone_bin = base / ("dlpack_e2e_standalone" + tc.EXE_SUFFIX)
    code, out, err = run([exe, "build", "--standalone", "--cc", cc.cc, "-o", standalone_bin, e2e_k])
    if code != 0:
        raise RuntimeError(f"dlpack_e2e.k (standalone build) exit {code}:\n{out}{err}")
    code, out, err = run([standalone_bin])
    if code != 0 or out.splitlines() != EXPECTED_E2E:
        raise RuntimeError(f"dlpack_e2e.k (standalone) exit {code}:\nexpected: {EXPECTED_E2E}\ngot: {out.splitlines()}\nstderr:\n{err}")

    # 3. Build a K shared library exporting DLPack v0.8 / v1.0 capsules and
    #    verify binary layout + zero-copy values + deleter directly from Python ctypes.
    if not extra:
        py_k = base / "dlpack_py_export.k"
        tc.write_text(py_k, PYTHON_EXPORT_K)
        py_lib = base / (LIB_PREFIX + "dlpack_py_export" + LIB_SUFFIX)
        code, out, err = run([exe, "build", "--shared", "--cc", cc.cc, "-o", py_lib, py_k])
        if code != 0:
            raise RuntimeError(f"dlpack_py_export.k (--shared) exit {code}:\n{out}{err}")
        _verify_python_ctypes_dlpack(py_lib)

    # 4. Verify 32-bit WASI C emission for stdlib/tensor.k.
    wasi_k = base / "dlpack_wasi.k"
    wasi_c = base / "dlpack_wasi.c"
    tc.write_text(wasi_k, WASI_CHECK_K)
    code, out, err = run([exe, "--target", "wasm32-wasip1", "-o", wasi_c, wasi_k])
    if code != 0 or not wasi_c.exists():
        raise RuntimeError(f"dlpack_wasi.k (wasm32-wasip1 emit) exit {code}:\n{out}{err}")
    c_text = wasi_c.read_text(encoding="utf-8")
    if "k_dlpack_alloc_cpu" not in c_text or "k_dlpack_release" not in c_text:
        raise RuntimeError("dlpack_wasi.c missing expected k_dlpack_* calls")


if __name__ == "__main__":
    exe = Path(sys.argv[1]).resolve()
    ccs = tc.find_ccs()
    if not ccs:
        raise RuntimeError("no native C compiler found")
    cc = next(iter(ccs.values()))
    out_dir = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else Path("build/gen/manual").resolve()
    check_tensor_dlpack(exe, cc, out_dir, jit=True)
    print("OK: tensor & DLPack v0.8/v1.0 C ABI, async device completion, Python ctypes, and WASI passed")
