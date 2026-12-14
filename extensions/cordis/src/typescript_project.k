// Pure-K QuickJS project engine. Files and output go through the Cordis runner
// (replaces extensions/cordis/src/typescript_project.cpp).

namespace typescript_project;

import std;
import os;
import ffi;
import json;
import cordis_qjs from "../pkg";

struct SourceMapEntry {
    path_off:  i64 = 0,
    path_len:  i64 = 0,
    lines_off: i64 = 0,
    lines_len: i64 = 0,
}

struct RejectionEntry {
    promise: cordis_qjs::JsVal = cordis_qjs::JsVal {},
    reason:  cordis_qjs::JsVal = cordis_qjs::JsVal {},
}

root struct ProjectState {
    in_use:           bool                = false,
    req_ptr:          u64                 = 0,
    rt:               u64                 = 0,
    ctx:              u64                 = 0,
    sm_pool:          u8[>..]             = [],
    sm_lines:         i64[>..]            = [],
    source_maps:      SourceMapEntry[>..] = [],
    rejections:       RejectionEntry[>..] = [],
    lost_rejection:   bool                = false,
    compiled_script:  u8[>..]             = [],
    compiled_map:     u8[>..]             = [],
    compiled_err:     u8[>..]             = [],
    compiled_emitted: bool                = false,
}

var g_proj_mu_buf: u8[16]       = [0; 16];
var g_proj:        ProjectState = ProjectState {};

fn proj_mutex() -> u64 {
    let slot = (ffi::slice_ptr(g_proj_mu_buf[..]) + 7) & (~(7 as u64));
    let cur = ffi::atomic_load_i64(slot);
    if cur != 0 { return cur as! u64; }
    let fresh = ffi::mutex_new();
    if ffi::atomic_cas_i64(slot, 0, fresh as! i64) { return fresh; }
    ffi::mutex_free(fresh);
    return ffi::atomic_load_i64(slot) as! u64;
}

fn proj_begin(req_ptr: u64) {
    ffi::mutex_lock(proj_mutex());
    g_proj.in_use = true;
    g_proj.req_ptr = req_ptr;
    g_proj.rt = 0;
    g_proj.ctx = 0;
    g_proj.sm_pool.clear();
    g_proj.sm_lines.clear();
    g_proj.source_maps.clear();
    g_proj.rejections.clear();
    g_proj.lost_rejection = false;
    g_proj.compiled_script.clear();
    g_proj.compiled_map.clear();
    g_proj.compiled_err.clear();
    g_proj.compiled_emitted = false;
}

fn proj_end() {
    let rt = g_proj.rt;
    let ctx = g_proj.ctx;
    if rt != 0 {
        cordis_qjs::c_qjs_set_rej(cordis_qjs::g_qjs.set_rej_tracker, rt, 0, 0);
    }
    if ctx != 0 {
        for i in 0..g_proj.rejections.len {
            cordis_qjs::js_free(ctx, g_proj.rejections[i].promise);
            cordis_qjs::js_free(ctx, g_proj.rejections[i].reason);
        }
    }
    g_proj.rejections.clear();
    g_proj.sm_pool.clear();
    g_proj.sm_lines.clear();
    g_proj.source_maps.clear();
    g_proj.compiled_script.clear();
    g_proj.compiled_map.clear();
    g_proj.compiled_err.clear();
    cordis_qjs::engine_free(rt, ctx);
    g_proj.rt = 0;
    g_proj.ctx = 0;
    g_proj.in_use = false;
    ffi::mutex_unlock(proj_mutex());
}

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if suf.len > s.len { return false; }
    cordis_graph::bytes_eq(s[(s.len - suf.len)..s.len], suf)
}

fn starts_with(s: const u8[:], pfx: const u8[:]) -> bool {
    if pfx.len > s.len { return false; }
    cordis_graph::bytes_eq(s[0..pfx.len], pfx)
}

fn parent_dir(p: const u8[:]) -> const u8[:] {
    var last: i64 = -1;
    for i in 0..p.len {
        if p[i] == '/' { last = i; }
    }
    if last < 0 { return ""; }
    if last == 0 { return "/"; }
    p[0..last]
}

fn proj_remap(err: u8[>..]&) {
    for i in 0..g_proj.source_maps.len {
        let sm = g_proj.source_maps[i];
        let p = g_proj.sm_pool[sm.path_off..(sm.path_off + sm.path_len)];
        let ls = g_proj.sm_lines[sm.lines_off..(sm.lines_off + sm.lines_len)];
        cordis_qjs::remap_stack(err, p, p, 1, ls);
    }
}

fn proj_set_source_map(path: const u8[:], mappings: const u8[:]) {
    var lines: i64[>..] = [];
    cordis_qjs::origin_lines(mappings, lines);
    let loff = g_proj.sm_lines.len;
    for j in 0..lines.len { g_proj.sm_lines.push(lines[j]); }
    let poff = g_proj.sm_pool.len;
    g_proj.sm_pool.append(path);
    g_proj.source_maps.push(SourceMapEntry {
        path_off:  poff,
        path_len:  path.len,
        lines_off: loff,
        lines_len: lines.len,
    });
}

fn proj_read(name: const u8[:], out_src: cordis_qjs::CordisSource&, err: u8[>..]&) -> bool {
    err.clear();
    let req = g_proj.req_ptr;
    let host = ffi::load_u64(req + 16);
    let read_cb = ffi::load_u64(req + 24);
    let buf = if cordis_service::fault_inject("cordis.ts_proj.read_oom") { 0 } else { ffi::alloc(48) }; // 0..32: CordisSource, 32..48: CordisText error
    if buf == 0 {
        err.append("cannot read module ");
        err.append(name);
        return false;
    }
    let rc = cordis_qjs::c_ts_read(read_cb, host, cordis_qjs::cordis_text_of(name), buf, buf + 32);
    out_src = cordis_qjs::CordisSource {
        path:     cordis_qjs::CordisText { data: ffi::load_u64(buf), size: ffi::load_u64(buf + 8) },
        contents: cordis_qjs::CordisText { data: ffi::load_u64(buf + 16), size: ffi::load_u64(buf + 24) },
    };
    let err_t = cordis_qjs::CordisText { data: ffi::load_u64(buf + 32), size: ffi::load_u64(buf + 40) };
    ffi::free(buf);
    if rc != 0 {
        cordis_qjs::cordis_text_read(err_t, err);
        if err.len == 0 {
            err.append("cannot read module ");
            err.append(name);
        }
        return false;
    }
    true
}

export raw "k_ts_proj_emit" fn ts_proj_emit(_sink: u64, res_ptr: u64) -> i32 {
    if cordis_service::fault_inject("cordis.ts_proj.emit_oom") { return 0; }
    if !g_proj.in_use || res_ptr == 0 { return 0; }
    if g_proj.compiled_emitted { return 0; }
    let js_t = cordis_qjs::CordisText { data: ffi::load_u64(res_ptr), size: ffi::load_u64(res_ptr + 8) };
    let sm_t = cordis_qjs::CordisText { data: ffi::load_u64(res_ptr + 16), size: ffi::load_u64(res_ptr + 24) };
    let er_t = cordis_qjs::CordisText { data: ffi::load_u64(res_ptr + 32), size: ffi::load_u64(res_ptr + 40) };
    cordis_qjs::cordis_text_read(js_t, g_proj.compiled_script);
    cordis_qjs::cordis_text_read(sm_t, g_proj.compiled_map);
    cordis_qjs::cordis_text_read(er_t, g_proj.compiled_err);
    g_proj.compiled_emitted = true;
    1
}

fn proj_compile(mod_src: cordis_qjs::CordisSource, err: u8[>..]&) -> cordis_qjs::JsVal {
    err.clear();
    let ctx = g_proj.ctx;
    var path: u8[>..] = [];
    var code: u8[>..] = [];
    cordis_qjs::cordis_text_read(mod_src.path, path);
    cordis_qjs::cordis_text_read(mod_src.contents, code);
    if !cordis_qjs::is_valid_utf8(code[..]) {
        err.append(path[..]);
        err.append(": module source is not UTF-8");
        return cordis_qjs::js_exception();
    }
    var script: u8[>..] = [];
    if ends_with(path[..], ".ts") || ends_with(path[..], ".mts") {
        let req = g_proj.req_ptr;
        let host = ffi::load_u64(req + 16);
        let compile_cb = ffi::load_u64(req + 40);
        g_proj.compiled_script.clear();
        g_proj.compiled_map.clear();
        g_proj.compiled_err.clear();
        g_proj.compiled_emitted = false;
        let crc = cordis_qjs::c_ts_compile(compile_cb, host, mod_src, c_fn_ptr(ts_proj_emit), 1);
        if crc != 0 || !g_proj.compiled_emitted {
            err.append(path[..]);
            err.append(": the TypeScript frontend failed");
            return cordis_qjs::js_exception();
        }
        if g_proj.compiled_err.len > 0 {
            err.append(g_proj.compiled_err[..]);
            return cordis_qjs::js_exception();
        }
        var mdoc: json::Node[>..] = [];
        var mdec: u8[>..]         = [];
        let mroot, _ = json::parse(g_proj.compiled_map[..], mdoc, mdec);
        var mappings: u8[>..] = [];
        if mroot { cordis_qjs::json_str_field(mroot, "mappings", mappings); }
        proj_set_source_map(path[..], mappings[..]);
        script.append(g_proj.compiled_script[..]);
    } else {
        script.append(code[..]);
    }
    let sc = cordis_qjs::cstr(script[..]);
    let pc = cordis_qjs::cstr(path[..]);
    let val = cordis_qjs::c_qjs_eval(cordis_qjs::g_qjs.eval, ctx, sc, script.len as u64, pc,
                                     cordis_qjs::JS_EVAL_TYPE_MODULE | cordis_qjs::JS_EVAL_FLAG_COMPILE_ONLY);
    ffi::free(pc);
    ffi::free(sc);
    val
}

fn throw_internal(ctx: u64, msg: const u8[:]) -> u64 {
    let _ = cordis_qjs::js_throw_named(ctx, "InternalError", msg);
    0
}

export raw "k_ts_proj_normalize" fn ts_proj_normalize(ctx: u64, base_p: u64, spec_p: u64, _opaque: u64) -> u64 {
    var base: u8[>..] = [];
    var spec: u8[>..] = [];
    cordis_qjs::cstr_read(base_p, base);
    cordis_qjs::cstr_read(spec_p, spec);
    if !starts_with(spec[..], "./") && !starts_with(spec[..], "../") {
        let msg = str(base[..], ": unsupported module specifier '", spec[..], "'");
        let _ = cordis_qjs::js_throw_named(ctx, "ReferenceError", msg[..]);
        return 0;
    }
    let pdir = parent_dir(base[..]);
    var joined: u8[>..] = [];
    if pdir.len > 0 {
        joined.append(pdir);
        if pdir[pdir.len - 1] != '/' { joined.push('/'); }
    }
    joined.append(spec[..]);
    var norm: u8[>..] = [];
    cordis_qjs::lexically_normalize(joined[..], norm);

    if !g_proj.in_use || cordis_service::fault_inject("cordis.ts_proj.norm_not_in_use") {
        return throw_internal(ctx, "cannot resolve the requested module");
    }
    var mod_src = cordis_qjs::CordisSource {};
    var rerr: u8[>..] = [];
    if !proj_read(norm[..], mod_src, rerr) {
        let msg = str(base[..], ": ", rerr[..]);
        let _ = cordis_qjs::js_throw_named(ctx, "ReferenceError", msg[..]);
        return 0;
    }
    cordis_qjs::c_qjs_strndup(cordis_qjs::g_qjs.strndup, ctx, mod_src.path.data, mod_src.path.size)
}

export raw "k_ts_proj_load" fn ts_proj_load(ctx: u64, name_p: u64, _opaque: u64,
                                            _attrs: cordis_qjs::JsVal) -> u64 {
    if !g_proj.in_use { return throw_internal(ctx, "cannot compile the requested module"); }
    var name: u8[>..] = [];
    cordis_qjs::cstr_read(name_p, name);
    var mod_src = cordis_qjs::CordisSource {};
    var err: u8[>..] = [];
    if cordis_service::fault_inject("cordis.ts_proj.load_read_fail") || !proj_read(name[..], mod_src, err) {
        let _ = cordis_qjs::js_throw_named(ctx, "SyntaxError", err[..]);
        return 0;
    }
    let mval = proj_compile(mod_src, err);
    if err.len > 0 {
        let _ = cordis_qjs::js_throw_named(ctx, "SyntaxError", err[..]);
        return 0;
    }
    if cordis_qjs::js_is_exc(mval) { return 0; }
    // QuickJS retains the compiled JSModuleDef after freeing the wrapper JSValue.
    let ptr = mval.u;
    cordis_qjs::js_free(ctx, mval);
    ptr
}

export raw "k_ts_proj_check_attrs" fn ts_proj_check_attrs(ctx: u64, _opaque: u64,
                                                          attrs: cordis_qjs::JsVal) -> i32 {
    let slots = ffi::alloc(16);
    if slots == 0 { let _ = throw_internal(ctx, "out of memory"); return -1; }
    let rc = cordis_qjs::c_qjs_get_props(cordis_qjs::g_qjs.get_own_props, ctx, slots, slots + 8,
                                         attrs, cordis_qjs::JS_GPN_STRING_MASK);
    let props = ffi::load_u64(slots);
    let count = ffi::load_u32(slots + 8);
    ffi::free(slots);
    if rc < 0 { return -1; }
    cordis_qjs::c_qjs_free_props(cordis_qjs::g_qjs.free_prop_enum, ctx, props, count);
    if count == 0 { return 0; }
    let _ = cordis_qjs::js_throw_named(ctx, "TypeError", "import attributes are unavailable in this Cordis profile");
    -1
}

export raw "k_ts_proj_console" fn ts_proj_console(ctx: u64, _this_v: cordis_qjs::JsVal,
                                                  argc: i32, argv: u64, stream: i32) -> cordis_qjs::JsVal {
    if !g_proj.in_use || cordis_service::fault_inject("cordis.ts_proj.console_not_in_use") {
        return cordis_qjs::js_throw_named(ctx, "InternalError", "cannot format console output");
    }
    var line: u8[>..] = [];
    for i in 0..(argc as i64) {
        if i > 0 { line.push(' '); }
        let base = argv + ((i * 16) as u64);
        let arg = cordis_qjs::JsVal { u: ffi::load_u64(base), tag: ffi::load_i64(base + 8) };
        var part: u8[>..] = [];
        cordis_qjs::js_text(ctx, arg, part);
        if cordis_qjs::c_qjs_i32_1(cordis_qjs::g_qjs.has_exception, ctx) != 0 {
            return cordis_qjs::js_exception();
        }
        line.append(part[..]);
    }
    line.push('\n');
    let req = g_proj.req_ptr;
    let host = ffi::load_u64(req + 16);
    let write_cb = ffi::load_u64(req + 32);
    if cordis_qjs::c_ts_write(write_cb, host, stream, cordis_qjs::cordis_text_of(line[..])) != 0 {
        return cordis_qjs::js_undefined();
    }
    cordis_qjs::js_throw_named(ctx, "InternalError", "cannot write console output")
}

export raw "k_ts_proj_track_rej" fn ts_proj_track_rej(ctx: u64, promise: cordis_qjs::JsVal,
                                                      reason: cordis_qjs::JsVal, handled: i32, _opaque: u64) {
    if !g_proj.in_use { return; }
    if cordis_service::fault_inject("cordis.ts_proj.rej_oom") {
        g_proj.lost_rejection = true;
        return;
    }
    if handled != 0 {
        var kept: RejectionEntry[>..] = [];
        for i in 0..g_proj.rejections.len {
            let r = g_proj.rejections[i];
            if r.promise.u == promise.u {
                cordis_qjs::js_free(ctx, r.promise);
                cordis_qjs::js_free(ctx, r.reason);
            } else {
                kept.push(r);
            }
        }
        g_proj.rejections.clear();
        for i in 0..kept.len { g_proj.rejections.push(kept[i]); }
    } else {
        g_proj.rejections.push(RejectionEntry {
            promise: cordis_qjs::js_dup(promise),
            reason:  cordis_qjs::js_dup(reason),
        });
    }
}

fn run_project(err_out: u8[>..]&) -> bool {
    err_out.clear();
    var rt:  u64 = 0;
    var ctx: u64 = 0;
    if cordis_service::fault_inject("cordis.ts_proj.ctx_oom") || !cordis_qjs::engine_new(rt, ctx) || ctx == 0 {
        cordis_qjs::engine_free(rt, ctx);
        err_out.append("cannot create the TypeScript project runtime");
        return false;
    }
    g_proj.rt = rt;
    g_proj.ctx = ctx;

    cordis_qjs::c_qjs_void_2(cordis_qjs::g_qjs.set_ctx_opaque, ctx, 1);
    cordis_qjs::c_qjs_set_mod_loader2(cordis_qjs::g_qjs.set_mod_loader2, rt,
                                      c_fn_ptr(ts_proj_normalize), c_fn_ptr(ts_proj_load),
                                      c_fn_ptr(ts_proj_check_attrs), 1);
    cordis_qjs::c_qjs_set_rej(cordis_qjs::g_qjs.set_rej_tracker, rt,
                              c_fn_ptr(ts_proj_track_rej), 1);
    cordis_qjs::c_qjs_void_i32(cordis_qjs::g_qjs.set_can_block, rt, 0);

    fn fail_exc() -> bool {
        cordis_qjs::js_exception_text(ctx, err_out);
        proj_remap(err_out);
        false
    }

    let glob = cordis_qjs::c_qjs_val_1(cordis_qjs::g_qjs.get_global, ctx);
    let console = cordis_qjs::c_qjs_val_1(cordis_qjs::g_qjs.new_object, ctx);
    defer cordis_qjs::js_free(ctx, console);
    defer cordis_qjs::js_free(ctx, glob);
    if cordis_qjs::js_is_exc(console) { return fail_exc(); }

    let log_s = cordis_qjs::cstr("log");
    let err_s = cordis_qjs::cstr("error");
    let con_s = cordis_qjs::cstr("console");
    let fn_log = cordis_qjs::c_qjs_new_cfunc2(cordis_qjs::g_qjs.new_cfunc2, ctx,
                                              c_fn_ptr(ts_proj_console), log_s, 0,
                                              cordis_qjs::JS_CFUNC_GENERIC_MAGIC, 1);
    let r1 = cordis_qjs::c_qjs_set_prop(cordis_qjs::g_qjs.set_prop_str, ctx, console, log_s, fn_log);
    let fn_err = cordis_qjs::c_qjs_new_cfunc2(cordis_qjs::g_qjs.new_cfunc2, ctx,
                                              c_fn_ptr(ts_proj_console), err_s, 0,
                                              cordis_qjs::JS_CFUNC_GENERIC_MAGIC, 2);
    let r2 = cordis_qjs::c_qjs_set_prop(cordis_qjs::g_qjs.set_prop_str, ctx, console, err_s, fn_err);
    let r3 = cordis_qjs::c_qjs_set_prop(cordis_qjs::g_qjs.set_prop_str, ctx, glob, con_s, cordis_qjs::js_dup(console));
    ffi::free(con_s);
    ffi::free(err_s);
    ffi::free(log_s);
    if r1 < 0 || r2 < 0 || r3 < 0 { return fail_exc(); }

    let req = g_proj.req_ptr;
    let entry_t = cordis_qjs::CordisText { data: ffi::load_u64(req), size: ffi::load_u64(req + 8) };
    var entry_name: u8[>..] = [];
    cordis_qjs::cordis_text_read(entry_t, entry_name);

    var mod_src = cordis_qjs::CordisSource {};
    if !proj_read(entry_name[..], mod_src, err_out) { return false; }
    let entry_val = proj_compile(mod_src, err_out);
    if err_out.len > 0 { return false; }
    if cordis_qjs::js_is_exc(entry_val) { return fail_exc(); }

    // JS_EvalFunction consumes entry_val.
    let eval_v = cordis_qjs::c_qjs_val_val(cordis_qjs::g_qjs.eval_function, ctx, entry_val);
    defer cordis_qjs::js_free(ctx, eval_v);
    if cordis_qjs::js_is_exc(eval_v) { return fail_exc(); }

    var ran: i32 = 0;
    loop {
        ran = cordis_qjs::c_qjs_i32_2(cordis_qjs::g_qjs.exec_job, rt, 0);
        if ran <= 0 { break; }
    }
    if ran < 0 { return fail_exc(); }

    let pstate = cordis_qjs::c_qjs_i32_val(cordis_qjs::g_qjs.promise_state, ctx, eval_v);
    if pstate == cordis_qjs::JS_PROMISE_REJECTED {
        let rej = cordis_qjs::c_qjs_val_val(cordis_qjs::g_qjs.promise_result, ctx, eval_v);
        cordis_qjs::js_describe(ctx, rej, err_out);
        cordis_qjs::js_free(ctx, rej);
        proj_remap(err_out);
        return false;
    }
    if g_proj.lost_rejection {
        err_out.append("cannot track a rejected JavaScript promise");
        return false;
    }
    if g_proj.rejections.len > 0 {
        var rmsg: u8[>..] = [];
        cordis_qjs::js_describe(ctx, g_proj.rejections[0].reason, rmsg);
        proj_remap(rmsg);
        err_out.append("Unhandled promise rejection: ");
        err_out.append(rmsg[..]);
        return false;
    }
    if pstate == cordis_qjs::JS_PROMISE_PENDING {
        err_out.append(entry_name[..]);
        err_out.append(": top-level await remains pending with no jobs to run");
        return false;
    }
    true
}

export raw "k_ts_proj_start" fn ts_proj_start(_out_st: u64) -> i32 { 0 }
export raw "k_ts_proj_stop" fn ts_proj_stop(_st: u64) {}

export raw "k_ts_proj_run" fn ts_proj_run(_st: u64, req_ptr: u64) -> i32 {
    if req_ptr == 0 { return 1; }
    let host = ffi::load_u64(req_ptr + 16);
    let err_cb = ffi::load_u64(req_ptr + 48);
    proj_begin(req_ptr);
    var err_msg: u8[>..] = [];
    let ok = run_project(err_msg);
    proj_end();
    if !ok {
        let msg = if err_msg.len > 0 { err_msg[..] } else { "cannot execute the TypeScript project" };
        let _ = cordis_qjs::c_ts_emit_text(err_cb, host, cordis_qjs::cordis_text_of(msg));
        return 1;
    }
    0
}

var g_api_ptr: u64 = 0;

fn entry() -> u64 {
    if g_api_ptr == 0 {
        let p = ffi::alloc(32);
        ffi::store_u32(p, 1);
        ffi::store_u32(p + 4, 32);
        ffi::store_u64(p + 8, c_fn_ptr(ts_proj_start));
        ffi::store_u64(p + 16, c_fn_ptr(ts_proj_stop));
        ffi::store_u64(p + 24, c_fn_ptr(ts_proj_run));
        g_api_ptr = p;
    }
    g_api_ptr
}
