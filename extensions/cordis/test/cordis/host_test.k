// Pure-K Cordis static & native provider host lifecycle test
// (replaces extensions/cordis/test/cordis/host.cpp).

import std;
import os;
import ffi;
import cordis_service from "../../pkg";
import .value_impl;

extern ptr fn call_val_read(fp: u64, state: u64) -> i32;
extern ptr fn call_ht_make_task(fp: u64, desc: u64) -> own ProviderTask;

struct ProviderTask { token: u64 = 0 }

export raw "k_ht_make_task" fn ht_make_task(desc: u64) -> ProviderTask {
    ProviderTask { token: desc }
}

fn require(ok: bool, msg: const u8[:]) {
    if ok { return; }
    write_stderr(msg);
    write_stderr("\n");
    flush_stderr();
    exit(1);
}

fn contains(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        if cordis_graph::bytes_eq(hay[i..(i + needle.len)], needle) { return true; }
    }
    false
}

fn check_events(log: const u8[:], expected: const u8[:]) {
    var actual: u8[>..] = [];
    require(read_file(log, actual), "cannot read Cordis events");
    if !cordis_graph::bytes_eq(actual[..], expected) {
        require(false, str("unexpected Cordis events:\n", actual[..], "expected:\n", expected)[..]);
    }
}

export raw "k_cordis_host_linked_entry" fn linked_entry() -> u64 {
    value_impl::entry("linked", 17, 1, 0)
}

// Simple dynamic/static service registry matching cordis::Service<ValueContract>.
struct RegEntry {
    id:        cordis_graph::Span = cordis_graph::Span {},
    path:      cordis_graph::Span = cordis_graph::Span {},
    is_static: bool               = false,
    entry_fp:  u64                = 0,
}

root struct ValueHost {
    pool:   u8[>..]       = [],
    regs:   RegEntry[>..] = [],
    active: u64           = 0,
}

fn host_find(h: ValueHost&, id: const u8[:]) -> i64 {
    for i in 0..h.regs.len {
        if cordis_graph::bytes_eq(cordis_graph::span_str(h.pool[..], h.regs[i].id), id) { return i; }
    }
    -1
}

fn host_register_static(h: ValueHost&, id: const u8[:], entry_fp: u64) -> bool {
    if id.len == 0 || entry_fp == 0 || host_find(h, id) >= 0 { return false; }
    h.regs.push(RegEntry { id: cordis_graph::pool_put(h.pool, id), is_static: true, entry_fp: entry_fp });
    true
}

fn host_register_lib(h: ValueHost&, id: const u8[:], path: const u8[:]) -> bool {
    if id.len == 0 || path.len == 0 || host_find(h, id) >= 0 { return false; }
    h.regs.push(RegEntry {
        id:   cordis_graph::pool_put(h.pool, id),
        path: cordis_graph::pool_put(h.pool, path),
    });
    true
}

fn host_select(h: ValueHost&, id: const u8[:], err_msg: u8[>..]&) -> i32 {
    err_msg.clear();
    if h.active != 0 {
        var cur: u8[>..] = [];
        cordis_service::gen_id(h.active, cur);
        if cordis_graph::bytes_eq(cur[..], id) { return 0; }
    }
    let idx = host_find(h, id);
    if idx < 0 {
        err_msg.append("unknown Cordis test value provider ");
        err_msg.append(id);
        return -1;
    }
    let reg = h.regs[idx];
    var empty:  u64[>..] = [];
    var next_c: u64      = 0;
    if reg.is_static {
        let rc = cordis_service::start_static_provider(
            reg.entry_fp, "test value", id, 1, 32, 24, empty[..], next_c, err_msg);
        if rc != cordis_service::ERR_OK { return -1; }
    } else {
        let path = cordis_graph::span_str(h.pool[..], reg.path);
        var lh:    u64     = 0;
        var api:   u64     = 0;
        var st:    u64     = 0;
        var sdir:  u8[>..] = [];
        var sfile: u8[>..] = [];
        let rc = cordis_service::load_and_start_provider(
            path, "", "test value", "k_cordis_test_value_v1", id, 1, 32, 24,
            lh, api, st, sdir, sfile, err_msg);
        if rc != cordis_service::ERR_OK { return -1; }
        next_c = cordis_service::gen_new(id, lh, api, st, sdir[..], sfile[..], empty[..]);
        if next_c == 0 {
            cordis_service::stop_and_close_provider(lh, api, st, sdir[..], sfile[..]);
            return -1;
        }
    }
    let old = h.active;
    h.active = next_c;
    cordis_service::gen_release(old);
    1
}

fn host_pin(h: ValueHost&) -> u64 {
    cordis_service::gen_retain(h.active)
}

fn host_reset(h: ValueHost&) {
    let old = h.active;
    h.active = 0;
    cordis_service::gen_release(old);
}

fn gen_read(ctrl: u64) -> i32 {
    let api = cordis_service::gen_api(ctrl);
    call_val_read(ffi::load_u64(api + 24), cordis_service::gen_state(ctrl))
}

// Pending foreign task for cancellation/drain testing.
var g_call_ctrl:      u64     = 0;
var g_call_retired:   u64     = 0;
var g_call_log:       u8[>..] = [];
var g_call_replaced:  u8[>..] = [];
var g_call_drains:    i32     = 0;
var g_call_completed: bool    = false;
var g_call_polls:     i32     = 0;
var g_call_cancels:   i32     = 0;

export raw "k_host_test_poll" fn ht_poll(frame: u64, res: u64) -> i32 {
    let _ = frame;
    let _ = res;
    g_call_polls += 1;
    cordis_service::TASK_POLL_PENDING
}

export raw "k_host_test_cancel" fn ht_cancel(frame: u64) {
    let _ = frame;
    g_call_cancels += 1;
}

export raw "k_host_test_drain" fn ht_drain(frame: u64) -> bool {
    let _ = frame;
    g_call_drains += 1;
    check_events(g_call_log[..], g_call_replaced[..]);
    require(g_call_polls == 1 && g_call_cancels == 1 && gen_read(g_call_ctrl) == 29,
            "the retired provider is unavailable to its foreign completion");
    require(!cordis_service::gen_weak_expired(g_call_retired),
            "the retired shared generation dropped before drain finished");
    if g_call_drains < 3 { return false; }
    g_call_completed = true;
    true
}

export raw "k_host_test_finish" fn ht_finish(frame: u64, state: i32, started: bool) {
    require(state == cordis_service::TASK_CANCELLED && started && g_call_completed,
            "provider call retired before completion");
    let c = g_call_ctrl;
    g_call_ctrl = 0;
    cordis_service::gen_release(c);
    ffi::free(frame);
}

async fn run_pending_task(desc: u64) -> i32 {
    await native_task<i32>(call_ht_make_task(c_fn_ptr(ht_make_task), desc))
}

fn check_rejected(h: ValueHost&, id: const u8[:], expected: const u8[:]) {
    let before = host_pin(h);
    var emsg: u8[>..] = [];
    let rc = host_select(h, id, emsg);
    require(rc < 0, str("unexpected activation of ", id)[..]);
    require(contains(emsg[..], expected), emsg[..]);
    let after = host_pin(h);
    require(after == before, str("failed selection replaced the active provider: ", id)[..]);
    cordis_service::gen_release(before);
    cordis_service::gen_release(after);
}

fn main() {
    var log: u8[>..] = [];
    require(env("K_CORDIS_TEST_LOG", log) && log.len > 0, "missing Cordis fixture log path");
    let _ = delete_file(log[..]);

    var host = ValueHost {};
    require(host_register_static(host, "linked", c_fn_ptr(linked_entry)), "cannot register linked provider");
    require(!host_register_static(host, "linked", c_fn_ptr(linked_entry)), "duplicate provider was accepted");
    var emsg: u8[>..] = [];
    require(host_select(host, "linked", emsg) == 1 && host_select(host, "linked", emsg) == 0,
            "linked provider did not activate once");
    let p0 = host_pin(host);
    require(gen_read(p0) == 17, "linked provider returned the wrong value");
    cordis_service::gen_release(p0);

    let av = args();
    if av.len == 1 {
        let held = host_pin(host);
        host_reset(host);
        require(host.active == 0, "shutdown left a provider active");
        check_events(log[..], "start linked\n");
        require(gen_read(held) == 17, "shutdown retired an in-flight request");
        cordis_service::gen_release(held);
        check_events(log[..], "start linked\nstop linked\n");
        return;
    }

    require(av.len == 5, "expected three value libraries and one diagnostics library");
    require(host_register_lib(host, "shared", av[1]), "cannot register shared provider");
    require(host_register_lib(host, "failed", av[2]), "cannot register failing provider");
    require(host_register_lib(host, "incompatible", av[3]), "cannot register incompatible provider");
    require(host_register_lib(host, "wrong-service", av[4]), "cannot register wrong service");

    let held = host_pin(host);
    require(host_select(host, "shared", emsg) == 1 && host_select(host, "shared", emsg) == 0,
            "replacement did not take effect once");
    check_events(log[..], "start linked\nstart shared\n");
    var hid: u8[>..] = [];
    cordis_service::gen_id(held, hid);
    require(cordis_graph::bytes_eq(hid[..], "linked") && gen_read(held) == 17,
            "the old request lost its linked provider");
    let cur = host_pin(host);
    var cid: u8[>..] = [];
    cordis_service::gen_id(cur, cid);
    require(cordis_graph::bytes_eq(cid[..], "shared") && gen_read(cur) == 29,
            "the new request did not use the shared library");
    cordis_service::gen_release(cur);

    check_rejected(host, "failed", "failed to start (status 9)");
    check_rejected(host, "incompatible", "incompatible Cordis test value ABI");
    check_rejected(host, "wrong-service", "has no k_cordis_test_value_v1 entry");
    check_rejected(host, "unknown", "unknown Cordis test value provider");
    let cur2 = host_pin(host);
    require(gen_read(cur2) == 29, "rollback damaged the active provider");
    cordis_service::gen_release(cur2);
    let events = "start linked\nstart shared\nstart failed\nstop failed\n";
    check_events(log[..], events);
    cordis_service::gen_release(held);
    check_events(log[..], str(events, "stop linked\n")[..]);

    // The old component stays live through a task's cancellation and drain.
    g_call_ctrl = host_pin(host);
    let retired = cordis_service::gen_weak_retain(g_call_ctrl);
    g_call_retired = retired;
    g_call_log.clear();
    g_call_log.append(log[..]);
    let desc = ffi::alloc(56);
    ffi::store_u32(desc, cordis_service::FT_ABI_VERSION);
    ffi::store_u32(desc + 4, cordis_service::FT_BASE_SIZE);
    ffi::store_u64(desc + 8, 4);
    ffi::store_u64(desc + 16, desc);
    ffi::store_u64(desc + 24, c_fn_ptr(ht_poll));
    ffi::store_u64(desc + 32, c_fn_ptr(ht_cancel));
    ffi::store_u64(desc + 40, c_fn_ptr(ht_drain));
    ffi::store_u64(desc + 48, c_fn_ptr(ht_finish));

    let replaced = str(events, "stop linked\nstart linked\n");
    g_call_replaced.clear();
    g_call_replaced.append(replaced[..]);
    task_scope(run_pending_task(desc)) { t =>
        require(t.step() && g_call_polls == 1, "provider task did not suspend");
        require(host_select(host, "linked", emsg) == 1, "could not replace shared with linked");
        let cur3 = host_pin(host);
        require(gen_read(cur3) == 17, "linked provider returned wrong value");
        cordis_service::gen_release(cur3);
        t.cancel(0);
        require(!t.step(), "the provider task did not drain");
    }
    require(g_call_drains == 3 && g_call_completed, "provider task did not wait through drain");
    require(cordis_service::gen_weak_expired(retired), "the retired shared generation kept an owner");
    cordis_service::gen_weak_release(retired);
    check_events(log[..], str(replaced[..], "stop shared\n")[..]);
    host_reset(host);
    check_events(log[..], str(replaced[..], "stop shared\nstop linked\n")[..]);
}
