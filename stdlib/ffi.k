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
