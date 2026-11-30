"""End-to-end tests for M1 typed C -> K callback wrappers with defined thread
and re-entry policies (klang.h + stdlib/ffi.k):
1. Same-thread non-reentrant callback gate: allows normal calls, rejects nested
   re-entry with K_CB_ERR_REENTRANT without corrupting K state, and allows
   subsequent calls cleanly.
2. Same-thread bounded re-entrant callback gate: allows recursive C -> K -> C
   re-entry up to max_depth and rejects deeper nesting with K_CB_ERR_DEPTH_LIMIT.
3. Foreign-thread rejection: C spawns a separate OS thread and attempts to enter
   a same-thread gate -> rejected safely with K_CB_ERR_WRONG_THREAD (zero TLS
   corruption / crash), tracked by callback_rejected_thread().
4. Cross-thread callback bridge (ffi::CallbackBridge + k_cb_host_api.bridge_post):
   a foreign C worker thread posts tagged byte payloads across OS threads while
   K awaits them asynchronously on its driving thread, including mid-stream
   timeout/cancellation cleanup.
5. Verified across JIT, native build, --standalone, and 32-bit WASI emission.
"""
import os
import subprocess
import sys
from pathlib import Path

import toolchain as tc

LIB_SUFFIX = ".dll" if tc.IS_WINDOWS else ".dylib" if tc.IS_MACOS else ".so"
LIB_PREFIX = "" if tc.IS_WINDOWS else "lib"

CB_PEER_C = r'''
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "klang.h"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#define CB_EXPORT __declspec(dllexport)
#else
#include <pthread.h>
#include <unistd.h>
#define CB_EXPORT
#endif

static void cb_sleep_ms(int32_t ms) {
    if (ms <= 0) return;
#ifdef _WIN32
    Sleep((DWORD)ms);
#else
    usleep((useconds_t)ms * 1000u);
#endif
}

typedef struct {
    const k_cb_host_api *api;
    uint64_t gate_id;
    int32_t result;
} ForeignThreadArg;

#ifdef _WIN32
static DWORD WINAPI foreign_gate_probe_thread(LPVOID arg)
#else
static void *foreign_gate_probe_thread(void *arg)
#endif
{
    ForeignThreadArg *a = (ForeignThreadArg *)arg;
    a->result = a->api->gate_enter(a->gate_id);
    if (a->result == K_CB_OK) a->api->gate_leave(a->gate_id);
#ifdef _WIN32
    return 0;
#else
    return NULL;
#endif
}

/* Exercises K's gate from a foreign OS thread: must return K_CB_ERR_WRONG_THREAD (-1). */
CB_EXPORT int32_t cb_probe_wrong_thread(uint64_t api_ptr, uint64_t gate_id) {
    const k_cb_host_api *api = (const k_cb_host_api *)(uintptr_t)api_ptr;
    if (!api || api->abi_version != K_CB_HOST_API_VERSION || api->struct_size < sizeof(*api))
        return -99;
    ForeignThreadArg arg = { api, gate_id, -98 };
#ifdef _WIN32
    HANDLE t = CreateThread(NULL, 0, foreign_gate_probe_thread, &arg, 0, NULL);
    if (!t) return -97;
    WaitForSingleObject(t, INFINITE);
    CloseHandle(t);
#else
    pthread_t t;
    if (pthread_create(&t, NULL, foreign_gate_probe_thread, &arg) != 0) return -97;
    pthread_join(t, NULL);
#endif
    return arg.result;
}

/* Exercises nested re-entry on the owning thread up to `attempts` levels deep.
   Returns `(entered_count * 100) + abs(last_error_code)` so K observes both
   how many levels entered and the exact rejection status code. */
CB_EXPORT int32_t cb_exercise_reentry(uint64_t api_ptr, uint64_t gate_id, int32_t attempts) {
    const k_cb_host_api *api = (const k_cb_host_api *)(uintptr_t)api_ptr;
    if (!api || !api->is_owner_thread()) return -99;
    int32_t entered = 0;
    int32_t last_rc = K_CB_OK;
    for (int32_t i = 0; i < attempts; i++) {
        int32_t rc = api->gate_enter(gate_id);
        if (rc == K_CB_OK) {
            entered++;
        } else {
            last_rc = rc;
            break;
        }
    }
    for (int32_t i = 0; i < entered; i++) api->gate_leave(gate_id);
    return entered * 100 + (last_rc < 0 ? -last_rc : 0);
}

/* Background C worker posting tagged payloads from a foreign OS thread into K's bridge. */
typedef struct {
    const k_cb_host_api *api;
    uint64_t bridge_id;
    int32_t count;
    int32_t delay_ms;
    int32_t posted;
#ifdef _WIN32
    HANDLE thread;
#else
    pthread_t thread;
#endif
} ProducerCtx;

#ifdef _WIN32
static DWORD WINAPI cb_producer_worker(LPVOID arg)
#else
static void *cb_producer_worker(void *arg)
#endif
{
    ProducerCtx *ctx = (ProducerCtx *)arg;
    for (int32_t i = 1; i <= ctx->count; i++) {
        cb_sleep_ms(ctx->delay_ms);
        char msg[32];
        int n = 0;
        msg[n++] = 'e'; msg[n++] = 'v'; msg[n++] = '-';
        msg[n++] = (char)('0' + (i % 10));
        int32_t rc = ctx->api->bridge_post(ctx->bridge_id, i * 10, msg, n);
        if (rc == 1) ctx->posted++;
        else if (rc < 0) break;
    }
#ifdef _WIN32
    return 0;
#else
    return NULL;
#endif
}

CB_EXPORT uint64_t cb_start_foreign_producer(uint64_t api_ptr, uint64_t bridge_id,
                                             int32_t count, int32_t delay_ms) {
    const k_cb_host_api *api = (const k_cb_host_api *)(uintptr_t)api_ptr;
    if (!api) return 0;
    ProducerCtx *ctx = (ProducerCtx *)calloc(1, sizeof(*ctx));
    if (!ctx) return 0;
    ctx->api = api;
    ctx->bridge_id = bridge_id;
    ctx->count = count;
    ctx->delay_ms = delay_ms;
#ifdef _WIN32
    ctx->thread = CreateThread(NULL, 0, cb_producer_worker, ctx, 0, NULL);
    if (!ctx->thread) { free(ctx); return 0; }
#else
    if (pthread_create(&ctx->thread, NULL, cb_producer_worker, ctx) != 0) {
        free(ctx);
        return 0;
    }
#endif
    return (uint64_t)(uintptr_t)ctx;
}

CB_EXPORT int32_t cb_join_foreign_producer(uint64_t handle) {
    ProducerCtx *ctx = (ProducerCtx *)(uintptr_t)handle;
    if (!ctx) return -1;
#ifdef _WIN32
    WaitForSingleObject(ctx->thread, INFINITE);
    CloseHandle(ctx->thread);
#else
    pthread_join(ctx->thread, NULL);
#endif
    int32_t posted = ctx->posted;
    free(ctx);
    return posted;
}
'''

CB_E2E_K = r'''
import ffi;
import tasks;

extern "lib/cb_peer" {
    fn probe_wrong_thread(api: u64, gate_id: u64) -> i32 = "cb_probe_wrong_thread";
    fn exercise_reentry(api: u64, gate_id: u64, attempts: i32) -> i32 = "cb_exercise_reentry";
    fn start_foreign_producer(api: u64, bridge_id: u64, count: i32, delay_ms: i32) -> u64 = "cb_start_foreign_producer";
    fn join_foreign_producer(handle: u64) -> i32 = "cb_join_foreign_producer";
}

async fn wait_next_tag(br: ffi::CallbackBridge) -> i32 {
    let tag, _, ok = await ffi::recv_callback_async(br);
    return if ok { tag } else { -1 };
}

async fn run_all() {
    let api = ffi::callback_host_api();
    assert(ffi::is_callback_owner_thread());

    // 1. Same-thread non-reentrant callback gate:
    //    - allows depth 1
    //    - rejects nested 2nd entry with CB_ERR_REENTRANT (-2) -> encoded 102
    //    - rejects foreign OS thread with CB_ERR_WRONG_THREAD (-1)
    let g_nr = ffi::open_nonreentrant_gate();
    defer ffi::close_callback_gate(g_nr);
    let gid_nr = ffi::callback_gate_id(g_nr);
    let r_nr = exercise_reentry(api, gid_nr, 3);
    let r_thr = probe_wrong_thread(api, gid_nr);
    // Confirm gate is still healthy after rejections.
    let ok_after = ffi::enter_callback(g_nr);
    if ok_after == ffi::CB_OK { ffi::leave_callback(g_nr); }
    print("nonreentrant ", r_nr, " ", r_thr, " ", ok_after, " ",
          ffi::callback_depth(g_nr), " ", ffi::callback_rejected_reentry(g_nr), " ",
          ffi::callback_rejected_thread(g_nr));

    // 2. Same-thread bounded re-entrant gate (max_depth = 3):
    //    - enters 3 levels, rejects 4th with CB_ERR_DEPTH_LIMIT (-3) -> encoded 303
    //    - still rejects foreign OS thread with CB_ERR_WRONG_THREAD (-1)
    let g_re = ffi::open_reentrant_gate(3);
    defer ffi::close_callback_gate(g_re);
    let gid_re = ffi::callback_gate_id(g_re);
    let r_re = exercise_reentry(api, gid_re, 5);
    let r_re_thr = probe_wrong_thread(api, gid_re);
    print("reentrant ", r_re, " ", r_re_thr, " ",
          ffi::callback_depth(g_re), " ", ffi::callback_rejected_reentry(g_re), " ",
          ffi::callback_rejected_thread(g_re));

    // 3. Cross-thread callback bridge: foreign C worker thread posts 3 tagged
    //    messages while K awaits them asynchronously on its driving thread.
    let br = ffi::open_callback_bridge(16);
    defer ffi::release_callback_bridge(br);
    let prod = start_foreign_producer(api, br.id, 3, 8);
    assert(prod != 0);
    var tag_sum: i32 = 0;
    var received: i32 = 0;
    var last_msg: u8[>..] = [];
    for _ in 3 {
        var msg: u8[>..] = [];
        let tag, ok = await ffi::recv_callback_async(br, msg);
        assert(ok);
        tag_sum += tag;
        received += 1;
        last_msg.clear();
        last_msg.append(msg);
    }
    let posted = join_foreign_producer(prod);
    print("bridge ", posted, " ", received, " ", tag_sum, " ", last_msg);

    // 4. Mid-wait cancellation on callback bridge via tasks::timeout drains cleanly,
    //    and subsequent close wakes/terminates cleanly.
    let _, got_before_timeout = await tasks::timeout(wait_next_tag(br), 15);
    ffi::close_callback_bridge(br);
    var tail: u8[>..] = [];
    let end_tag, end_ok = await ffi::recv_callback_async(br, tail);
    print("bridge_cancel ", got_before_timeout, " ", end_tag, " ", end_ok);
}

fn main() {
    run_all().join();
}
'''

EXPECTED_CB = [
    "nonreentrant 102 -1 0 0 1 1",
    "reentrant 303 -1 0 1 1",
    "bridge 3 3 60 ev-3",
    "bridge_cancel false 0 false",
]

WASI_CB_K = r'''
import ffi;

fn main() {
    let g = ffi::open_nonreentrant_gate();
    defer ffi::close_callback_gate(g);
    let a = ffi::enter_callback(g);
    let b = ffi::enter_callback(g);
    ffi::leave_callback(g);
    print(a, " ", b, " ", ffi::callback_rejected_reentry(g));
}
'''


def check_c_callbacks(exe, cc, base, *, jit=True, extra=()):
    """Verify C -> K callback thread/re-entry gates and cross-thread bridge."""
    base = (Path(base) / "c-callbacks").resolve()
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

    peer_c = base / "cb_peer.c"
    tc.write_text(peer_c, CB_PEER_C)
    peer_lib = libdir / (LIB_PREFIX + "cb_peer" + LIB_SUFFIX)
    link_extra = list(extra)
    if not tc.IS_WINDOWS and not tc.IS_MACOS:
        link_extra.append("-lpthread")
    ok, log = cc.compile_shared(peer_c, peer_lib, opt=1, extra=link_extra,
                                includes=[tc.REPO_ROOT / "src" / "runtime"])
    if not ok:
        raise RuntimeError(f"building cb_peer:\n{log}")

    src_k = base / "cb_e2e.k"
    tc.write_text(src_k, CB_E2E_K)

    if jit and not extra:
        code, out, err = run([exe, "run", src_k])
        if code != 0 or out.splitlines() != EXPECTED_CB:
            raise RuntimeError(f"cb_e2e.k (jit) exit {code}:\nexpected: {EXPECTED_CB}\ngot: {out.splitlines()}\nstderr:\n{err}")

    native_bin = base / ("cb_e2e_native" + tc.EXE_SUFFIX)
    code, out, err = run([exe, "build", "--cc", cc.cc, "-o", native_bin, src_k])
    if code != 0:
        raise RuntimeError(f"cb_e2e.k (build) exit {code}:\n{out}{err}")
    code, out, err = run([native_bin])
    if code != 0 or out.splitlines() != EXPECTED_CB:
        raise RuntimeError(f"cb_e2e.k (native) exit {code}:\nexpected: {EXPECTED_CB}\ngot: {out.splitlines()}\nstderr:\n{err}")

    standalone_bin = base / ("cb_e2e_standalone" + tc.EXE_SUFFIX)
    code, out, err = run([exe, "build", "--standalone", "--cc", cc.cc, "-o", standalone_bin, src_k])
    if code != 0:
        raise RuntimeError(f"cb_e2e.k (standalone build) exit {code}:\n{out}{err}")
    code, out, err = run([standalone_bin])
    if code != 0 or out.splitlines() != EXPECTED_CB:
        raise RuntimeError(f"cb_e2e.k (standalone) exit {code}:\nexpected: {EXPECTED_CB}\ngot: {out.splitlines()}\nstderr:\n{err}")

    wasi_k = base / "cb_wasi.k"
    wasi_c = base / "cb_wasi.c"
    tc.write_text(wasi_k, WASI_CB_K)
    code, out, err = run([exe, "--target", "wasm32-wasip1", "-o", wasi_c, wasi_k])
    if code != 0 or not wasi_c.exists():
        raise RuntimeError(f"cb_wasi.k (wasm32-wasip1 emit) exit {code}:\n{out}{err}")


if __name__ == "__main__":
    exe = Path(sys.argv[1]).resolve()
    ccs = tc.find_ccs()
    if not ccs:
        raise RuntimeError("no native C compiler found")
    cc = next(iter(ccs.values()))
    out_dir = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else Path("build/gen/manual").resolve()
    check_c_callbacks(exe, cc, out_dir, jit=True)
    print("OK: C callback thread/re-entry gates and cross-thread bridge passed")
