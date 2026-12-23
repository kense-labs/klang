// Pure-K comprehensive unit test suite for Cordis application host,
// graph validation, TCP providers, and guest runtimes.

import std;
import os;
import ffi;
import net;
import cordis_host_pkg from "../pkg";

struct Handle { token: u64 = 0 }
struct Slice { data: u64 = 0, len: i64 = 0 }

// ---- Indirect C-ABI callers into libk_cordis_application --------------------

extern ptr fn c_app_open(fp: u64, m: Slice, l: Slice) -> Handle;
extern ptr fn c_app_select(fp: u64, app: Handle, p: Slice, l: Slice) -> i32;
extern ptr fn c_app_close(fp: u64, h: Handle);
extern ptr fn c_app_ready(fp: u64, h: Handle) -> i32;
extern ptr fn c_app_err(fp: u64, out: Slice) -> i64;
extern ptr fn c_app_text(fp: u64, h: Handle, out: Slice) -> i64;
extern ptr fn c_app_adopt(fp: u64, app: Handle, sock: Handle, cap: u32) -> Handle;
extern ptr fn c_app_handle1(fp: u64, h: Handle) -> Handle;
extern ptr fn c_app_take(fp: u64, r: Handle, out: Slice) -> cordis_tcp::TcpStreamReadResult;
extern ptr fn c_app_stats(fp: u64, r: Handle) -> cordis_tcp::TcpStreamStats;

extern ptr fn c_tcp_receive(fp: u64, st: u64, sock: u64) -> u64;
extern ptr fn c_guest_new(fp: u64) -> Handle;
extern ptr fn c_guest_valid(fp: u64, h: Handle) -> i32;
extern ptr fn c_guest_drop(fp: u64, h: Handle);
extern ptr fn c_guest_int(fp: u64, h: Handle, name: Slice, val: i64) -> i32;
extern ptr fn c_guest_slice(fp: u64, h: Handle, name: Slice, val: Slice, kind: i32) -> i32;
extern ptr fn c_guest_eval(fp: u64, h: Handle, code: Slice, file: Slice, line: i64, kind: i32) -> i32;
extern ptr fn c_guest_size(fp: u64, h: Handle) -> i64;
extern ptr fn c_guest_copy(fp: u64, h: Handle, out: Slice);

struct TsText {
    data: u64 = 0,
    size: u64 = 0,
}

struct TsSource {
    path:     TsText = TsText {},
    contents: TsText = TsText {},
}

extern ptr fn c_ts_configure(fp: u64, st: u64, compiler: TsText, err_cb: u64, sink: u64) -> i32;
extern ptr fn c_ts_compile(fp: u64, st: u64, mod_src: TsSource, emit_cb: u64, sink: u64) -> i32;
extern ptr fn c_ts_emit_mod(fp: u64, sink: u64, out_ptr: u64) -> i32;
extern ptr fn c_ts_run(fp: u64, st: u64, req_ptr: u64) -> i32;

struct AppSyms {
    open:            u64 = 0,
    select:          u64 = 0,
    close:           u64 = 0,
    ready:           u64 = 0,
    error:           u64 = 0,
    graph:           u64 = 0,
    provider:        u64 = 0,
    reader_provider: u64 = 0,
    adopt:           u64 = 0,
    pump:            u64 = 0,
    reader_ready:    u64 = 0,
    task_ready:      u64 = 0,
    take:            u64 = 0,
    stats:           u64 = 0,
    close_reader:    u64 = 0,
    discard_task:    u64 = 0,
}

var g_a = AppSyms {};

fn req(ok: bool, msg: const u8[:]) {
    if ok { return; }
    write_stderr("cordis_unit_test failed: ");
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

fn sl(s: const u8[:]) -> Slice {
    Slice { data: ffi::slice_ptr(s), len: s.len }
}

fn last_err(out: u8[>..]&) {
    out.clear();
    let n = c_app_err(g_a.error, Slice {});
    if n <= 0 { return; }
    let buf = ffi::alloc(n);
    let _ = c_app_err(g_a.error, Slice { data: buf, len: n });
    let _ = ffi::bytes(buf, n, out);
    ffi::free(buf);
}

fn copy_file_bin(src: const u8[:], dst: const u8[:]) {
    var b: u8[>..] = [];
    req(read_file(src, b), str("read_file failed: ", src)[..]);
    req(write_file(dst, b[..]), str("write_file failed: ", dst)[..]);
}

fn make_pair() -> u64, u64 {
    var port: u32 = 0;
    let lfd = net::raw_listen_loopback(0, 1, port);
    req(net::raw_valid(lfd) && port > 0, "pair listen");
    let cfd = net::raw_connect_loopback(port as i32);
    req(net::raw_valid(cfd), "pair connect");
    var sfd: u64 = 18446744073709551615;
    for k in 0..200 {
        var eintr: i32 = 0;
        if net::raw_poll(lfd, 1, 50, eintr) > 0 {
            var retry: i32 = 0;
            sfd = net::raw_accept(lfd, retry);
            if net::raw_valid(sfd) { break; }
        }
    }
    net::raw_close(lfd);
    req(net::raw_valid(sfd), "pair accept");
    let _ = net::raw_set_nonblock(sfd, false);
    return sfd, cfd;
}

fn recv_exact(fd: u64, dst: u64, n: i32) -> i32 {
    var got: i32 = 0;
    while got < n {
        var err: i32 = 0;
        let r = net::raw_recv(fd, dst + (got as u64), n - got, false, err);
        if r == -3 { continue; }
        if r <= 0 { return -1; }
        got += r;
    }
    got
}

fn resolve_doc(manifest: const u8[:], svc: const u8[:], prov: const u8[:], out: u8[>..]&) {
    var linked = cordis_graph::LinkedList {};
    var cat = cordis_graph::Catalog {};
    var g = cordis_graph::Graph {};
    var ge = cordis_graph::GraphError {};
    req(cordis_graph::catalog_load(manifest, linked, cat, ge), ge.msg[..]);
    req(cordis_graph::catalog_resolve(cat, svc, prov, g, ge), ge.msg[..]);
    cordis_graph::graph_document(g, out);
}

fn remove_tree(root: const u8[:]) {
    if stat_kind(root, false) == 0 { return; }
    var dirs = cordis_graph::StrList {};
    var order = cordis_graph::StrList {};
    cordis_graph::strlist_push(dirs, root);
    var head: i64 = 0;
    while head < dirs.items.len {
        let cur = cordis_graph::strlist_get(dirs, head);
        head += 1;
        let k = stat_kind(cur, false);
        if k == 2 {
            cordis_graph::strlist_push(order, cur);
            var lst: u8[>..] = [];
            if list_dir(cur, lst) {
                var s: i64 = 0;
                for i in 0..lst.len {
                    if lst[i] == '\n' {
                        if i > s { cordis_graph::strlist_push(dirs, str(cur, "/", lst[s..i])[..]); }
                        s = i + 1;
                    }
                }
                if s < lst.len { cordis_graph::strlist_push(dirs, str(cur, "/", lst[s..lst.len])[..]); }
            }
        } else if k != 0 {
            let _ = delete_file(cur);
        }
    }
    var i = order.items.len - 1;
    while i >= 0 {
        let _ = delete_dir(cordis_graph::strlist_get(order, i));
        i -= 1;
    }
}

export raw "k_ut_close_sock" fn close_sock_later(sfd: u64) {
    sleep_ms(20);
    net::raw_close(sfd);
}

fn test_application_host(tmp: const u8[:], diag_a: const u8[:], tcp_read_path: const u8[:]) {
    var em: u8[>..] = [];
    req(c_app_open(g_a.open, Slice {}, Slice {}).token == 0, "empty manifest");
    last_err(em);
    req(contains(em[..], "invalid_argument"), "invalid_argument err");

    var with_nul: u8[>..] = ['a', 0, 'b'];
    req(c_app_open(g_a.open, sl(with_nul[..]), sl("x")).token == 0, "NUL manifest");
    last_err(em);
    req(contains(em[..], "unexpected NUL"), "NUL err");

    req(c_app_select(g_a.select, Handle {}, sl("a"), sl("l")) == -1, "select null app");
    req(c_app_ready(g_a.ready, Handle {}) == 0, "ready null");
    req(c_app_text(g_a.graph, Handle {}, Slice {}) == 0, "graph null");
    req(c_app_text(g_a.provider, Handle {}, Slice {}) == 0, "provider null");
    req(c_app_text(g_a.reader_provider, Handle {}, Slice {}) == 0, "reader provider null");
    req(c_app_adopt(g_a.adopt, Handle {}, Handle {}, 4).token == 0, "adopt null");
    req(c_app_handle1(g_a.pump, Handle {}).token == 0, "pump null");
    req(c_app_take(g_a.take, Handle {}, Slice {}).status == cordis_tcp::TCP_STREAM_ERROR, "take null");
    req(c_app_stats(g_a.stats, Handle {}).submitted == 0, "stats null");
    req(c_app_ready(g_a.task_ready, Handle {}) == 0, "task ready null");
    c_app_close(g_a.discard_task, Handle {});

    if tcp_read_path.len == 0 { return; }

    let dir = str(tmp, "/tcp_host_app");
    let _ = make_dir(dir[..]);
    let prov1 = str(dir[..], "/stream_v1.lib");
    let prov2 = str(dir[..], "/stream_v2.lib");
    let diag_copy = str(dir[..], "/diag.lib");
    copy_file_bin(tcp_read_path, prov1[..]);
    copy_file_bin(tcp_read_path, prov2[..]);
    copy_file_bin(diag_a, diag_copy[..]);

    var doc: u8[>..] = [];

    // 1. Unsupported dep service
    let m_unsup = str(dir[..], "/m_unsup.json");
    let l_unsup = str(dir[..], "/m_unsup.lock");
    req(write_file(m_unsup[..], "{\"version\":2,\"selections\":{\"tcp.stream\":\"v1\"},\"providers\":{\"d1\":{\"service\":\"diagnostics\",\"version\":1,\"library\":\"diag.lib\"},\"v1\":{\"service\":\"tcp.stream\",\"version\":1,\"library\":\"stream_v1.lib\",\"requires\":{\"diagnostics\":{\"minVersion\":1,\"maxVersion\":1}}}}}"), "w");
    resolve_doc(m_unsup[..], "tcp.stream", "", doc);
    req(write_file(l_unsup[..], doc[..]), "w");
    req(c_app_open(g_a.open, sl(m_unsup[..]), sl(l_unsup[..])).token == 0, "unsupported dep fails");
    last_err(em);
    req(contains(em[..], "unsupported_service"), em[..]);

    // 2. Full working stream + hot swap v1 -> v2 + same graph select
    let m_ok = str(dir[..], "/m_ok.json");
    let l_v1 = str(dir[..], "/v1.lock");
    let l_v2 = str(dir[..], "/v2.lock");
    req(write_file(m_ok[..], "{\"version\":2,\"selections\":{\"tcp.stream\":\"v1\"},\"providers\":{\"v1\":{\"service\":\"tcp.stream\",\"version\":1,\"library\":\"stream_v1.lib\"},\"v2\":{\"service\":\"tcp.stream\",\"version\":2,\"library\":\"stream_v2.lib\"}}}"), "w");
    resolve_doc(m_ok[..], "tcp.stream", "v1", doc);
    req(write_file(l_v1[..], doc[..]), "w");
    resolve_doc(m_ok[..], "tcp.stream", "v2", doc);
    req(write_file(l_v2[..], doc[..]), "w");

    let app = c_app_open(g_a.open, sl(m_ok[..]), sl(l_v1[..]));
    last_err(em);
    req(c_app_ready(g_a.ready, app) == 1, str("open tcp stream ok: ", em[..])[..]);
    req(c_app_select(g_a.select, app, sl("v1"), sl(l_v1[..])) == 0, "same graph select -> 0");
    req(c_app_select(g_a.select, app, sl("v2"), sl(l_v2[..])) == 1, "hot swap v2 ok");

    // Fault-injection recovery on valid v1 manifest+lock before mutating prov1.
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.app.art_oom");
    req(c_app_open(g_a.open, sl(m_ok[..]), sl(l_v1[..])).token == 0, "art_oom fails");
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.app.incompat_abi");
    req(c_app_open(g_a.open, sl(m_ok[..]), sl(l_v1[..])).token == 0, "incompat_abi fails");
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.app.gen_oom");
    req(c_app_open(g_a.open, sl(m_ok[..]), sl(l_v1[..])).token == 0, "gen_oom fails");
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.app.verify_fail");
    req(c_app_open(g_a.open, sl(m_ok[..]), sl(l_v1[..])).token == 0, "verify_fail fails");
    let _ = unsetenv("K_TEST_FAULT_INJECT");

    // Reusing artifact path with different bytes -> changed_input
    req(write_file(prov1[..], "MODIFIED_BYTES"), "w");
    let l_v1_mod = str(dir[..], "/v1_mod.lock");
    resolve_doc(m_ok[..], "tcp.stream", "v1", doc);
    req(write_file(l_v1_mod[..], doc[..]), "w");
    req(c_app_select(g_a.select, app, sl("v1"), sl(l_v1_mod[..])) == -1, "reused artifact path fails");
    last_err(em);
    req(contains(em[..], "changed_input"), em[..]);

    // Invalid arguments & unreadable/bad manifest coverage
    req(c_app_open(g_a.open, sl(""), sl(l_v2[..])).token == 0, "empty manifest path fails");
    req(c_app_open(g_a.open, sl(str(dir[..], "/missing.json")[..]), sl(l_v2[..])).token == 0, "missing manifest fails");
    let bad_m = str(dir[..], "/bad_syntax.json");
    req(write_file(bad_m[..], "{not json"), "write bad_m");
    req(c_app_open(g_a.open, sl(bad_m[..]), sl(l_v2[..])).token == 0, "bad manifest fails");

    // Fault-injection OOM recovery across exported app entry points
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.app.oom");
    req(c_app_open(g_a.open, sl(m_ok[..]), sl(l_v2[..])).token == 0, "app oom fails");
    req(c_app_select(g_a.select, app, sl("v2"), sl(l_v2[..])) == -1, "select oom fails");
    req(c_app_adopt(g_a.adopt, app, Handle {}, 1).token == 0, "adopt oom fails");
    req(c_app_handle1(g_a.pump, Handle {}).token == 0, "pump oom fails");
    let _ = unsetenv("K_TEST_FAULT_INJECT");
    last_err(em);
    req(contains(em[..], "host_error"), em[..]);

    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.app.err_oom");
    req(c_app_open(g_a.open, sl(""), sl(l_v2[..])).token == 0, "err_oom fallback");
    let _ = unsetenv("K_TEST_FAULT_INJECT");

    c_app_close(g_a.close, app);
}

fn test_graph_validation(tmp: const u8[:], diag_a: const u8[:]) {
    let dir = str(tmp, "/graph_val");
    let _ = make_dir(dir[..]);
    let lib1 = str(dir[..], "/p1.lib");
    let lib2 = str(dir[..], "/p2.lib");
    let lib3 = str(dir[..], "/p3.lib");
    let lib4 = str(dir[..], "/p4.lib");
    let lib5 = str(dir[..], "/p5.lib");
    copy_file_bin(diag_a, lib1[..]);
    copy_file_bin(diag_a, lib2[..]);
    copy_file_bin(diag_a, lib3[..]);
    copy_file_bin(diag_a, lib4[..]);
    copy_file_bin(diag_a, lib5[..]);

    var linked = cordis_graph::LinkedList {};
    var cat = cordis_graph::Catalog {};
    var g = cordis_graph::Graph {};
    var ge = cordis_graph::GraphError {};

    req(!cordis_graph::catalog_load(str(dir[..], "/missing.json")[..], linked, cat, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "unreadable_manifest"), "missing manifest");

    let m_bad = str(dir[..], "/badjson.json");
    let _ = write_file(m_bad[..], "{not json");
    req(!cordis_graph::catalog_load(m_bad[..], linked, cat, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_manifest"), "bad json");

    let m_unk = str(dir[..], "/unk.json");
    let _ = write_file(m_unk[..], "{\"version\":2,\"bogus\":1,\"selections\":{},\"providers\":{}}");
    req(!cordis_graph::catalog_load(m_unk[..], linked, cat, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_manifest"), "unknown field");

    let m_empty = str(dir[..], "/empty_s.json");
    let _ = write_file(m_empty[..], "{\"version\":1,\"diagnostics\":\"a\",\"providers\":{\"a\":\"\"}}");
    req(!cordis_graph::catalog_load(m_empty[..], linked, cat, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_manifest"), "empty string");

    let m_ver0 = str(dir[..], "/ver0.json");
    let _ = write_file(m_ver0[..], "{\"version\":0,\"providers\":{}}");
    req(!cordis_graph::catalog_load(m_ver0[..], linked, cat, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_manifest"), "version 0");

    let m_id = str(dir[..], "/min.json");
    let _ = write_file(m_id[..], "{\"version\":2,\"selections\":{},\"providers\":{\"bad id!\":{\"service\":\"s\",\"version\":1,\"library\":\"p1.lib\"}}}");
    req(!cordis_graph::catalog_load(m_id[..], linked, cat, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_manifest"), "invalid provider id");

    let m_ok = str(dir[..], "/ok.json");
    let _ = write_file(m_ok[..], "{\"version\":2,\"selections\":{\"s\":\"a\"},\"providers\":{\"a\":{\"service\":\"s\",\"version\":1,\"library\":\"p1.lib\"}}}");
    var bad_lp = cordis_graph::LinkedList {};
    cordis_graph::linked_add(bad_lp, "", "s", 1, lib1[..]);
    req(!cordis_graph::catalog_load(m_ok[..], bad_lp, cat, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_manifest"), "invalid linked provider");

    let m_range = str(dir[..], "/range.json");
    let _ = write_file(m_range[..], "{\"version\":2,\"selections\":{\"a\":\"p1\"},\"providers\":{\"p1\":{\"service\":\"a\",\"version\":1,\"library\":\"p1.lib\",\"requires\":{\"b\":{\"minVersion\":5,\"maxVersion\":6}}},\"p2\":{\"service\":\"b\",\"version\":1,\"library\":\"p2.lib\"}}}");
    req(cordis_graph::catalog_load(m_range[..], linked, cat, ge), "load range");
    req(!cordis_graph::catalog_resolve(cat, "a", "", g, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "incompatible_version"), "range mismatch");

    let m_conf = str(dir[..], "/conflict.json");
    let _ = write_file(m_conf[..], "{\"version\":2,\"selections\":{\"root\":\"r\"},\"providers\":{\"r\":{\"service\":\"root\",\"version\":1,\"library\":\"p1.lib\",\"requires\":{\"left\":{\"minVersion\":1,\"maxVersion\":1},\"right\":{\"minVersion\":1,\"maxVersion\":1}}},\"l\":{\"service\":\"left\",\"version\":1,\"library\":\"p2.lib\",\"requires\":{\"leaf\":{\"minVersion\":1,\"maxVersion\":1}}},\"ri\":{\"service\":\"right\",\"version\":1,\"library\":\"p3.lib\",\"requires\":{\"leaf\":{\"minVersion\":2,\"maxVersion\":2}}},\"lf1\":{\"service\":\"leaf\",\"version\":1,\"library\":\"p4.lib\"},\"lf2\":{\"service\":\"leaf\",\"version\":2,\"library\":\"p5.lib\"}}}");
    req(cordis_graph::catalog_load(m_conf[..], linked, cat, ge), "load conflict");
    req(!cordis_graph::catalog_resolve(cat, "root", "", g, ge) &&
        cordis_graph::bytes_eq(ge.code[..], "conflicting_provider"), "diamond conflict");

    req(cordis_graph::catalog_load(m_ok[..], linked, cat, ge) &&
        cordis_graph::catalog_resolve(cat, "s", "", g, ge), "ok resolve");
    let lbv = str(dir[..], "/lock_bv.json");
    let _ = write_file(lbv[..], "{\"identity\":\"sha256:0\",\"graph\":{\"version\":2,\"root\":\"s\",\"nodes\":[]}}");
    req(!cordis_graph::graph_verify_lock(g, lbv[..], ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_lock"), "wrong lock version");

    let lbf = str(dir[..], "/lock_bf.json");
    let _ = write_file(lbf[..], "{\"identity\":\"sha256:0\",\"graph\":{\"version\":1,\"root\":\"s\",\"nodes\":[{\"x\":1.5}]}}");
    req(!cordis_graph::graph_verify_lock(g, lbf[..], ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_lock"), "lock float value");

    let lbb = str(dir[..], "/lock_bb.json");
    let _ = write_file(lbb[..], "{\"identity\":\"sha256:0\",\"graph\":{\"version\":1,\"root\":\"s\",\"nodes\":[{\"x\":true}]}}");
    req(!cordis_graph::graph_verify_lock(g, lbb[..], ge) &&
        cordis_graph::bytes_eq(ge.code[..], "invalid_lock"), "lock bool value");

    let lda = str(dir[..], "/lock_da.json");
    var doc: u8[>..] = [];
    cordis_graph::graph_document(g, doc);
    let _ = write_file(lda[..], doc[..]);
    let _ = write_file(lib1[..], "MUTATED_PROVIDER_BYTES");
    req(cordis_graph::catalog_load(m_ok[..], linked, cat, ge) &&
        cordis_graph::catalog_resolve(cat, "s", "", g, ge), "mut resolve");
    req(!cordis_graph::graph_verify_lock(g, lda[..], ge) &&
        cordis_graph::bytes_eq(ge.code[..], "stale_lock"), "lock diff artifact");
}

fn test_app_and_tcp(tmp: const u8[:], incompat: const u8[:], tcp_read_path: const u8[:]) {
    if tcp_read_path.len == 0 { return; }
    let dir = str(tmp, "/app_tcp");
    let _ = make_dir(dir[..]);
    let tcp_cp = str(dir[..], "/tcp.lib");
    let inc_cp = str(dir[..], "/inc.lib");
    copy_file_bin(tcp_read_path, tcp_cp[..]);
    copy_file_bin(incompat, inc_cp[..]);

    var doc: u8[>..] = [];
    var em:  u8[>..] = [];
    let m_inc = str(dir[..], "/inc.json");
    let l_inc = str(dir[..], "/inc.lock");
    let _ = write_file(m_inc[..], "{\"version\":2,\"selections\":{\"tcp.stream\":\"s\"},\"providers\":{\"s\":{\"service\":\"tcp.stream\",\"version\":1,\"library\":\"inc.lib\"}}}");
    resolve_doc(m_inc[..], "tcp.stream", "", doc);
    let _ = write_file(l_inc[..], doc[..]);
    req(c_app_open(g_a.open, sl(m_inc[..]), sl(l_inc[..])).token == 0, "incompat ABI fails");
    last_err(em);
    req(contains(em[..], "incompatible_abi") || contains(em[..], "activation_failed"), em[..]);

    // Policy provider failing start_dynamic_gen rolls back staged providers cleanly.
    let m_pol = str(dir[..], "/pol_bad.json");
    let l_pol = str(dir[..], "/pol_bad.lock");
    let _ = write_file(m_pol[..], "{\"version\":2,\"selections\":{\"tcp.stream\":\"s\",\"tcp.policy\":\"p\"},\"providers\":{\"s\":{\"service\":\"tcp.stream\",\"version\":1,\"library\":\"tcp.lib\",\"requires\":{\"tcp.policy\":{\"minVersion\":1,\"maxVersion\":1}}},\"p\":{\"service\":\"tcp.policy\",\"version\":1,\"library\":\"inc.lib\"}}}");
    resolve_doc(m_pol[..], "tcp.stream", "", doc);
    let _ = write_file(l_pol[..], doc[..]);
    req(c_app_open(g_a.open, sl(m_pol[..]), sl(l_pol[..])).token == 0, "bad policy provider fails");

    let m_tcp = str(dir[..], "/tcp.json");
    let l_tcp = str(dir[..], "/tcp.lock");
    let _ = write_file(m_tcp[..], "{\"version\":2,\"selections\":{\"tcp.stream\":\"s\"},\"providers\":{\"s\":{\"service\":\"tcp.stream\",\"version\":1,\"library\":\"tcp.lib\"}}}");
    resolve_doc(m_tcp[..], "tcp.stream", "", doc);
    let _ = write_file(l_tcp[..], doc[..]);
    let app = c_app_open(g_a.open, sl(m_tcp[..]), sl(l_tcp[..]));
    req(c_app_ready(g_a.ready, app) == 1, "open tcp app ok");
    let glen = c_app_text(g_a.graph, app, Slice {});
    req(glen > 0, "app graph len > 0");
    let gbuf = ffi::alloc(glen);
    req(c_app_text(g_a.graph, app, Slice { data: gbuf, len: glen }) == glen, "app graph copy");
    ffi::free(gbuf);
    req(c_app_text(g_a.provider, app, Slice {}) == 1, "app provider len == 1");

    let s0, c0 = make_pair();
    req(c_app_adopt(g_a.adopt, app, Handle { token: s0 }, 0).token == 0, "cap 0 fails");
    last_err(em);
    req(contains(em[..], "stream_open_failed"), em[..]);
    net::raw_close(c0);

    let s1, c1 = make_pair();
    let rdr = c_app_adopt(g_a.adopt, app, Handle { token: s1 }, 2);
    req(c_app_ready(g_a.reader_ready, rdr) == 1, "adopt ok");
    req(c_app_text(g_a.reader_provider, rdr, Slice {}) == 1, "reader provider");
    req(c_app_take(g_a.take, rdr, Slice {}).status == cordis_tcp::TCP_STREAM_ERROR, "take bad buf");
    let t1 = c_app_handle1(g_a.pump, rdr);
    req(c_app_ready(g_a.task_ready, t1) == 1, "first pump ok");
    req(c_app_handle1(g_a.pump, rdr).token == 0, "second pump fails");
    last_err(em);
    req(contains(em[..], "stream_pump_failed"), em[..]);
    c_app_close(g_a.discard_task, t1);
    c_app_close(g_a.close_reader, rdr);
    net::raw_close(c1);
    c_app_close(g_a.close, app);

    // Direct C ABI tests on libk_cordis_tcp_read
    let lh = ffi::dlopen(tcp_read_path);
    req(lh != 0, "dlopen tcp_read");
    let sapi = cordis_service::call_entry_v1(ffi::dlsym(lh, "k_cordis_tcp_stream_v1"));
    let rapi = cordis_service::call_entry_v1(ffi::dlsym(lh, "k_cordis_tcp_read_v1"));
    let st_slot = ffi::alloc(16);
    req(cordis_service::call_start_v1(ffi::load_u64(sapi + 8), st_slot) == 0 &&
        cordis_service::call_start_v1(ffi::load_u64(rapi + 8), st_slot + 8) == 0, "tcp api start");
    let sst = ffi::load_u64(st_slot);
    let rst = ffi::load_u64(st_slot + 8);
    ffi::free(st_slot);

    let s_open = ffi::load_u64(sapi + 24);
    let s_pump = ffi::load_u64(sapi + 32);
    let s_take = ffi::load_u64(sapi + 40);
    let s_close = ffi::load_u64(sapi + 56);
    let r_recv = ffi::load_u64(rapi + 24);

    req(cordis_tcp::call_stream_open(s_open, sst, 18446744073709551615, 1) == 0, "invalid token");
    let s2, c2 = make_pair();
    req(cordis_tcp::call_stream_open(s_open, sst, s2, 0) == 0, "cap 0");
    req(cordis_tcp::call_stream_open(s_open, sst, s2, cordis_tcp::TCP_STREAM_MAX_CAPACITY + 1) == 0, "cap > max");

    let st2 = cordis_tcp::call_stream_open(s_open, sst, s2, 2);
    req(st2 != 0, "open_stream ok");
    req(cordis_tcp::call_stream_take(s_take, sst, st2, 0, 0).status == cordis_tcp::TCP_STREAM_ERROR, "take null buf");
    let ft2 = cordis_tcp::call_stream_pump(s_pump, sst, st2);
    req(ft2 != 0 && cordis_tcp::call_stream_pump(s_pump, sst, st2) == 0, "double pump null");
    cordis_tcp::call_stream_close(s_close, sst, st2);
    cordis_service::call_ft_finish(ffi::load_u64(ft2 + 48), ffi::load_u64(ft2 + 16), cordis_service::TASK_FAILED, false);
    net::raw_close(c2);

    // Bad fd stream error
    let s3, c3 = make_pair();
    net::raw_close(s3);
    net::raw_close(c3);
    let st_err = cordis_tcp::call_stream_open(s_open, sst, s3, 2);
    req(st_err != 0, "open_stream closed fd");
    let ft_err = cordis_tcp::call_stream_pump(s_pump, sst, st_err);
    let res_buf = ffi::alloc(16);
    var p = cordis_service::TASK_POLL_PENDING;
    for k in 0..100 {
        if p != cordis_service::TASK_POLL_PENDING { break; }
        p = cordis_service::call_ft_poll(ffi::load_u64(ft_err + 24), ffi::load_u64(ft_err + 16), res_buf);
        if p == cordis_service::TASK_POLL_PENDING { sleep_ms(5); }
    }
    req(p == cordis_service::TASK_POLL_READY && ffi::load_i32(res_buf) == cordis_tcp::TCP_STREAM_ERROR, "stream bad fd error");
    cordis_service::call_ft_finish(ffi::load_u64(ft_err + 48), ffi::load_u64(ft_err + 16), cordis_service::TASK_SUCCEEDED, true);
    cordis_tcp::call_stream_close(s_close, sst, st_err);

    // tcp_read invalid token, cancel before start, bad fd, clean EOF
    req(c_tcp_receive(r_recv, rst, 18446744073709551615) == 0, "tcp_read invalid token");
    let s4, c4 = make_pair();
    let rt_c = c_tcp_receive(r_recv, rst, s4);
    req(rt_c != 0 && cordis_service::call_ft_drain(ffi::load_u64(rt_c + 40), ffi::load_u64(rt_c + 16)), "drain before start");
    cordis_service::call_ft_cancel(ffi::load_u64(rt_c + 32), ffi::load_u64(rt_c + 16));
    cordis_service::call_ft_finish(ffi::load_u64(rt_c + 48), ffi::load_u64(rt_c + 16), cordis_service::TASK_CANCELLED, false);
    net::raw_close(c4);

    let s5, c5 = make_pair();
    net::raw_close(s5);
    net::raw_close(c5);
    let rt_e = c_tcp_receive(r_recv, rst, s5);
    p = cordis_service::TASK_POLL_PENDING;
    for k in 0..100 {
        if p != cordis_service::TASK_POLL_PENDING { break; }
        p = cordis_service::call_ft_poll(ffi::load_u64(rt_e + 24), ffi::load_u64(rt_e + 16), res_buf);
        if p == cordis_service::TASK_POLL_PENDING { sleep_ms(5); }
    }
    req(p == cordis_service::TASK_POLL_READY && ffi::load_i32(res_buf) == cordis_tcp::TCP_READ_ERROR, "tcp_read bad fd error");
    cordis_service::call_ft_finish(ffi::load_u64(rt_e + 48), ffi::load_u64(rt_e + 16), cordis_service::TASK_SUCCEEDED, true);

    let se, ce = make_pair();
    let rt_eof = c_tcp_receive(r_recv, rst, se);
    let eth = ffi::thread_spawn_raw(c_fn_ptr(close_sock_later), ce);
    p = cordis_service::TASK_POLL_PENDING;
    for k in 0..200 {
        if p != cordis_service::TASK_POLL_PENDING { break; }
        p = cordis_service::call_ft_poll(ffi::load_u64(rt_eof + 24), ffi::load_u64(rt_eof + 16), res_buf);
        if p == cordis_service::TASK_POLL_PENDING { sleep_ms(5); }
    }
    ffi::thread_join_raw(eth);
    req(p == cordis_service::TASK_POLL_READY && ffi::load_i32(res_buf) == cordis_tcp::TCP_READ_EOF, "tcp_read clean EOF");
    cordis_service::call_ft_finish(ffi::load_u64(rt_eof + 48), ffi::load_u64(rt_eof + 16), cordis_service::TASK_SUCCEEDED, true);

    // Fault-injection recovery for tcp_stream & tcp_read
    let s6, c6 = make_pair();
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.tcp_stream.alloc_fail");
    req(cordis_tcp::call_stream_open(s_open, sst, s6, 2) == 0, "tcp_stream alloc_fail");
    let _ = unsetenv("K_TEST_FAULT_INJECT");
    let st_tf = cordis_tcp::call_stream_open(s_open, sst, s6, 2);
    let ft_tf = cordis_tcp::call_stream_pump(s_pump, sst, st_tf);
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.tcp_stream.thread_fail");
    req(cordis_service::call_ft_poll(ffi::load_u64(ft_tf + 24), ffi::load_u64(ft_tf + 16), res_buf) == cordis_service::TASK_POLL_READY &&
        ffi::load_i32(res_buf) == cordis_tcp::TCP_STREAM_ERROR, "tcp_stream thread_fail");
    let _ = unsetenv("K_TEST_FAULT_INJECT");
    cordis_service::call_ft_finish(ffi::load_u64(ft_tf + 48), ffi::load_u64(ft_tf + 16), cordis_service::TASK_SUCCEEDED, true);
    cordis_tcp::call_stream_close(s_close, sst, st_tf);
    net::raw_close(c6);

    let s7, c7 = make_pair();
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.tcp_read.alloc_fail");
    req(c_tcp_receive(r_recv, rst, s7) == 0, "tcp_read alloc_fail");
    let _ = unsetenv("K_TEST_FAULT_INJECT");
    let rt_tf = c_tcp_receive(r_recv, rst, s7);
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.tcp_read.thread_fail");
    req(cordis_service::call_ft_poll(ffi::load_u64(rt_tf + 24), ffi::load_u64(rt_tf + 16), res_buf) == cordis_service::TASK_POLL_ERROR,
        "tcp_read thread_fail");
    let _ = unsetenv("K_TEST_FAULT_INJECT");
    cordis_service::call_ft_finish(ffi::load_u64(rt_tf + 48), ffi::load_u64(rt_tf + 16), cordis_service::TASK_FAILED, true);
    net::raw_close(c7);

    ffi::free(res_buf);
    cordis_service::call_stop_v1(ffi::load_u64(sapi + 16), sst);
    cordis_service::call_stop_v1(ffi::load_u64(rapi + 16), rst);
    ffi::dlclose(lh);
}

fn test_guest_runtimes(py_rt: const u8[:], ts_rt: const u8[:]) {
    if py_rt.len > 0 {
        let lh = ffi::dlopen(py_rt);
        req(lh != 0, "dlopen py_rt");
        let f_new = ffi::dlsym(lh, "k_cordis_python_new_v1");
        let f_val = ffi::dlsym(lh, "k_cordis_python_valid_v1");
        let f_drp = ffi::dlsym(lh, "k_cordis_python_drop_v1");
        let f_int = ffi::dlsym(lh, "k_cordis_python_integer_v1");
        let f_slc = ffi::dlsym(lh, "k_cordis_python_slice_v1");
        let f_evl = ffi::dlsym(lh, "k_cordis_python_eval_v1");
        let f_sz = ffi::dlsym(lh, "k_cordis_python_result_size_v1");
        let f_cpy = ffi::dlsym(lh, "k_cordis_python_result_copy_v1");
        req(c_guest_valid(f_val, Handle {}) == 0, "py invalid handle");
        req(c_guest_int(f_int, Handle {}, sl("x"), 1) == 0, "py int null");
        req(c_guest_slice(f_slc, Handle {}, sl("x"), sl("a"), 1) == 0, "py slice null");
        req(c_guest_eval(f_evl, Handle {}, sl("answer=1"), sl("f.py"), 1, 0) == -1, "py eval null");
        let h = c_guest_new(f_new);
        req(c_guest_valid(f_val, h) == 1, "py valid handle");
        req(c_guest_int(f_int, h, Slice { data: 0, len: 3 }, 1) == 0, "py bad slice");
        req(c_guest_slice(f_slc, h, sl("x"), sl("a"), 99) == 0, "py bad kind");
        req(c_guest_eval(f_evl, h, sl("answer = ("), sl("bad.py"), 1, 0) == 0, "py syntax err");
        req(c_guest_size(f_sz, h) > 0, "py syntax err text");
        // Exercise Python error fallback when traceback module is unavailable (python_runtime.k L54-60).
        let h_fb = c_guest_new(f_new);
        req(c_guest_eval(f_evl, h_fb, sl("import sys\nsys.modules['traceback'] = None\nraise RuntimeError('fb')\n"),
                         sl("fb.py"), 1, 0) == 0, "py traceback fallback");
        req(c_guest_size(f_sz, h_fb) > 0, "py fallback msg");
        req(c_guest_eval(f_evl, h_fb, sl("import sys\nsys.modules.pop('traceback', None)\nanswer = 1\n"),
                         sl("fb_restore.py"), 1, 0) == 1, "py traceback restore");
        // Exercise invalid UTF-8 TEXT input binding error (python_runtime.k L134).
        let bad_utf8: u8[2] = [0xff, 0xfe];
        req(c_guest_slice(f_slc, h_fb, sl("t"), Slice { data: ffi::slice_ptr(bad_utf8[..]), len: 2 }, 1) == 1, "py add bad utf8");
        req(c_guest_eval(f_evl, h_fb, sl("answer = 1"), sl("utf8.py"), 1, 0) == 0, "py bad utf8 text fails");
        c_guest_drop(f_drp, h_fb);
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.guest.oom");
        req(c_guest_int(f_int, h, sl("k"), 1) == 0 && c_guest_slice(f_slc, h, sl("k"), sl("v"), 1) == 0, "guest oom");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.py_rt.init_fail");
        req(c_guest_eval(f_evl, h, sl("answer = 1"), sl("i.py"), 1, 0) == 0, "py init_fail");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.py_rt.oom");
        req(c_guest_eval(f_evl, h, sl("answer = 1"), sl("o.py"), 1, 0) == -1, "py eval oom");
        let _ = unsetenv("K_TEST_FAULT_INJECT");
        c_guest_copy(f_cpy, h, Slice {});
        c_guest_drop(f_drp, h);
        ffi::dlclose(lh);
    }
    if ts_rt.len > 0 {
        let lh = ffi::dlopen(ts_rt);
        req(lh != 0, "dlopen ts_rt");
        let f_new = ffi::dlsym(lh, "k_cordis_typescript_new_v1");
        let f_val = ffi::dlsym(lh, "k_cordis_typescript_valid_v1");
        let f_drp = ffi::dlsym(lh, "k_cordis_typescript_drop_v1");
        let f_int = ffi::dlsym(lh, "k_cordis_typescript_integer_v1");
        let f_slc = ffi::dlsym(lh, "k_cordis_typescript_slice_v1");
        let f_evl = ffi::dlsym(lh, "k_cordis_typescript_eval_v1");
        let f_cpy = ffi::dlsym(lh, "k_cordis_typescript_result_copy_v1");
        req(c_guest_valid(f_val, Handle {}) == 0, "ts invalid handle");
        req(c_guest_eval(f_evl, Handle {}, sl("{}"), sl("f.ts"), 1, 0) == -1, "ts eval null");
        let h = c_guest_new(f_new);
        req(c_guest_valid(f_val, h) == 1, "ts valid handle");
        req(c_guest_int(f_int, h, Slice { data: 0, len: 2 }, 1) == 0, "ts bad slice");
        req(c_guest_slice(f_slc, h, sl("x"), sl("a"), 99) == 0, "ts bad kind");
        req(c_guest_eval(f_evl, h, sl("{}"), sl("f.ts"), 0, 0) == -1, "ts line 0");
        req(c_guest_eval(f_evl, h, sl("{}"), sl("f.ts"), 1, 99) == -1, "ts kind 99");
        req(c_guest_eval(f_evl, h, sl("{not json"), sl("f.ts"), 1, 0) == -1, "ts bad json");
        let getter_pkt = "{\"javascript\":\"Object.defineProperty(exports,'answer',{get(){throw new Error('get_boom');}});\",\"source_map\":\"{\\\"mappings\\\":\\\"\\\"}\"}";
        req(c_guest_eval(f_evl, h, sl(getter_pkt), sl("g.ts"), 1, 0) == 0, "ts throwing getter fails");
        let ok_pkt = "{\"javascript\":\"exports.answer = 1n;\",\"source_map\":\"{\\\"mappings\\\":\\\"\\\"}\"}";
        req(c_guest_int(f_int, h, sl("a"), 7) == 1, "ts add int");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_rt.no_ctx");
        req(c_guest_eval(f_evl, h, sl(ok_pkt), sl("f.ts"), 1, 0) == 0, "ts fault no_ctx");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_rt.def_exports");
        req(c_guest_eval(f_evl, h, sl(ok_pkt), sl("f.ts"), 1, 0) == 0, "ts fault def_exports");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_rt.def_input");
        req(c_guest_eval(f_evl, h, sl(ok_pkt), sl("f.ts"), 1, 0) == 0, "ts fault def_input");
        let _ = unsetenv("K_TEST_FAULT_INJECT");
        c_guest_copy(f_cpy, h, Slice {});
        c_guest_drop(f_drp, h);
        ffi::dlclose(lh);
    }
}

var g_ts_mode:      i32     = 0;
var g_ts_entry_src: u8[>..] = [];
var g_ts_dep_src:   u8[>..] = [];
var g_ts_last_err:  u8[>..] = [];

fn tx(s: const u8[:]) -> TsText {
    TsText { data: ffi::slice_ptr(s), size: s.len as u64 }
}

export raw "k_ut_ts_read" fn ut_ts_read(_opq: u64, path: TsText, out_src: u64, _out_err: u64) -> i32 {
    var p: u8[>..] = [];
    if path.data != 0 && path.size > 0 { let _ = ffi::bytes(path.data, path.size as i64, p); }
    if g_ts_mode == 5 { return 1; }
    if g_ts_mode == 3 && !cordis_graph::bytes_eq(p[..], "entry.mjs") { return 1; }
    if cordis_graph::bytes_eq(p[..], "entry.ts") || cordis_graph::bytes_eq(p[..], "entry.mjs") {
        let bt = tx(g_ts_entry_src[..]);
        ffi::store_u64(out_src, path.data);
        ffi::store_u64(out_src + 8, path.size);
        ffi::store_u64(out_src + 16, bt.data);
        ffi::store_u64(out_src + 24, bt.size);
        return 0;
    }
    let dt = tx("dep.ts");
    let bt = tx(g_ts_dep_src[..]);
    ffi::store_u64(out_src, dt.data);
    ffi::store_u64(out_src + 8, dt.size);
    ffi::store_u64(out_src + 16, bt.data);
    ffi::store_u64(out_src + 24, bt.size);
    0
}

export raw "k_ut_ts_write" fn ut_ts_write(_opq: u64, _stream: i32, _text: TsText) -> i32 {
    if g_ts_mode == 1 { 0 } else { 1 }
}

export raw "k_ut_ts_compile" fn ut_ts_compile(_opq: u64, _mod: TsSource, emit_cb: u64, sink: u64) -> i32 {
    if g_ts_mode == 0 || g_ts_mode == 4 { return 1; }
    let rec = ffi::alloc(48);
    let jt = tx("export const x = 1;");
    let mt = tx("{\"mappings\":\"\"}");
    ffi::store_u64(rec, jt.data); ffi::store_u64(rec + 8, jt.size);
    ffi::store_u64(rec + 16, mt.data); ffi::store_u64(rec + 24, mt.size);
    ffi::store_u64(rec + 32, 0); ffi::store_u64(rec + 40, 0);
    if g_ts_mode == 6 {
        let r1 = c_ts_emit_mod(emit_cb, sink, rec);
        let r2 = c_ts_emit_mod(emit_cb, sink, rec);
        ffi::free(rec);
        return if r1 != 0 && r2 == 0 { 0 } else { 1 };
    }
    let ok = c_ts_emit_mod(emit_cb, sink, rec);
    ffi::free(rec);
    if ok != 0 { 0 } else { 1 }
}

export raw "k_ut_ts_error" fn ut_ts_error(_opq: u64, text: TsText) -> i32 {
    g_ts_last_err.clear();
    if text.data != 0 && text.size > 0 { let _ = ffi::bytes(text.data, text.size as i64, g_ts_last_err); }
    1
}

export raw "k_ut_ts_noop_err" fn ut_ts_noop_err(_opq: u64, _text: TsText) -> i32 { 1 }
export raw "k_ut_ts_fail_emit" fn ut_ts_fail_emit(_opq: u64, _res: u64) -> i32 { 0 }

fn test_ts_project_and_frontend(ts_proj: const u8[:], ts_fe: const u8[:]) {
    if ts_proj.len > 0 {
        let lh = ffi::dlopen(ts_proj);
        req(lh != 0, "dlopen ts_proj");
        let api = cordis_service::call_entry_v1(ffi::dlsym(lh, "k_cordis_typescript_project_v1"));
        req(api != 0, "ts_proj api");
        let st_slot = ffi::alloc(8);
        req(cordis_service::call_start_v1(ffi::load_u64(api + 8), st_slot) == 0, "ts_proj start");
        let st = ffi::load_u64(st_slot);
        ffi::free(st_slot);
        let run_fp = ffi::load_u64(api + 24);

        fn run_case(mode: i32, entry_name: const u8[:], src: const u8[:], expect_fail: bool, want: const u8[:]) {
            g_ts_mode = mode;
            g_ts_entry_src.clear(); g_ts_entry_src.append(src);
            g_ts_dep_src.clear(); g_ts_dep_src.append("export const y = 2;");
            g_ts_last_err.clear();
            let req_p = ffi::alloc(56);
            let et = tx(entry_name);
            ffi::store_u64(req_p, et.data); ffi::store_u64(req_p + 8, et.size);
            ffi::store_u64(req_p + 16, 0);
            ffi::store_u64(req_p + 24, c_fn_ptr(ut_ts_read));
            ffi::store_u64(req_p + 32, c_fn_ptr(ut_ts_write));
            ffi::store_u64(req_p + 40, c_fn_ptr(ut_ts_compile));
            ffi::store_u64(req_p + 48, c_fn_ptr(ut_ts_error));
            let rc = c_ts_run(run_fp, st, req_p);
            ffi::free(req_p);
            if expect_fail {
                req(rc != 0, str("expected fail mode ", mode)[..]);
                if want.len > 0 { req(contains(g_ts_last_err[..], want), g_ts_last_err[..]); }
            } else {
                req(rc == 0, str("expected ok mode ", mode, ": ", g_ts_last_err[..])[..]);
            }
        }

        run_case(0, "entry.ts", "export const a = 1;", true, "frontend failed");
        run_case(1, "entry.mjs", "console.log('hi');", true, "cannot write console");
        run_case(3, "entry.mjs", "import './dep.ts';", true, "cannot read module");
        run_case(4, "entry.mjs", "import './dep.ts';", true, "frontend failed");
        run_case(5, "entry.mjs", "console.log('hi');", true, "cannot read module");
        run_case(6, "entry.ts", "export const a = 1;", false, "");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_proj.emit_oom");
        run_case(6, "entry.ts", "export const a = 1;", true, "frontend failed");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_proj.rej_oom");
        run_case(6, "entry.mjs", "Promise.reject(new Error('x'));", true, "cannot track");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_proj.read_oom");
        run_case(6, "entry.mjs", "console.log(1);", true, "cannot read module");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_proj.ctx_oom");
        run_case(6, "entry.mjs", "console.log(1);", true, "cannot create");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_proj.norm_not_in_use");
        run_case(6, "entry.mjs", "import './dep.ts';", true, "cannot resolve");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_proj.load_read_fail");
        run_case(6, "entry.mjs", "import './dep.ts';", true, "SyntaxError");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_proj.console_not_in_use");
        run_case(6, "entry.mjs", "console.log(1);", true, "cannot format console");
        let _ = unsetenv("K_TEST_FAULT_INJECT");

        cordis_service::call_stop_v1(ffi::load_u64(api + 16), st);
        ffi::dlclose(lh);
    }
    if ts_fe.len > 0 {
        let lh = ffi::dlopen(ts_fe);
        req(lh != 0, "dlopen ts_fe");
        let api = cordis_service::call_entry_v1(ffi::dlsym(lh, "k_cordis_typescript_frontend_v1"));
        req(api != 0, "ts_fe api");
        let st_slot = ffi::alloc(8);
        req(cordis_service::call_start_v1(ffi::load_u64(api + 8), st_slot) == 0, "ts_fe start");
        let st = ffi::load_u64(st_slot);
        ffi::free(st_slot);
        let cfg_fp = ffi::load_u64(api + 24);
        let cmp_fp = ffi::load_u64(api + 32);

        let ok_ts = "var ts = { ScriptTarget: { ES2022: 9 }, ModuleKind: { ESNext: 99, CommonJS: 1 }, DiagnosticCategory: { Error: 1 }, transpileModule() { return { diagnostics: [], outputText: 'x', sourceMapText: '{}' }; } };";
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_fe.cfg_oom");
        req(c_ts_configure(cfg_fp, st, tx(ok_ts), c_fn_ptr(ut_ts_noop_err), 0) != 0, "fe cfg oom");
        let _ = unsetenv("K_TEST_FAULT_INJECT");
        req(c_ts_configure(cfg_fp, st, tx(ok_ts), c_fn_ptr(ut_ts_noop_err), 0) == 0, "fe cfg mock ok");
        let mod_src = TsSource { path: tx("m.ts"), contents: tx("const x = 1;") };
        req(c_ts_compile(cmp_fp, st, mod_src, c_fn_ptr(ut_ts_fail_emit), 0) != 0, "fe compile fail emit");
        let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ts_fe.bad_json");
        req(c_ts_compile(cmp_fp, st, mod_src, c_fn_ptr(ut_ts_fail_emit), 0) != 0, "fe compile bad json");
        let _ = unsetenv("K_TEST_FAULT_INJECT");

        cordis_service::call_stop_v1(ffi::load_u64(api + 16), st);
        ffi::dlclose(lh);
    }
}

fn load_app_syms(app_lib_path: const u8[:]) -> u64 {
    let h = ffi::dlopen(app_lib_path);
    req(h != 0, str("cannot dlopen application library: ", app_lib_path)[..]);
    g_a.open = ffi::dlsym(h, "k_cordis_app_open_v1");
    g_a.select = ffi::dlsym(h, "k_cordis_app_select_v1");
    g_a.close = ffi::dlsym(h, "k_cordis_app_close_v1");
    g_a.ready = ffi::dlsym(h, "k_cordis_app_ready_v1");
    g_a.error = ffi::dlsym(h, "k_cordis_app_error_v1");
    g_a.graph = ffi::dlsym(h, "k_cordis_app_graph_v1");
    g_a.provider = ffi::dlsym(h, "k_cordis_app_provider_v1");
    g_a.reader_provider = ffi::dlsym(h, "k_cordis_app_reader_provider_v1");
    g_a.adopt = ffi::dlsym(h, "k_cordis_app_adopt_v1");
    g_a.pump = ffi::dlsym(h, "k_cordis_app_pump_v1");
    g_a.reader_ready = ffi::dlsym(h, "k_cordis_app_reader_ready_v1");
    g_a.task_ready = ffi::dlsym(h, "k_cordis_app_task_ready_v1");
    g_a.take = ffi::dlsym(h, "k_cordis_app_take_v1");
    g_a.stats = ffi::dlsym(h, "k_cordis_app_stats_v1");
    g_a.close_reader = ffi::dlsym(h, "k_cordis_app_close_reader_v1");
    g_a.discard_task = ffi::dlsym(h, "k_cordis_app_discard_task_v1");
    h
}

fn main() {
    let av = args();
    req(av.len >= 3 && av.len <= 10,
        "usage: k_cordis_unit_test <app_lib> <diag_a> [diag_failed] [diag_incompat] [tcp_read] [py_rt] [ts_rt] [ts_proj] [ts_fe]");
    let app_h = load_app_syms(av[1]);

    var tdir: u8[>..] = [];
    req(temp_dir(tdir), "temp_dir");
    let tmp = str(tdir[..], "/k_cordis_unit_", clock_ns(), "_", getpid());
    req(make_dir(tmp[..]), "create temp dir");

    var lmu_buf: u8[16] = [0; 16];
    let lmu_slot = (ffi::slice_ptr(lmu_buf[..]) + 7) & (~(7 as u64));
    let lmu1 = cordis_service::lazy_mutex(lmu_buf[..]);
    let lmu2 = cordis_service::lazy_mutex_init(lmu_slot);
    req(lmu1 != 0 && lmu1 == lmu2 && cordis_service::lazy_mutex(lmu_buf[..]) == lmu1, "lazy_mutex cas_lost");
    ffi::mutex_free(lmu1);
    let tcp_read = if av.len >= 6 { av[5] } else { "" };
    test_application_host(tmp[..], av[2], tcp_read);
    test_graph_validation(tmp[..], av[2]);
    if av.len >= 6 { test_app_and_tcp(tmp[..], av[4], av[5]); }
    let py_rt = if av.len >= 7 { av[6] } else { "" };
    let ts_rt = if av.len >= 8 { av[7] } else { "" };
    let ts_proj = if av.len >= 9 { av[8] } else { "" };
    let ts_fe = if av.len >= 10 { av[9] } else { "" };
    test_guest_runtimes(py_rt, ts_rt);
    test_ts_project_and_frontend(ts_proj, ts_fe);

    remove_tree(tmp[..]);
    ffi::dlclose(app_h);
    write_stdout("cordis_unit_test ok\n");
    flush_stdout();
}
