// Pure-K Cordis frontend service for TypeScript project modules
// (replaces extensions/cordis/src/typescript_frontend.cpp).

namespace typescript_frontend;

import std;
import os;
import ffi;
import json;
import cordis_qjs from "../pkg";

fn located_error(path: const u8[:], source: const u8[:], offset: i64, err: const u8[:], out: u8[>..]&) {
    var line: i64 = 1;
    var col:  i64 = 1;
    let lim = if offset < source.len { offset } else { source.len };
    for i in 0..lim {
        if source[i] == '\n' {
            line += 1;
            col = 1;
        } else {
            col += 1;
        }
    }
    out.clear();
    out.append(path);
    out.push(':');
    format(out, line);
    out.push(':');
    format(out, col);
    out.append(": TypeScript: ");
    out.append(err);
}

fn emit_compiled(emit_cb: u64, sink: u64, js: const u8[:], sm: const u8[:], err: const u8[:]) -> i32 {
    let rec = ffi::alloc(48);
    if rec == 0 { return 1; }
    let jst = cordis_qjs::cordis_text_of(js);
    let smt = cordis_qjs::cordis_text_of(sm);
    let ert = cordis_qjs::cordis_text_of(err);
    ffi::store_u64(rec, jst.data);
    ffi::store_u64(rec + 8, jst.size);
    ffi::store_u64(rec + 16, smt.data);
    ffi::store_u64(rec + 24, smt.size);
    ffi::store_u64(rec + 32, ert.data);
    ffi::store_u64(rec + 40, ert.size);
    let ok = cordis_qjs::c_ts_emit_module(emit_cb, sink, rec);
    ffi::free(rec);
    if ok != 0 { 0 } else { 1 }
}

export raw "k_ts_fe_start" fn ts_fe_start(out_st: u64) -> i32 {
    let t = cordis_qjs::transpiler_new();
    if out_st != 0 { ffi::store_u64(out_st, t); }
    if t != 0 { 0 } else { 1 }
}

export raw "k_ts_fe_stop" fn ts_fe_stop(st: u64) {
    cordis_qjs::transpiler_free(st);
}

export raw "k_ts_fe_configure" fn ts_fe_configure(st: u64, compiler: cordis_qjs::CordisText,
                                                  err_cb: u64, sink: u64) -> i32 {
    if cordis_service::fault_inject("cordis.ts_fe.cfg_oom") {
        let _ = cordis_qjs::c_ts_emit_text(err_cb, sink, cordis_qjs::cordis_text_of("cannot initialize the TypeScript frontend"));
        return 1;
    }
    var src: u8[>..] = [];
    cordis_qjs::cordis_text_read(compiler, src);
    var err: u8[>..] = [];
    if !cordis_qjs::transpiler_load(st, src[..], err) {
        let _ = cordis_qjs::c_ts_emit_text(err_cb, sink, cordis_qjs::cordis_text_of(err[..]));
        return 1;
    }
    0
}

export raw "k_ts_fe_compile" fn ts_fe_compile(st: u64, module: cordis_qjs::CordisSource,
                                              emit_cb: u64, sink: u64) -> i32 {
    var path:   u8[>..] = [];
    var source: u8[>..] = [];
    cordis_qjs::cordis_text_read(module.path, path);
    cordis_qjs::cordis_text_read(module.contents, source);

    var packet: u8[>..] = [];
    var cerr:   u8[>..] = [];
    if !cordis_qjs::transpiler_compile(st, source[..], path[..], true, packet, cerr) {
        return emit_compiled(emit_cb, sink, "", "", cerr[..]);
    }
    if cordis_service::fault_inject("cordis.ts_fe.bad_json") { packet.clear(); packet.append("{bad"); }
    var jdoc: json::Node[>..] = [];
    var jdec: u8[>..]         = [];
    let jroot, perr = json::parse(packet[..], jdoc, jdec);
    if !jroot {
        let msg = if perr.len > 0 { perr[..] } else { "invalid TypeScript compiler output" };
        return emit_compiled(emit_cb, sink, "", "", msg);
    }
    var ts_err: u8[>..] = [];
    cordis_qjs::json_str_field(jroot, "error", ts_err);
    if ts_err.len > 0 {
        var diag: u8[>..] = [];
        let off = cordis_qjs::json_error_offset(jroot, source[..]);
        located_error(path[..], source[..], off, ts_err[..], diag);
        return emit_compiled(emit_cb, sink, "", "", diag[..]);
    }
    var script: u8[>..] = [];
    var sm:     u8[>..] = [];
    cordis_qjs::json_str_field(jroot, "javascript", script);
    cordis_qjs::json_str_field(jroot, "source_map", sm);
    emit_compiled(emit_cb, sink, script[..], sm[..], "")
}

var g_api_ptr: u64 = 0;

fn entry() -> u64 {
    if g_api_ptr == 0 {
        let p = ffi::alloc(40);
        ffi::store_u32(p, 1);
        ffi::store_u32(p + 4, 40);
        ffi::store_u64(p + 8, c_fn_ptr(ts_fe_start));
        ffi::store_u64(p + 16, c_fn_ptr(ts_fe_stop));
        ffi::store_u64(p + 24, c_fn_ptr(ts_fe_configure));
        ffi::store_u64(p + 32, c_fn_ptr(ts_fe_compile));
        g_api_ptr = p;
    }
    g_api_ptr
}
