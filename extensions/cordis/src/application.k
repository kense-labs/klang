// Pure-K Cordis application host shared library (`libk_cordis_application`).

import std;
import os;
import ffi;
import net;
import cordis_host_pkg from "../pkg";

const STREAM_SERVICE: const u8[:] = "tcp.stream";
const POLICY_SERVICE: const u8[:] = "tcp.policy";

const FALLBACK_ERR_JSON: const u8[:] =
    "{\"code\":\"host_error\",\"message\":\"Cordis application operation failed\",\"chain\":[],\"candidates\":[]}";

struct AppHandle { token: u64 = 0 }
struct AppSlice { data: u64 = 0, len: i64 = 0 }

// ---- Indirect C-ABI caller for policy providers -----------------------------

extern ptr fn call_policy_max(fp: u64, state: u64) -> u32;

// ---- Thread-local error JSON storage (keyed by ffi::thread_id) --------------

struct ErrSlot {
    tid:      u64  = 0,
    fallback: bool = false,
    ptr:      u64  = 0,
    len:      i64  = 0,
}

var g_err_mu_buf: u8[16]       = [0; 16];
var g_err_slots:  ErrSlot[>..] = [];

fn err_mutex() -> u64 {
    return cordis_service::lazy_mutex(g_err_mu_buf[..]);
}

fn err_lock() {
    ffi::mutex_lock(err_mutex());
}

fn err_unlock() {
    ffi::mutex_unlock(err_mutex());
}

fn err_find_or_add(tid: u64) -> i64 {
    for i in 0..g_err_slots.len {
        if g_err_slots[i].tid == tid { return i; }
    }
    g_err_slots.push(ErrSlot { tid: tid });
    g_err_slots.len - 1
}

fn clear_thread_error() {
    let tid = ffi::thread_id();
    err_lock();
    let idx = err_find_or_add(tid);
    if g_err_slots[idx].ptr != 0 {
        ffi::free(g_err_slots[idx].ptr);
        g_err_slots[idx].ptr = 0;
        g_err_slots[idx].len = 0;
    }
    g_err_slots[idx].fallback = false;
    err_unlock();
}

fn set_thread_fallback() {
    clear_thread_error();
    let tid = ffi::thread_id();
    err_lock();
    let idx = err_find_or_add(tid);
    g_err_slots[idx].fallback = true;
    err_unlock();
}

fn fail_oom_handle() -> AppHandle {
    set_thread_fallback();
    AppHandle {}
}

fn set_thread_error_json(js: const u8[:]) {
    let tid = ffi::thread_id();
    let p = if js.len > 0 && !cordis_service::fault_inject("cordis.app.err_oom") {
        cordis_service::heap_dup_str(js)
    } else { 0 };
    err_lock();
    let idx = err_find_or_add(tid);
    if g_err_slots[idx].ptr != 0 { ffi::free(g_err_slots[idx].ptr); }
    if js.len > 0 && p == 0 {
        g_err_slots[idx].ptr = 0;
        g_err_slots[idx].len = 0;
        g_err_slots[idx].fallback = true;
    } else {
        g_err_slots[idx].ptr = p;
        g_err_slots[idx].len = js.len;
        g_err_slots[idx].fallback = false;
    }
    err_unlock();
}

fn fail_ge(ge: cordis_graph::GraphError&) {
    var js: u8[>..] = [];
    cordis_graph::graph_error_data(ge, js);
    set_thread_error_json(js[..]);
}

fn fail_code(code: const u8[:], msg: const u8[:], chain: cordis_graph::StrList&) {
    var ge = cordis_graph::GraphError {};
    var empty = cordis_graph::StrList {};
    cordis_graph::graph_error_set_full(ge, code, chain, msg, empty);
    fail_ge(ge);
}

fn fail_simple(code: const u8[:], msg: const u8[:]) {
    var empty = cordis_graph::StrList {};
    fail_code(code, msg, empty);
}

fn copy_text(text: const u8[:], out: AppSlice) -> i64 {
    if text.len > 0 && out.data != 0 && out.len >= text.len {
        let _ = ffi::write_bytes(out.data, text);
    }
    text.len
}

fn read_required_text(s: AppSlice, field: const u8[:], out: u8[>..]&) -> bool {
    if s.data == 0 || s.len <= 0 || !ffi::bytes(s.data, s.len, out) {
        fail_simple("invalid_argument", str("expected a nonempty Cordis ", field)[..]);
        return false;
    }
    if cordis_graph::has_nul(out[..]) {
        fail_simple("invalid_argument", str("unexpected NUL in Cordis ", field)[..]);
        return false;
    }
    true
}

// ---- Heap string & vector helpers for heap-allocated Application ------------

fn hstr_get(ptr: u64, len: i64, out: u8[>..]&) {
    if ptr != 0 && len > 0 { let _ = ffi::bytes(ptr, len, out); }
}

fn hstr_set(slot_ptr_off: u64, slot_len_off: u64, s: const u8[:]) {
    let old = ffi::load_u64(slot_ptr_off);
    if old != 0 { ffi::free(old); }
    if s.len == 0 {
        ffi::store_u64(slot_ptr_off, 0);
        ffi::store_i64(slot_len_off, 0);
    } else {
        ffi::store_u64(slot_ptr_off, cordis_service::heap_dup_str(s));
        ffi::store_i64(slot_len_off, s.len);
    }
}

// Application heap struct (152 bytes):
//   0: mpath_ptr,  8: mpath_len   (startup manifest path)
//  16: mtext_ptr, 24: mtext_len   (startup manifest JSON bytes)
//  32: root_ptr,  40: root_len    ("tcp.stream")
//  48: doc_ptr,   56: doc_len     (active graph document JSON)
//  64: id_ptr,    72: id_len      (active graph identity)
//  80: rprov_ptr, 88: rprov_len   (active root provider id)
//  96: pol_chain_ptr, 104: pol_chain_len (newline-joined policy dep chain)
// 112: pol_ctrl (u64)
// 120: stream_ctrl (u64)
// 128: arts_ptr (u64 -> array of 32B { path_ptr, path_len, dig_ptr, dig_len }), 136: arts_len (i64)
// 144: has_active (u32)
const APP_STRUCT_BYTES: i64 = 152;

fn app_remember_artifact(app: u64, path: const u8[:], digest: const u8[:],
                         graph: cordis_graph::Graph&, svc_name: const u8[:]) -> bool {
    let ap = ffi::load_u64(app + 128);
    let alen = ffi::load_i64(app + 136);
    for i in 0..alen {
        let base = ap + ((i * 32) as u64);
        var ep: u8[>..] = [];
        hstr_get(ffi::load_u64(base), ffi::load_i64(base + 8), ep);
        if cordis_graph::bytes_eq(ep[..], path) {
            var ed: u8[>..] = [];
            hstr_get(ffi::load_u64(base + 16), ffi::load_i64(base + 24), ed);
            if !cordis_graph::bytes_eq(ed[..], digest) {
                var chain = cordis_graph::StrList {};
                cordis_graph::graph_dependency_chain(graph, svc_name, chain);
                fail_code("changed_input",
                          "use a new artifact path for a different Cordis provider or runtime binary",
                          chain);
                return false;
            }
            return true;
        }
    }
    let nap = if cordis_service::fault_inject("cordis.app.art_oom") { 0 } else { ffi::realloc(ap, (alen + 1) * 32) };
    if nap == 0 {
        set_thread_fallback();
        return false;
    }
    let base = nap + ((alen * 32) as u64);
    ffi::store_u64(base, cordis_service::heap_dup_str(path));
    ffi::store_i64(base + 8, path.len);
    ffi::store_u64(base + 16, cordis_service::heap_dup_str(digest));
    ffi::store_i64(base + 24, digest.len);
    ffi::store_u64(app + 128, nap);
    ffi::store_i64(app + 136, alen + 1);
    true
}

fn start_dynamic_gen(graph: cordis_graph::Graph&, svc_name: const u8[:],
                     label:        const u8[:], entry_sym: const u8[:],
                     expected_abi: u32, min_size: u32, req_off: i64,
                     kind: i32, deps: const u64[:], out_ctrl: u64&) -> bool {
    out_ctrl = 0;
    let pidx = cordis_graph::graph_find_provider_idx(graph, svc_name);
    let p = graph.providers[pidx];
    let pid = cordis_graph::span_str(graph.pool[..], p.id);
    let art = cordis_graph::span_str(graph.pool[..], p.artifact);
    let dig = cordis_graph::span_str(graph.pool[..], p.digest);

    var h:     u64     = 0;
    var api:   u64     = 0;
    var st:    u64     = 0;
    var sdir:  u8[>..] = [];
    var sfile: u8[>..] = [];
    var emsg:  u8[>..] = [];
    let rc = cordis_service::load_and_start_provider(
        art, dig, label, entry_sym, pid, expected_abi, min_size, req_off,
        h, api, st, sdir, sfile, emsg);
    if rc != cordis_service::ERR_OK {
        var chain = cordis_graph::StrList {};
        cordis_graph::graph_dependency_chain(graph, svc_name, chain);
        let code = if rc == cordis_service::ERR_CHANGED { "changed_input" }
                   else if rc == cordis_service::ERR_ABI { "incompatible_abi" }
                   else { "activation_failed" };
        fail_code(code, emsg[..], chain);
        return false;
    }
    var extra_ok = !cordis_service::fault_inject("cordis.app.incompat_abi");
    if extra_ok && kind == 1 { extra_ok = cordis_tcp::stream_api_supports(api); }
    if !extra_ok {
        cordis_service::stop_and_close_provider(h, api, st, sdir[..], sfile[..]);
        var chain = cordis_graph::StrList {};
        cordis_graph::graph_dependency_chain(graph, svc_name, chain);
        fail_code("incompatible_abi", str("incompatible Cordis ", label, " ABI in ", art)[..], chain);
        return false;
    }
    let ctrl = if cordis_service::fault_inject("cordis.app.gen_oom") { 0 } else {
        cordis_service::gen_new(pid, h, api, st, sdir[..], sfile[..], deps)
    };
    if ctrl == 0 {
        cordis_service::stop_and_close_provider(h, api, st, sdir[..], sfile[..]);
        set_thread_fallback();
        return false;
    }
    out_ctrl = ctrl;
    true
}

fn encode_chain(graph: cordis_graph::Graph&, svc: const u8[:], out: u8[>..]&) {
    if cordis_graph::graph_find_provider_idx(graph, svc) < 0 { return; }
    var cl = cordis_graph::StrList {};
    cordis_graph::graph_dependency_chain(graph, svc, cl);
    for i in 0..cl.items.len {
        if i > 0 { out.push('\n'); }
        out.append(cordis_graph::strlist_get(cl, i));
    }
}

fn decode_chain(ptr: u64, len: i64, out: cordis_graph::StrList&) {
    var raw: u8[>..] = [];
    hstr_get(ptr, len, raw);
    var s: i64 = 0;
    for i in 0..raw.len {
        if raw[i] == '\n' {
            cordis_graph::strlist_push(out, raw[s..i]);
            s = i + 1;
        }
    }
    if s < raw.len { cordis_graph::strlist_push(out, raw[s..raw.len]); }
}

fn app_select(app: u64, selection: const u8[:], lock_path: const u8[:]) -> i32 {
    var mpath: u8[>..] = [];
    var mtext: u8[>..] = [];
    var root:  u8[>..] = [];
    hstr_get(ffi::load_u64(app), ffi::load_i64(app + 8), mpath);
    hstr_get(ffi::load_u64(app + 16), ffi::load_i64(app + 24), mtext);
    hstr_get(ffi::load_u64(app + 32), ffi::load_i64(app + 40), root);

    var linked = cordis_graph::LinkedList {};
    var cat = cordis_graph::Catalog {};
    var graph = cordis_graph::Graph {};
    var ge = cordis_graph::GraphError {};
    if !cordis_graph::catalog_load_bytes(mpath[..], mtext[..], linked, cat, ge) ||
       !cordis_graph::catalog_resolve(cat, root[..], selection, graph, ge) ||
       !cordis_graph::graph_verify_lock(graph, lock_path, ge) {
        fail_ge(ge);
        return -1;
    }
    if ffi::load_u32(app + 144) != 0 {
        var cur_id: u8[>..] = [];
        hstr_get(ffi::load_u64(app + 64), ffi::load_i64(app + 72), cur_id);
        if cordis_graph::bytes_eq(cur_id[..], graph.identity[..]) { return 0; }
    }

    for i in 0..graph.providers.len {
        let p = graph.providers[i];
        let sname = cordis_graph::span_str(graph.pool[..], p.service);
        let supported = !p.linked &&
            (cordis_graph::bytes_eq(sname, STREAM_SERVICE) ||
             cordis_graph::bytes_eq(sname, POLICY_SERVICE));
        if !supported {
            var chain = cordis_graph::StrList {};
            cordis_graph::graph_dependency_chain(graph, sname, chain);
            fail_code("unsupported_service", str("the application host cannot activate ", sname)[..], chain);
            return -1;
        }
    }

    for i in 0..graph.providers.len {
        let p = graph.providers[i];
        let sname = cordis_graph::span_str(graph.pool[..], p.service);
        let art = cordis_graph::span_str(graph.pool[..], p.artifact);
        let dig = cordis_graph::span_str(graph.pool[..], p.digest);
        if !app_remember_artifact(app, art, dig, graph, sname) { return -1; }
    }

    if cordis_service::fault_inject("cordis.app.verify_fail") || !cordis_graph::graph_verify_inputs(graph, ge) {
        fail_ge(ge);
        return -1;
    }

    // Stage providers in activation order.
    var st_pol:    u64      = 0;
    var st_stream: u64      = 0;
    var pin_order: u64[>..] = [];

    fn rollback_staged() {
        var ri = pin_order.len - 1;
        while ri >= 0 {
            cordis_service::gen_release(pin_order[ri]);
            ri -= 1;
        }
    }

    for oi in 0..graph.activation_order.len {
        let sname = cordis_graph::span_str(graph.pool[..], graph.activation_order[oi]);
        let pidx = cordis_graph::graph_find_provider_idx(graph, sname);
        let p = graph.providers[pidx];
        var deps: u64[>..] = [];
        for ri in 0..p.req_len {
            let dname = cordis_graph::span_str(graph.pool[..], graph.reqs[p.req_off + ri].service);
            if cordis_graph::bytes_eq(dname, POLICY_SERVICE) { deps.push(st_pol); }
            else if cordis_graph::bytes_eq(dname, STREAM_SERVICE) { deps.push(st_stream); }
        }
        if cordis_graph::bytes_eq(sname, POLICY_SERVICE) {
            if !start_dynamic_gen(graph, sname, "TCP stream policy", "k_cordis_tcp_policy_v1",
                                  1, 32, 24, 0, deps[..], st_pol) {
                rollback_staged();
                return -1;
            }
            pin_order.push(st_pol);
        } else {
            if !start_dynamic_gen(graph, sname, "TCP stream", "k_cordis_tcp_stream_v1",
                                  1, 64, 24, 1, deps[..], st_stream) {
                rollback_staged();
                return -1;
            }
            pin_order.push(st_stream);
        }
    }

    if !cordis_graph::graph_verify_inputs(graph, ge) {
        fail_ge(ge);
        rollback_staged();
        return -1;
    }

    // Commit staged active state.
    var doc: u8[>..] = [];
    cordis_graph::graph_document(graph, doc);
    hstr_set(app + 48, app + 56, doc[..]);
    hstr_set(app + 64, app + 72, graph.identity[..]);
    let rpidx = cordis_graph::graph_find_provider_idx(graph, root[..]);
    hstr_set(app + 80, app + 88, cordis_graph::span_str(graph.pool[..], graph.providers[rpidx].id));
    var pc: u8[>..] = [];
    encode_chain(graph, POLICY_SERVICE, pc);
    hstr_set(app + 96, app + 104, pc[..]);

    let old_pol = ffi::load_u64(app + 112);
    let old_stream = ffi::load_u64(app + 120);
    ffi::store_u64(app + 112, st_pol);
    ffi::store_u64(app + 120, st_stream);
    ffi::store_u32(app + 144, 1);

    // Release old active handles in reverse dependency order (stream -> policy).
    cordis_service::gen_release(old_stream);
    cordis_service::gen_release(old_pol);
    1
}

fn app_destroy(app: u64) {
    if app == 0 { return; }
    cordis_service::gen_release(ffi::load_u64(app + 120));
    cordis_service::gen_release(ffi::load_u64(app + 112));
    let ap = ffi::load_u64(app + 128);
    let alen = ffi::load_i64(app + 136);
    for i in 0..alen {
        let base = ap + ((i * 32) as u64);
        ffi::free(ffi::load_u64(base));
        ffi::free(ffi::load_u64(base + 16));
    }
    ffi::free(ap);
    ffi::free(ffi::load_u64(app));
    ffi::free(ffi::load_u64(app + 16));
    ffi::free(ffi::load_u64(app + 32));
    ffi::free(ffi::load_u64(app + 48));
    ffi::free(ffi::load_u64(app + 64));
    ffi::free(ffi::load_u64(app + 80));
    ffi::free(ffi::load_u64(app + 96));
    ffi::free(app);
}

fn app_open_root(manifest: AppSlice, lock: AppSlice, root: const u8[:]) -> AppHandle {
    clear_thread_error();
    if cordis_service::fault_inject("cordis.app.oom") {
        set_thread_fallback();
        return AppHandle {};
    }
    var mpath: u8[>..] = [];
    var lpath: u8[>..] = [];
    if !read_required_text(manifest, "manifest path", mpath) ||
       !read_required_text(lock, "lock path", lpath) {
        return AppHandle {};
    }
    var abs_mp: u8[>..] = [];
    cordis_graph::abs_path(mpath[..], abs_mp);
    var mtext: u8[>..] = [];
    if stat_kind(abs_mp[..], true) != 1 || !read_file(abs_mp[..], mtext) {
        fail_simple("unreadable_manifest", str("cannot read Cordis manifest ", abs_mp[..])[..]);
        return AppHandle {};
    }
    // Validate startup catalog once at open.
    var linked = cordis_graph::LinkedList {};
    var cat = cordis_graph::Catalog {};
    var ge = cordis_graph::GraphError {};
    if !cordis_graph::catalog_load_bytes(abs_mp[..], mtext[..], linked, cat, ge) {
        fail_ge(ge);
        return AppHandle {};
    }
    let app = ffi::alloc(APP_STRUCT_BYTES);
    if app == 0 { return fail_oom_handle(); }
    hstr_set(app, app + 8, abs_mp[..]);
    hstr_set(app + 16, app + 24, mtext[..]);
    hstr_set(app + 32, app + 40, root);
    if app_select(app, "", lpath[..]) < 0 {
        app_destroy(app);
        return AppHandle {};
    }
    AppHandle { token: app }
}

// ---- Exported C ABI (extensions/cordis/src/application.h) -------------------

export raw "k_cordis_app_open_v1" fn app_open_v1(manifest: AppSlice, lock: AppSlice) -> AppHandle {
    app_open_root(manifest, lock, STREAM_SERVICE)
}

export raw "k_cordis_app_select_v1" fn app_select_v1(app: AppHandle, provider: AppSlice, lock: AppSlice) -> i32 {
    clear_thread_error();
    if cordis_service::fault_inject("cordis.app.oom") {
        set_thread_fallback();
        return -1;
    }
    if app.token == 0 {
        fail_simple("invalid_handle", "invalid Cordis application handle");
        return -1;
    }
    var pid:   u8[>..] = [];
    var lpath: u8[>..] = [];
    if !read_required_text(provider, "provider ID", pid) ||
       !read_required_text(lock, "lock path", lpath) {
        return -1;
    }
    app_select(app.token, pid[..], lpath[..])
}

export raw "k_cordis_app_close_v1" fn app_close_v1(app: AppHandle) {
    app_destroy(app.token);
}

export raw "k_cordis_app_ready_v1" fn app_ready_v1(app: AppHandle) -> i32 {
    if app.token != 0 { 1 } else { 0 }
}

export raw "k_cordis_app_error_v1" fn app_error_v1(out: AppSlice) -> i64 {
    let tid = ffi::thread_id();
    var text: u8[>..] = [];
    err_lock();
    for i in 0..g_err_slots.len {
        if g_err_slots[i].tid == tid {
            if g_err_slots[i].fallback {
                text.append(FALLBACK_ERR_JSON);
            } else if g_err_slots[i].ptr != 0 && g_err_slots[i].len > 0 {
                let _ = ffi::bytes(g_err_slots[i].ptr, g_err_slots[i].len, text);
            }
            break;
        }
    }
    err_unlock();
    copy_text(text[..], out)
}

export raw "k_cordis_app_graph_v1" fn app_graph_v1(app: AppHandle, out: AppSlice) -> i64 {
    if app.token == 0 { return 0; }
    var doc: u8[>..] = [];
    hstr_get(ffi::load_u64(app.token + 48), ffi::load_i64(app.token + 56), doc);
    copy_text(doc[..], out)
}

export raw "k_cordis_app_provider_v1" fn app_provider_v1(app: AppHandle, out: AppSlice) -> i64 {
    if app.token == 0 { return 0; }
    var pid: u8[>..] = [];
    hstr_get(ffi::load_u64(app.token + 80), ffi::load_i64(app.token + 88), pid);
    copy_text(pid[..], out)
}

export raw "k_cordis_app_reader_provider_v1" fn app_reader_provider_v1(reader: AppHandle, out: AppSlice) -> i64 {
    if reader.token == 0 { return 0; }
    var pid: u8[>..] = [];
    cordis_tcp::host_stream_provider_id(reader.token, pid);
    copy_text(pid[..], out)
}

export raw "k_cordis_app_adopt_v1" fn app_adopt_v1(app: AppHandle, socket: AppHandle, capacity: u32) -> AppHandle {
    clear_thread_error();
    let sock_valid = net::raw_valid(socket.token);
    if cordis_service::fault_inject("cordis.app.oom") {
        if sock_valid { net::raw_close(socket.token); }
        return fail_oom_handle();
    }
    if app.token == 0 || !sock_valid {
        if sock_valid { net::raw_close(socket.token); }
        fail_simple("invalid_handle", "expected a Cordis application and connected TCP socket");
        return AppHandle {};
    }
    let pol = ffi::load_u64(app.token + 112);
    if pol != 0 {
        let papi = cordis_service::gen_api(pol);
        let pst = cordis_service::gen_state(pol);
        let limit = call_policy_max(ffi::load_u64(papi + 24), pst);
        if capacity > limit {
            net::raw_close(socket.token);
            var chain = cordis_graph::StrList {};
            decode_chain(ffi::load_u64(app.token + 96), ffi::load_i64(app.token + 104), chain);
            fail_code("stream_capacity_denied",
                      str("Cordis TCP queue capacity ", capacity, " exceeds the selected policy limit ", limit)[..],
                      chain);
            return AppHandle {};
        }
    }
    let stream_ctrl = ffi::load_u64(app.token + 120);
    let reader = cordis_tcp::host_stream_open(stream_ctrl, socket.token, capacity);
    if reader == 0 {
        net::raw_close(socket.token);
        fail_simple("stream_open_failed", "Cordis could not adopt the TCP socket");
        return AppHandle {};
    }
    AppHandle { token: reader }
}

export raw "k_cordis_app_pump_v1" fn app_pump_v1(reader: AppHandle) -> AppHandle {
    clear_thread_error();
    if cordis_service::fault_inject("cordis.app.oom") { return fail_oom_handle(); }
    if reader.token == 0 {
        fail_simple("invalid_handle", "invalid Cordis stream reader");
        return AppHandle {};
    }
    let task = cordis_tcp::host_stream_pump(reader.token);
    if task == 0 {
        fail_simple("stream_pump_failed", "Cordis could not start a stream pump");
        return AppHandle {};
    }
    AppHandle { token: task }
}

export raw "k_cordis_app_reader_ready_v1" fn app_reader_ready_v1(reader: AppHandle) -> i32 {
    if reader.token != 0 { 1 } else { 0 }
}

export raw "k_cordis_app_task_ready_v1" fn app_task_ready_v1(task: AppHandle) -> i32 {
    if task.token != 0 { 1 } else { 0 }
}

export raw "k_cordis_app_take_v1" fn app_take_v1(reader: AppHandle, out: AppSlice) -> cordis_tcp::TcpStreamReadResult {
    cordis_tcp::host_stream_take(reader.token, out.data, out.len)
}

export raw "k_cordis_app_stats_v1" fn app_stats_v1(reader: AppHandle) -> cordis_tcp::TcpStreamStats {
    cordis_tcp::host_stream_stats(reader.token)
}

export raw "k_cordis_app_close_reader_v1" fn app_close_reader_v1(reader: AppHandle) {
    cordis_tcp::host_stream_close(reader.token);
}

export raw "k_cordis_app_discard_task_v1" fn app_discard_task_v1(task: AppHandle) {
    cordis_service::foreign_task_discard(task.token);
}
