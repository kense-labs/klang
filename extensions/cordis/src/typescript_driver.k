// Pure-K optional runner for a locked Cordis TypeScript project profile
// (replaces extensions/cordis/src/typescript_driver.cpp).

import std;
import os;
import ffi;
import cordis_qjs from "../pkg";

const USAGE: const u8[:] = "usage: k-cordis-ts --manifest FILE --lock FILE [--root DIRECTORY] ENTRY\n";

struct HeapSource {
    path_ptr: u64 = 0,
    path_len: u64 = 0,
    body_ptr: u64 = 0,
    body_len: u64 = 0,
}

struct AliasEntry {
    key_off: i64 = 0,
    key_len: i64 = 0,
    idx:     i64 = 0,
}

var g_root:       u8[>..]         = [];
var g_fe_gen:     u64             = 0;
var g_sources:    HeapSource[>..] = [];
var g_alias_pool: u8[>..]         = [];
var g_aliases:    AliasEntry[>..] = [];
var g_read_err:   u8[>..]         = [];
var g_host_err:   u8[>..]         = [];

fn cleanup_host() {
    for i in 0..g_sources.len {
        ffi::free(g_sources[i].path_ptr);
        ffi::free(g_sources[i].body_ptr);
    }
    g_sources.clear();
    g_alias_pool.clear();
    g_aliases.clear();
    g_read_err.clear();
    g_host_err.clear();
}

fn path_ext(p: const u8[:]) -> const u8[:] {
    var slash: i64 = -1;
    var dot:   i64 = -1;
    for i in 0..p.len {
        if p[i] == '/' || p[i] == '\\' {
            slash = i;
            dot = -1;
        } else if p[i] == '.' {
            dot = i;
        }
    }
    // Leading dot on basename (e.g. ".ts") has no extension per std::filesystem::path.
    if dot <= slash + 1 { return ""; }
    p[dot..p.len]
}

fn normalize_slashes(s: const u8[:], out: u8[>..]&) {
    out.clear();
    for i in 0..s.len {
        out.push(if s[i] == '\\' { '/' } else { s[i] });
    }
}

fn has_bad_chars(s: const u8[:]) -> bool {
    for i in 0..s.len {
        let c = s[i];
        if c == '\\' || c == ':' || c == '?' || c == '#' || c == 0 { return true; }
    }
    false
}

fn source_at(idx: i64) -> cordis_qjs::CordisSource {
    let s = g_sources[idx];
    cordis_qjs::CordisSource {
        path:     cordis_qjs::CordisText { data: s.path_ptr, size: s.path_len },
        contents: cordis_qjs::CordisText { data: s.body_ptr, size: s.body_len },
    }
}

fn find_alias(name: const u8[:]) -> i64 {
    for i in 0..g_aliases.len {
        let a = g_aliases[i];
        if cordis_graph::bytes_eq(g_alias_pool[a.key_off..(a.key_off + a.key_len)], name) {
            return a.idx;
        }
    }
    -1
}

fn add_alias(name: const u8[:], idx: i64) {
    if find_alias(name) >= 0 { return; }
    let off = g_alias_pool.len;
    g_alias_pool.append(name);
    g_aliases.push(AliasEntry { key_off: off, key_len: name.len, idx: idx });
}

fn dup_bytes(s: const u8[:]) -> u64 {
    let n = if s.len > 0 { s.len } else { 1 };
    let p = ffi::alloc(n);
    if p == 0 { return 0; }
    if s.len > 0 { let _ = ffi::write_bytes(p, s); }
    else { ffi::store_u8(p, 0); }
    p
}

fn open_module(name: const u8[:], out_src: cordis_qjs::CordisSource&, err: u8[>..]&) -> bool {
    err.clear();
    let hit = find_alias(name);
    if hit >= 0 {
        out_src = source_at(hit);
        return true;
    }
    if has_bad_chars(name) {
        err.append("invalid project module path: ");
        err.append(name);
        return false;
    }
    var rel: u8[>..] = [];
    cordis_qjs::lexically_normalize(name, rel);
    if rel.len == 0 || rel[0] == '/' ||
       (rel.len == 2 && rel[0] == '.' && rel[1] == '.') ||
       (rel.len >= 3 && rel[0] == '.' && rel[1] == '.' && rel[2] == '/') {
        err.append("module path leaves the project root: ");
        err.append(name);
        return false;
    }
    let ext = path_ext(rel[..]);
    let is_js = cordis_graph::bytes_eq(ext, ".js");
    let is_mjs = cordis_graph::bytes_eq(ext, ".mjs");
    if !cordis_graph::bytes_eq(ext, ".ts") && !cordis_graph::bytes_eq(ext, ".mts") && !is_js && !is_mjs {
        err.append("expected a .ts, .mts, .js or .mjs module: ");
        err.append(name);
        return false;
    }

    let cand1 = str(g_root[..], "/", rel[..]);
    var phys: u8[>..] = [];
    var ok_phys = realpath(cand1[..], phys);
    if !ok_phys && (is_js || is_mjs) && stat_kind(cand1[..], false) == 0 {
        let stem = rel[0..(rel.len - ext.len)];
        let alt_ext = if is_js { ".ts" } else { ".mts" };
        let cand2 = str(g_root[..], "/", stem, alt_ext);
        ok_phys = realpath(cand2[..], phys);
    }
    if !ok_phys {
        err.append("cannot load module ");
        err.append(name);
        return false;
    }

    var root_norm: u8[>..] = [];
    var phys_norm: u8[>..] = [];
    normalize_slashes(g_root[..], root_norm);
    normalize_slashes(phys[..], phys_norm);
    let prefix_ok = if root_norm.len == 1 && root_norm[0] == '/' {
        phys_norm.len > 1 && phys_norm[0] == '/'
    } else {
        phys_norm.len > root_norm.len + 1 &&
        cordis_graph::bytes_eq(phys_norm[0..root_norm.len], root_norm[..]) &&
        phys_norm[root_norm.len] == '/'
    };
    if !prefix_ok {
        err.append("module path leaves the project root: ");
        err.append(name);
        return false;
    }
    let local_off = if root_norm.len == 1 && root_norm[0] == '/' { 1 } else { root_norm.len + 1 };
    let local = phys_norm[local_off..phys_norm.len];

    let existing = find_alias(local);
    if existing >= 0 {
        add_alias(name, existing);
        out_src = source_at(existing);
        return true;
    }

    var body: u8[>..] = [];
    if stat_kind(phys[..], true) != 1 || !read_file(phys[..], body) {
        err.append("cannot read module ");
        err.append(name);
        return false;
    }
    let pp = if cordis_service::fault_inject("cordis.ts_drv.dup_oom") { 0 } else { dup_bytes(local) };
    let bp = dup_bytes(body[..]);
    if pp == 0 || bp == 0 {
        ffi::free(pp);
        ffi::free(bp);
        err.append("cannot read module ");
        err.append(name);
        return false;
    }
    let idx = g_sources.len;
    g_sources.push(HeapSource {
        path_ptr: pp,
        path_len: local.len as u64,
        body_ptr: bp,
        body_len: body.len as u64,
    });
    add_alias(local, idx);
    add_alias(name, idx);
    out_src = source_at(idx);
    true
}

export raw "k_ts_drv_read" fn drv_read(_opaque: u64, path: cordis_qjs::CordisText,
                                       out_src_ptr: u64, out_err_ptr: u64) -> i32 {
    var name: u8[>..] = [];
    cordis_qjs::cordis_text_read(path, name);
    var src = cordis_qjs::CordisSource {};
    if open_module(name[..], src, g_read_err) {
        ffi::store_u64(out_src_ptr, src.path.data);
        ffi::store_u64(out_src_ptr + 8, src.path.size);
        ffi::store_u64(out_src_ptr + 16, src.contents.data);
        ffi::store_u64(out_src_ptr + 24, src.contents.size);
        return 0;
    }
    let et = cordis_qjs::cordis_text_of(g_read_err[..]);
    ffi::store_u64(out_err_ptr, et.data);
    ffi::store_u64(out_err_ptr + 8, et.size);
    1
}

export raw "k_ts_drv_write" fn drv_write(_opaque: u64, stream: i32, text: cordis_qjs::CordisText) -> i32 {
    if stream != 1 && stream != 2 { return 0; }
    var buf: u8[>..] = [];
    cordis_qjs::cordis_text_read(text, buf);
    if stream == 1 {
        if buf.len > 0 { write_stdout(buf[..]); }
        flush_stdout();
    } else {
        if buf.len > 0 { write_stderr(buf[..]); }
        flush_stderr();
    }
    1
}

export raw "k_ts_drv_error" fn drv_error(_opaque: u64, text: cordis_qjs::CordisText) -> i32 {
    cordis_qjs::cordis_text_read(text, g_host_err);
    1
}

export raw "k_ts_drv_compile" fn drv_compile(_opaque: u64, mod_src: cordis_qjs::CordisSource,
                                             emit_cb: u64, sink: u64) -> i32 {
    let api = cordis_service::gen_api(g_fe_gen);
    let st = cordis_service::gen_state(g_fe_gen);
    if api == 0 { return 1; }
    let comp_fp = ffi::load_u64(api + 32);
    if comp_fp == 0 { return 1; }
    cordis_qjs::c_ts_compile(comp_fp, st, mod_src, emit_cb, sink)
}

fn fail_exit(msg: const u8[:]) {
    write_stderr(msg);
    if msg.len == 0 || msg[msg.len - 1] != '\n' { write_stderr("\n"); }
    flush_stderr();
    if g_fe_gen != 0 { cordis_service::gen_release(g_fe_gen); g_fe_gen = 0; }
    cleanup_host();
    exit(1);
}

fn main() {
    let av = args();
    if av.len == 2 && cordis_graph::bytes_eq(av[1], "--help") {
        write_stdout(USAGE);
        flush_stdout();
        exit(0);
    }

    var root_arg: u8[>..] = [];
    root_arg.append(".");
    var manifest:  u8[>..] = [];
    var lock_file: u8[>..] = [];
    var entry_arg: u8[>..] = [];
    var seen_root = false;
    var seen_manifest = false;
    var seen_lock = false;

    var i: i64 = 1;
    while i < av.len {
        let a = av[i];
        if cordis_graph::bytes_eq(a, "--root") && !seen_root && i + 1 < av.len && av[i + 1].len > 0 {
            root_arg.clear(); root_arg.append(av[i + 1]); seen_root = true; i += 2;
        } else if cordis_graph::bytes_eq(a, "--manifest") && !seen_manifest && i + 1 < av.len && av[i + 1].len > 0 {
            manifest.append(av[i + 1]); seen_manifest = true; i += 2;
        } else if cordis_graph::bytes_eq(a, "--lock") && !seen_lock && i + 1 < av.len && av[i + 1].len > 0 {
            lock_file.append(av[i + 1]); seen_lock = true; i += 2;
        } else if a.len > 0 && a[0] != '-' && entry_arg.len == 0 {
            entry_arg.append(a); i += 1;
        } else {
            fail_exit(USAGE);
        }
    }
    if entry_arg.len == 0 || manifest.len == 0 || lock_file.len == 0 { fail_exit(USAGE); }

    if !realpath(root_arg[..], g_root) {
        fail_exit(str("cannot open project root: ", root_arg[..])[..]);
    }
    if stat_kind(g_root[..], true) != 2 {
        fail_exit("the TypeScript project root must be a directory");
    }

    var linked = cordis_graph::LinkedList {};
    var cat = cordis_graph::Catalog {};
    var graph = cordis_graph::Graph {};
    var ge = cordis_graph::GraphError {};
    if !cordis_graph::catalog_load(manifest[..], linked, cat, ge) { fail_exit(ge.msg[..]); }
    if !cordis_graph::catalog_resolve(cat, "typescript-project", "", graph, ge) { fail_exit(ge.msg[..]); }
    if !cordis_graph::graph_verify_lock(graph, lock_file[..], ge) { fail_exit(ge.msg[..]); }
    if !cordis_graph::graph_verify_inputs(graph, ge) { fail_exit(ge.msg[..]); }

    let rt_idx = cordis_graph::graph_find_provider_idx(graph, "typescript-project");
    let fe_idx = cordis_graph::graph_find_provider_idx(graph, "typescript-frontend");
    var has_fe_req = false;
    if rt_idx >= 0 {
        let rt_n = graph.providers[rt_idx];
        for ri in 0..rt_n.req_len {
            let rq = graph.reqs[rt_n.req_off + ri];
            if cordis_graph::bytes_eq(cordis_graph::span_str(graph.pool[..], rq.service), "typescript-frontend") {
                has_fe_req = true;
            }
        }
    }
    if graph.providers.len != 2 || rt_idx < 0 || fe_idx < 0 || !has_fe_req {
        fail_exit("the TypeScript project ABI v1 requires a typescript-frontend dependency");
    }

    let fe_n = graph.providers[fe_idx];
    let rt_n = graph.providers[rt_idx];
    var comp_path: u8[>..] = [];
    var comp_dig:  u8[>..] = [];
    for ii in 0..fe_n.input_len {
        let inp = graph.inputs[fe_n.input_off + ii];
        if cordis_graph::bytes_eq(cordis_graph::span_str(graph.pool[..], inp.name), "compiler") {
            comp_path.append(cordis_graph::span_str(graph.pool[..], inp.path));
            comp_dig.append(cordis_graph::span_str(graph.pool[..], inp.digest));
        }
    }
    if comp_path.len == 0 { fail_exit("the TypeScript frontend requires a tracked compiler input"); }

    var compiler: u8[>..] = [];
    var cdig:     u8[>..] = [];
    if !read_file(comp_path[..], compiler) {
        fail_exit("cannot read the verified TypeScript compiler input");
    }
    cordis_graph::sha256_hex(compiler[..], cdig);
    if !cordis_graph::bytes_eq(cdig[..], comp_dig[..]) {
        fail_exit("cannot read the verified TypeScript compiler input");
    }

    var fe_h:  u64     = 0; var fe_api: u64 = 0; var fe_st: u64 = 0;
    var fe_sd: u8[>..] = []; var fe_sf: u8[>..] = []; var ser_err: u8[>..] = [];
    let fe_id = cordis_graph::span_str(graph.pool[..], fe_n.id);
    let fe_art = cordis_graph::span_str(graph.pool[..], fe_n.artifact);
    let fe_dig = cordis_graph::span_str(graph.pool[..], fe_n.digest);
    if cordis_service::load_and_start_provider(fe_art, fe_dig, "typescript-frontend",
                                               "k_cordis_typescript_frontend_v1", fe_id,
                                               1, 40, 24, fe_h, fe_api, fe_st, fe_sd, fe_sf, ser_err) != cordis_service::ERR_OK {
        fail_exit(ser_err[..]);
    }
    if cordis_service::fault_inject("cordis.ts_drv.fe_abi") || ffi::load_u64(fe_api + 32) == 0 {
        cordis_service::stop_and_close_provider(fe_h, fe_api, fe_st, fe_sd[..], fe_sf[..]);
        fail_exit(str("incompatible Cordis typescript-frontend ABI in ", fe_art)[..]);
    }
    let no_deps: u64[>..] = [];
    g_fe_gen = if cordis_service::fault_inject("cordis.ts_drv.fe_oom") { 0 } else {
        cordis_service::gen_new(fe_id, fe_h, fe_api, fe_st, fe_sd[..], fe_sf[..], no_deps[..])
    };
    if g_fe_gen == 0 {
        cordis_service::stop_and_close_provider(fe_h, fe_api, fe_st, fe_sd[..], fe_sf[..]);
        fail_exit("out of memory");
    }

    let cfg_fp = ffi::load_u64(fe_api + 24);
    if cordis_qjs::c_ts_configure(cfg_fp, fe_st, cordis_qjs::cordis_text_of(compiler[..]),
                                  c_fn_ptr(drv_error), 0) != 0 {
        let msg = if g_host_err.len > 0 { g_host_err[..] } else { "cannot initialize the TypeScript frontend" };
        fail_exit(msg);
    }

    var rt_h:  u64     = 0; var rt_api: u64 = 0; var rt_st: u64 = 0;
    var rt_sd: u8[>..] = []; var rt_sf: u8[>..] = [];
    let rt_id = cordis_graph::span_str(graph.pool[..], rt_n.id);
    let rt_art = cordis_graph::span_str(graph.pool[..], rt_n.artifact);
    let rt_dig = cordis_graph::span_str(graph.pool[..], rt_n.digest);
    if cordis_service::load_and_start_provider(rt_art, rt_dig, "typescript-project",
                                               "k_cordis_typescript_project_v1", rt_id,
                                               1, 32, 24, rt_h, rt_api, rt_st, rt_sd, rt_sf, ser_err) != cordis_service::ERR_OK {
        fail_exit(ser_err[..]);
    }
    var rt_deps: u64[>..] = [];
    rt_deps.push(g_fe_gen);
    let rt_gen = if cordis_service::fault_inject("cordis.ts_drv.rt_oom") { 0 } else {
        cordis_service::gen_new(rt_id, rt_h, rt_api, rt_st, rt_sd[..], rt_sf[..], rt_deps[..])
    };
    if rt_gen == 0 {
        cordis_service::stop_and_close_provider(rt_h, rt_api, rt_st, rt_sd[..], rt_sf[..]);
        fail_exit("out of memory");
    }

    if cordis_service::fault_inject("cordis.ts_drv.verify_fail") ||
       !cordis_graph::graph_verify_inputs(graph, ge) || !cordis_graph::graph_verify_lock(graph, lock_file[..], ge) {
        cordis_service::gen_release(rt_gen);
        fail_exit(ge.msg[..]);
    }

    let req = ffi::alloc(56);
    let et = cordis_qjs::cordis_text_of(entry_arg[..]);
    ffi::store_u64(req, et.data);
    ffi::store_u64(req + 8, et.size);
    ffi::store_u64(req + 16, 0);
    ffi::store_u64(req + 24, c_fn_ptr(drv_read));
    ffi::store_u64(req + 32, c_fn_ptr(drv_write));
    ffi::store_u64(req + 40, c_fn_ptr(drv_compile));
    ffi::store_u64(req + 48, c_fn_ptr(drv_error));
    let run_fp = ffi::load_u64(rt_api + 24);
    let rrc = cordis_qjs::c_ts_run(run_fp, rt_st, req);
    ffi::free(req);

    cordis_service::gen_release(rt_gen);
    cordis_service::gen_release(g_fe_gen);
    g_fe_gen = 0;

    if rrc != 0 {
        let msg = if g_host_err.len > 0 { g_host_err[..] } else { "the TypeScript project failed" };
        fail_exit(msg);
    }
    cleanup_host();
}
