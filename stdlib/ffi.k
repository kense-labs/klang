// The K standard library: `ffi` (docs/stdlib.md): reading memory a C
// library owns, handed back as a `u64` pointer by an extern bound from a
// shared library (spec §7.10, docs/reference.md §24), plus typed C -> K
// callback thread/re-entry gates and cross-thread async callback bridges.
namespace ffi;

// The bytes at p up to its NUL, the NUL left out: a C string. Appends
// nothing and returns false for a null p.
extern fn cstr(p: u64, out: u8[>..]&) -> bool = "k_ffi_cstr";
// The n bytes at p. Appends nothing and returns false for a null p.
extern fn bytes(p: u64, n: i64, out: u8[>..]&) -> bool = "k_ffi_bytes";

// The fresh-string forms: empty for a null p.
fn cstr(p: u64) -> u8[>..] {
    var out: u8[>..] = [];
    cstr(p, out);
    return out;
}
fn bytes(p: u64, n: i64) -> u8[>..] {
    var out: u8[>..] = [];
    bytes(p, n, out);
    return out;
}

// Raw C-pointer memory & heap primitives.
extern fn slice_ptr(s: const u8[:]) -> u64 = "k_ffi_slice_ptr";
extern fn alloc(bytes: i64) -> u64 = "k_ffi_alloc";
extern fn realloc(p: u64, bytes: i64) -> u64 = "k_ffi_realloc";
extern fn free(p: u64) = "k_ffi_free";
extern fn write_bytes(dst: u64, src: const u8[:]) -> bool = "k_ffi_write_bytes";
extern fn memcpy(dst: u64, src: u64, len: i64) = "k_ffi_memcpy";
extern fn load_u8(p: u64) -> u8 = "k_ffi_load_u8";
extern fn load_i32(p: u64) -> i32 = "k_ffi_load_i32";
extern fn load_u32(p: u64) -> u32 = "k_ffi_load_u32";
extern fn load_i64(p: u64) -> i64 = "k_ffi_load_i64";
extern fn load_u64(p: u64) -> u64 = "k_ffi_load_u64";
extern fn load_f32(p: u64) -> f32 = "k_ffi_load_f32";
extern fn load_f64(p: u64) -> f64 = "k_ffi_load_f64";
extern fn store_u8(p: u64, v: u8) = "k_ffi_store_u8";
extern fn store_i32(p: u64, v: i32) = "k_ffi_store_i32";
extern fn store_u32(p: u64, v: u32) = "k_ffi_store_u32";
extern fn store_i64(p: u64, v: i64) = "k_ffi_store_i64";
extern fn store_u64(p: u64, v: u64) = "k_ffi_store_u64";
extern fn store_f32(p: u64, v: f32) = "k_ffi_store_f32";
extern fn store_f64(p: u64, v: f64) = "k_ffi_store_f64";

// Dynamic library loading (dlopen/dlsym on POSIX, LoadLibrary/GetProcAddress on Windows).
extern fn dlopen(path: const u8[:]) -> u64 = "k_ffi_dlopen";
extern fn dlopen_global(path: const u8[:]) -> u64 = "k_ffi_dlopen_global";
extern fn dlsym(handle: u64, sym: const u8[:]) -> u64 = "k_ffi_dlsym";
extern fn dlclose(handle: u64) = "k_ffi_dlclose";
extern fn dlerror(out: u8[>..]&) = "k_ffi_dlerror";

// OS synchronization & 64-bit atomics for multi-thread C-ABI hosts.
extern fn mutex_new() -> u64 = "k_ffi_mutex_new";
extern fn mutex_lock(mu: u64) = "k_ffi_mutex_lock";
extern fn mutex_unlock(mu: u64) = "k_ffi_mutex_unlock";
extern fn mutex_free(mu: u64) = "k_ffi_mutex_free";
extern fn cond_new() -> u64 = "k_ffi_cond_new";
extern fn cond_wait(cv: u64, mu: u64) = "k_ffi_cond_wait";
extern fn cond_timedwait_ms(cv: u64, mu: u64, ms: i64) -> bool = "k_ffi_cond_timedwait_ms";
extern fn cond_signal(cv: u64) = "k_ffi_cond_signal";
extern fn cond_broadcast(cv: u64) = "k_ffi_cond_broadcast";
extern fn cond_free(cv: u64) = "k_ffi_cond_free";
extern fn atomic_load_i64(p: u64) -> i64 = "k_ffi_atomic_load_i64";
extern fn atomic_store_i64(p: u64, v: i64) = "k_ffi_atomic_store_i64";
extern fn atomic_add_i64(p: u64, delta: i64) -> i64 = "k_ffi_atomic_add_i64";
extern fn atomic_cas_i64(p: u64, expected: i64, desired: i64) -> bool = "k_ffi_atomic_cas_i64";
extern fn thread_spawn_raw(fn_ptr: u64, arg: u64) -> u64 = "k_ffi_thread_spawn_raw";
extern fn thread_join_raw(handle: u64) = "k_ffi_thread_join_raw";
extern fn thread_detach_raw(handle: u64) = "k_ffi_thread_detach_raw";
extern fn thread_id() -> u64 = "k_ffi_thread_id";
extern fn fs_type_magic(path: const u8[:]) -> u64 = "k_ffi_fs_type_magic";

// Callback thread-affinity and re-entry status / policy constants (klang.h).
const CB_OK:               i32 = 0;
const CB_ERR_WRONG_THREAD: i32 = -1;
const CB_ERR_REENTRANT:    i32 = -2;
const CB_ERR_DEPTH_LIMIT:  i32 = -3;
const CB_ERR_INVALID:      i32 = -4;

const CB_POLICY_SAME_THREAD_NONREENTRANT: i32 = 0;
const CB_POLICY_SAME_THREAD_REENTRANT:    i32 = 1;

struct CallbackGate {
    token: u64,
}

struct CallbackBridge {
    id: u64,
}

struct CallbackWaitTask {
    token: u64,
}

extern fn bind_callback_thread() = "k_cb_bind_thread";
extern fn is_callback_owner_thread() -> bool = "k_cb_is_owner_thread";
extern fn callback_host_api() -> u64 = "k_cb_host_api_ptr";

extern fn open_callback_gate(policy: i32, max_depth: i32) -> own CallbackGate = "k_cb_gate_open";
extern fn close_callback_gate(gate: own CallbackGate) = "k_cb_gate_close";
extern fn callback_gate_id(borrow gate: CallbackGate) -> u64 = "k_cb_gate_id";
extern fn enter_callback_id(gate_id: u64) -> i32 = "k_cb_gate_enter";
extern fn leave_callback_id(gate_id: u64) = "k_cb_gate_leave";
extern fn enter_callback(borrow gate: CallbackGate) -> i32 = "k_cb_gate_enter";
extern fn leave_callback(borrow gate: CallbackGate) = "k_cb_gate_leave";
extern fn callback_depth(borrow gate: CallbackGate) -> i32 = "k_cb_gate_depth";
extern fn callback_rejected_thread(borrow gate: CallbackGate) -> i32 = "k_cb_gate_rejected_thread";
extern fn callback_rejected_reentry(borrow gate: CallbackGate) -> i32 = "k_cb_gate_rejected_reentry";

extern fn cb_bridge_open_raw(capacity: i64) -> u64 = "k_cb_bridge_open";
extern fn cb_bridge_close_raw(id: u64) = "k_cb_bridge_close";
extern fn cb_bridge_release_raw(id: u64) = "k_cb_bridge_release";
extern fn cb_bridge_try_recv_raw(id: u64, out_tag: i32&, out: u8[>..]&) -> i32 = "k_cb_bridge_try_recv";
extern fn cb_bridge_wait_open(id: u64) -> own CallbackWaitTask = "k_cb_bridge_wait_open";
extern fn cb_bridge_wait_discard(task: own CallbackWaitTask) = "k_cb_bridge_wait_discard";

fn open_nonreentrant_gate() -> own CallbackGate {
    return open_callback_gate(CB_POLICY_SAME_THREAD_NONREENTRANT, 1);
}

fn open_reentrant_gate(max_depth: i32 = 16) -> own CallbackGate {
    return open_callback_gate(CB_POLICY_SAME_THREAD_REENTRANT, max_depth);
}

// Thread-safe cross-thread C -> K callback bridge.
// Foreign OS threads post `(tag, bytes)` via `k_cb_host_api.bridge_post`,
// waking K's driving thread cleanly without touching K's thread-local stacks.
fn open_callback_bridge(capacity: i64 = 64) -> CallbackBridge {
    return CallbackBridge { id: cb_bridge_open_raw(capacity) };
}

fn close_callback_bridge(b: CallbackBridge) {
    cb_bridge_close_raw(b.id);
}

fn release_callback_bridge(b: CallbackBridge) {
    cb_bridge_release_raw(b.id);
}

fn try_recv_callback(b: CallbackBridge, out: u8[>..]&) -> i32, i32 {
    var tag: i32 = 0;
    let status = cb_bridge_try_recv_raw(b.id, tag, out);
    return tag, status;
}

// Awaits the next callback event posted from any OS thread.
// Appends payload bytes to `out` and returns `(tag, true)`, or `(0, false)` when closed and drained.
async fn recv_callback_async(b: CallbackBridge, out: u8[>..]&) -> i32, bool {
    var tag: i32 = 0;
    loop {
        let r = cb_bridge_try_recv_raw(b.id, tag, out);
        if r > 0 { return tag, true; }
        if r < 0 { return 0, false; }
        let w = await native_task<i32>(cb_bridge_wait_open(b.id));
        if w < 0 {
            if cb_bridge_try_recv_raw(b.id, tag, out) > 0 { return tag, true; }
            return 0, false;
        }
    }
}

// Owned-result form (no borrowed output buffer; boxes directly into `task<i32, u8[>..], bool>`).
async fn recv_callback_async(b: CallbackBridge) -> i32, u8[>..], bool {
    var out: u8[>..] = [];
    var tag: i32     = 0;
    loop {
        let r = cb_bridge_try_recv_raw(b.id, tag, out);
        if r > 0 { return tag, out, true; }
        if r < 0 { return 0, out, false; }
        let w = await native_task<i32>(cb_bridge_wait_open(b.id));
        if w < 0 {
            if cb_bridge_try_recv_raw(b.id, tag, out) > 0 { return tag, out, true; }
            return 0, out, false;
        }
    }
}
