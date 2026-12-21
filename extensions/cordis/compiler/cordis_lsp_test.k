// Pure-K deterministic Cordis LSP diagnostics lifecycle test
// (replaces extensions/cordis/compiler/cordis_lsp_test.cpp).

import std;
import os;
import ffi;
import cordis_graph from "../pkg";

extern ptr fn call_dispatch(fp: u64, ctx: u64, op: i64,
                            a_ptr: u64, a_len: i64,
                            b_ptr: u64, b_len: i64,
                            rep_out: u64, rep_len_out: u64) -> i64;
extern ptr fn call_ext_free(fp: u64, p: u64);

var g_ext_free_fp: u64 = 0;

fn check(cond: bool, msg: const u8[:]) {
    if !cond {
        write_stderr(str("cordis_lsp_test FAIL: ", msg, "\n")[..]);
        exit(1);
    }
}

fn contains(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if hay[i + j] != needle[j] { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn dispatch(fp: u64, op: i64, a: const u8[:], b: const u8[:], rep: u8[>..]&) -> i64 {
    rep.clear();
    let rp = ffi::alloc(8);
    let rl = ffi::alloc(8);
    defer { ffi::free(rp); ffi::free(rl); }
    let rc = call_dispatch(fp, 0, op, ffi::slice_ptr(a), a.len, ffi::slice_ptr(b), b.len, rp, rl);
    let p = ffi::load_u64(rp);
    let n = ffi::load_u64(rl);
    if p != 0 {
        if n > 0 { let _ = ffi::bytes(p, n as! i64, rep); }
        if g_ext_free_fp != 0 { call_ext_free(g_ext_free_fp, p); }
    }
    rc
}

fn pack_sample_snap(prog_path: const u8[:], prog_text: const u8[:], out: u8[>..]&) {
    out.clear();
    // 1 source file
    out.append("1"); out.push(0);
    format(out, prog_path.len); out.push(0); out.append(prog_path);
    format(out, prog_text.len); out.push(0); out.append(prog_text);
    // 1 compiler diagnostic (error)
    out.append("1"); out.push(0);
    out.append("0"); out.push(0); // warning=0
    out.append("0"); out.push(0); // fileidx=0
    out.append("1"); out.push(0); // line=1
    out.append("19"); out.push(0); // col=19
    out.append("0"); out.push(0); // endline=0
    out.append("0"); out.push(0); // endcol=0
    let dm = "undeclared identifier: missing_value";
    format(out, dm.len); out.push(0); out.append(dm);
}

fn read_events(log_path: const u8[:], out: u8[>..]&) {
    out.clear();
    let _ = read_file(log_path, out);
}

fn main() {
    let av = args();
    check(av.len == 7, "usage: cordis_lsp_test EXT_LIB WORKDIR LIB_A LIB_B LIB_FAILED LIB_INCOMPATIBLE");
    let ext_lib = av[1];
    let workdir = av[2];
    let lib_a = av[3];
    let lib_b = av[4];
    let lib_failed = av[5];
    let lib_incompat = av[6];

    var log_path: u8[>..] = [];
    check(env("K_CORDIS_TEST_LOG", log_path) && log_path.len > 0, "missing K_CORDIS_TEST_LOG");
    let _ = delete_file(log_path[..]);

    let h = ffi::dlopen(ext_lib);
    if h == 0 {
        var e: u8[>..] = [];
        ffi::dlerror(e);
        check(false, str("cannot load ext lib: ", e[..])[..]);
    }
    defer ffi::dlclose(h);
    let fp = ffi::dlsym(h, "k_cordis_ext_dispatch");
    check(fp != 0, "missing k_cordis_ext_dispatch");
    g_ext_free_fp = ffi::dlsym(h, "k_cordis_ext_free");
    check(g_ext_free_fp != 0, "missing k_cordis_ext_free");

    // Write manifest v1
    let manifest = str(workdir, "/cordis-test.json");
    var mjson: u8[>..] = [];
    mjson.append("{\"version\":1,\"diagnostics\":\"a\",\"providers\":{");
    mjson.append("\"a\":");            cordis_graph::json_quote(mjson, lib_a);
    mjson.append(",\"b\":");           cordis_graph::json_quote(mjson, lib_b);
    mjson.append(",\"failed\":");      cordis_graph::json_quote(mjson, lib_failed);
    mjson.append(",\"incompatible\":"); cordis_graph::json_quote(mjson, lib_incompat);
    mjson.append(",\"missing\":\"./cordis-test-no-library\"}}");
    check(write_file(manifest[..], mjson[..]), "write manifest");

    // 1. Create LSP session (op 3)
    var opts: u8[>..] = [];
    opts.append("--cordis-manifest"); opts.push(0);
    opts.append(manifest[..]); opts.push(0);
    var rep: u8[>..] = [];
    check(dispatch(fp, 3, av[0], opts[..], rep) == 1, str("op 3 create session: ", rep[..])[..]);

    // Capabilities (op 0)
    check(dispatch(fp, 0, "", "", rep) == 1 && contains(rep[..], "klangCordisDiagnostics"), "op 0 caps");

    // 2. Inspect with provider A (op 2)
    let prog = str(workdir, "/cordis-test.k");
    let prog_text = "fn main() { print(missing_value); }\n";
    var snap: u8[>..] = [];
    pack_sample_snap(prog[..], prog_text, snap);
    check(dispatch(fp, 2, prog[..], snap[..], rep) == 1, "op 2 inspect A");
    check(contains(rep[..], "cordis/a") && contains(rep[..], "diagnostics from a") &&
          contains(rep[..], "observed compiler diagnostic"), str("inspect A output: ", rep[..])[..]);

    // 3. Pin provider A (op 20), switch to provider B -> A must NOT stop while pinned!
    let pin_a = dispatch(fp, 20, "", "", rep);
    check(pin_a > 0, "op 20 pin A");
    let rc_sel_b = dispatch(fp, 1, "klang/cordis/selectDiagnostics",
                            "{\"params\":{\"provider\":\"b\"}}", rep);
    check(rc_sel_b == 5 && contains(rep[..], "\"b\""), str("select b rc=", rc_sel_b)[..]);

    var ev: u8[>..] = [];
    read_events(log_path[..], ev);
    check(cordis_graph::bytes_eq(ev[..], "start a\nstart b\n"), str("events after select b: ", ev[..])[..]);

    // Call pinned A (op 21) -> still works!
    var pin_arg: u8[>..] = [];
    format(pin_arg, pin_a); pin_arg.push(0); pin_arg.append(prog[..]);
    check(dispatch(fp, 21, pin_arg[..], snap[..], rep) == 1 &&
          contains(rep[..], "diagnostics from a"), "op 21 pinned A inspect");

    // Call active B (op 2) -> returns B
    check(dispatch(fp, 2, prog[..], snap[..], rep) == 1 &&
          contains(rep[..], "cordis/b") && contains(rep[..], "diagnostics from b") &&
          !contains(rep[..], "diagnostics from a"), "op 2 inspect B");

    // Release pin A (op 22) -> now A stops!
    var unpin_arg: u8[>..] = [];
    format(unpin_arg, pin_a);
    check(dispatch(fp, 22, unpin_arg[..], "", rep) == 1, "op 22 unpin A");
    read_events(log_path[..], ev);
    check(cordis_graph::bytes_eq(ev[..], "start a\nstart b\nstop a\n"), str("events after unpin A: ", ev[..])[..]);

    // 4. Failed / incompatible / missing / invalid selections must roll back cleanly
    let bad_ids = ["failed", "incompatible", "missing", "/not/an/allowed/provider"];
    for bi in 0..bad_ids.len {
        let req = str("{\"params\":{\"provider\":\"", bad_ids[bi], "\"}}");
        let rc = dispatch(fp, 1, "klang/cordis/selectDiagnostics", req[..], rep);
        check(rc == 2, str("bad provider should error: ", bad_ids[bi])[..]);
        check(dispatch(fp, 2, prog[..], snap[..], rep) == 1 &&
              contains(rep[..], "diagnostics from b"), str("rollback failed for ", bad_ids[bi])[..]);
    }
    read_events(log_path[..], ev);
    check(cordis_graph::bytes_eq(ev[..], "start a\nstart b\nstop a\nstart failed\nstop failed\n"),
          str("events after bad selections: ", ev[..])[..]);

    // 5. Switch to builtin -> stops B and disables inspector
    check(dispatch(fp, 1, "klang/cordis/selectDiagnostics", "{\"params\":{\"provider\":\"builtin\"}}", rep) == 5,
          "select builtin");
    check(dispatch(fp, 6, "", "", rep) == 0, "op 6 builtin has no external inspector");
    read_events(log_path[..], ev);
    check(cordis_graph::bytes_eq(ev[..], "start a\nstart b\nstop a\nstart failed\nstop failed\nstop b\n"),
          str("events after builtin: ", ev[..])[..]);

    // 6. Edge cases: same-provider no-op (dirty=0 -> rc=1), empty provider -32602, graph query, unknown method, reset
    check(dispatch(fp, 1, "klang/cordis/selectDiagnostics", "{\"params\":{\"provider\":\"builtin\"}}", rep) == 1,
          "same-provider no-op");
    check(dispatch(fp, 1, "klang/cordis/selectDiagnostics", "{\"params\":{\"provider\":\"\"}}", rep) == 2 &&
          contains(rep[..], "32602"), "empty provider -32602");
    check(dispatch(fp, 1, "klang/cordis/graph", "{}", rep) == 1 && contains(rep[..], "\"identity\""),
          "graph query");
    check(dispatch(fp, 1, "klang/cordis/unknown", "{}", rep) == 0, "unknown method returns 0");
    // Select provider "a" then call op 5 reset while g_lsp_gen >= 0 (covers cordis_compiler_ext.k:347)
    check(dispatch(fp, 1, "klang/cordis/selectDiagnostics", "{\"params\":{\"provider\":\"a\"}}", rep) == 5,
          "re-select a before reset");
    check(dispatch(fp, 5, "", "", rep) == 1, "op 5 reset");

    // 7. Missing manifest error
    var bad_opts: u8[>..] = [];
    bad_opts.append("--cordis-manifest"); bad_opts.push(0);
    bad_opts.append(workdir); bad_opts.append("/no-such-cordis-manifest.json"); bad_opts.push(0);
    check(dispatch(fp, 3, av[0], bad_opts[..], rep) == -2, "missing manifest error");

    // 8. Unsupported multi-service diagnostics graph
    let m2 = str(workdir, "/cordis-multi.json");
    var j2: u8[>..] = [];
    j2.append("{\"version\":2,\"selections\":{\"diagnostics\":\"a\"},\"providers\":{\"a\":{\"service\":\"diagnostics\",\"version\":1,\"library\":");
    cordis_graph::json_quote(j2, lib_a);
    j2.append(",\"requires\":{\"helper\":{\"minVersion\":1,\"maxVersion\":1}}},\"h\":{\"service\":\"helper\",\"version\":1,\"library\":");
    cordis_graph::json_quote(j2, lib_b);
    j2.append("}}}");
    check(write_file(m2[..], j2[..]), "write m2");
    var m2_opts: u8[>..] = [];
    m2_opts.append("--cordis-manifest"); m2_opts.push(0);
    m2_opts.append(m2[..]); m2_opts.push(0);
    check(dispatch(fp, 3, av[0], m2_opts[..], rep) == -2 &&
          contains(rep[..], "only activate the diagnostics service"), str("multi-service error: ", rep[..])[..]);
    let _ = delete_file(m2[..]);

    // 9. op 16 unknown compile flag + op 13 compile session with non-ASCII manifest path (escape_c_string octal path)
    var op16a: u8[>..] = [];
    op16a.append("compile"); op16a.push(0); op16a.append("1"); op16a.push(0);
    var op16b: u8[>..] = [];
    op16b.append("--unknown-flag"); op16b.push(0); op16b.append("x"); op16b.push(0);
    check(dispatch(fp, 16, op16a[..], op16b[..], rep) == 0, "op 16 unknown compile flag");

    let udir = str(workdir, "/caf\xc3\xa9");
    let _ = make_dir(udir[..]);
    let ulib = str(udir[..], "/diag_a.lib");
    var lib_bytes: u8[>..] = [];
    check(read_file(lib_a, lib_bytes) && write_file(ulib[..], lib_bytes[..]), "copy lib_a to utf8 dir");
    let um = str(udir[..], "/m.json");
    let ul = str(udir[..], "/m.lock");
    var umj: u8[>..] = [];
    umj.append("{\"version\":1,\"diagnostics\":\"a\xc3\xa9\",\"providers\":{\"a\xc3\xa9\":");
    cordis_graph::json_quote(umj, ulib[..]);
    umj.append("}}");
    check(write_file(um[..], umj[..]), "write utf8 manifest");
    var ucat = cordis_graph::Catalog {};
    var ug = cordis_graph::Graph {};
    var uge = cordis_graph::GraphError {};
    var ulink = cordis_graph::LinkedList {};
    cordis_graph::linked_add(ulink, "builtin", "diagnostics", 1, av[0]);
    check(cordis_graph::catalog_load(um[..], ulink, ucat, uge) &&
          cordis_graph::catalog_resolve(ucat, "diagnostics", "", ug, uge), "resolve utf8 a");
    var udoc: u8[>..] = [];
    cordis_graph::graph_document(ug, udoc);
    check(write_file(ul[..], udoc[..]), "write utf8 lock");
    var op13a: u8[>..] = [];
    op13a.append("check"); op13a.push(0); op13a.append("0"); op13a.push(0); op13a.append(av[0]); op13a.push(0);
    var op13b: u8[>..] = [];
    op13b.append("--cordis-manifest"); op13b.push(0); op13b.append(um[..]); op13b.push(0);
    op13b.append("--cordis-lock"); op13b.push(0); op13b.append(ul[..]); op13b.push(0);
    check(dispatch(fp, 13, op13a[..], op13b[..], rep) == 1 && contains(rep[..], "k_cordis_build_graph"), "op 13 utf8 compile session");
    check(dispatch(fp, 15, "", "", rep) == 1, "op 15 reset compile session");

    // Fault-injection recovery for cordis_compiler_ext.k reply_oom & verify_fail paths
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ext.verify_fail");
    check(dispatch(fp, 13, op13a[..], op13b[..], rep) == -2, "op 13 verify_fail");
    let _ = setenv("K_TEST_FAULT_INJECT", "cordis.ext.reply_oom");
    var op16g: u8[>..] = [];
    op16g.append("lsp"); op16g.push(0); op16g.append("0"); op16g.push(0);
    var op16gb: u8[>..] = [];
    op16gb.append("--cordis-graph"); op16gb.push(0);
    check(dispatch(fp, 16, op16g[..], op16gb[..], rep) == 1 && rep.len == 0, "op 16 reply_oom");
    let _ = unsetenv("K_TEST_FAULT_INJECT");

    let _ = delete_file(um[..]);
    let _ = delete_file(ul[..]);
    let _ = delete_file(ulib[..]);
    let _ = delete_dir(udir[..]);

    write_stdout("cordis_lsp_test: ALL PASS\n");
}
