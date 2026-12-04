// Pure-K synchronous QuickJS bridge for Cordis TypeScript guest blocks
// (replaces extensions/cordis/src/typescript_runtime.cpp).

namespace typescript_runtime;

import std;
import os;
import ffi;
import json;
import cordis_qjs from "../pkg";

const GENERATED_NAME: const u8[:] = "<cordis-ts-generated>";

fn make_bytes(ctx: u64, ptr: u64, len: i64) -> cordis_qjs::JsVal {
    let dummy = ffi::alloc(1);
    let src = if len > 0 { ptr } else { dummy };
    let buf = cordis_qjs::c_qjs_val_str(cordis_qjs::g_qjs.new_ab_copy, ctx, src, len as u64);
    ffi::free(dummy);
    if cordis_qjs::js_is_exc(buf) { return buf; }
    let argv = ffi::alloc(48);
    let undef = cordis_qjs::js_undefined();
    ffi::store_u64(argv, buf.u); ffi::store_i64(argv + 8, buf.tag);
    ffi::store_u64(argv + 16, undef.u); ffi::store_i64(argv + 24, undef.tag);
    ffi::store_u64(argv + 32, undef.u); ffi::store_i64(argv + 40, undef.tag);
    let ta = cordis_qjs::c_qjs_new_ta(cordis_qjs::g_qjs.new_typed_array, ctx, 3, argv, cordis_qjs::JS_TYPED_ARRAY_UINT8);
    ffi::free(argv);
    cordis_qjs::js_free(ctx, buf);
    ta
}

fn parse_i64_exact(s: const u8[:]) -> i64, bool {
    if s.len == 0 { return 0, false; }
    var neg = false;
    var i: i64 = 0;
    if s[0] == '-' { neg = true; i = 1; }
    if i >= s.len { return 0, false; }
    var acc: u64 = 0;
    let lim: u64 = if neg { 9223372036854775808 } else { 9223372036854775807 };
    while i < s.len {
        let c = s[i];
        if c < '0' || c > '9' { return 0, false; }
        let d = (c - '0') as u64;
        if acc > (lim - d) / 10 { return 0, false; }
        acc = acc * 10 + d;
        i += 1;
    }
    if neg {
        if acc == 9223372036854775808 { return -9223372036854775807 - 1, true; }
        return -(acc as i64), true;
    }
    return acc as i64, true;
}

fn eval_v1(h: cordis_guest::GuestHandle, code_sl: cordis_guest::GuestSlice,
           file_sl: cordis_guest::GuestSlice, line: i64, kind: i32) -> i32 {
    let c = h.token;
    if c == 0 || !cordis_guest::slice_valid(code_sl) || !cordis_guest::slice_valid(file_sl) ||
       line < 1 || line > 2147483647 || kind < cordis_guest::KIND_INTEGER || kind > cordis_guest::KIND_BYTES {
        return -1;
    }
    cordis_guest::call_clear_result(c);
    var packet: u8[>..] = [];
    var file:   u8[>..] = [];
    if code_sl.len > 0 { let _ = ffi::bytes(code_sl.data, code_sl.len, packet); }
    if file_sl.len > 0 { let _ = ffi::bytes(file_sl.data, file_sl.len, file); }

    var pdoc: json::Node[>..] = [];
    var pdec: u8[>..]         = [];
    let proot, _ = json::parse(packet[..], pdoc, pdec);
    if !proot { return -1; }
    var script:  u8[>..] = [];
    var sm_text: u8[>..] = [];
    cordis_qjs::json_str_field(proot, "javascript", script);
    cordis_qjs::json_str_field(proot, "source_map", sm_text);

    var mdoc: json::Node[>..] = [];
    var mdec: u8[>..]         = [];
    let mroot, _ = json::parse(sm_text[..], mdoc, mdec);
    if !mroot { return -1; }
    var mappings: u8[>..] = [];
    cordis_qjs::json_str_field(mroot, "mappings", mappings);
    var lines: i64[>..] = [];
    cordis_qjs::origin_lines(mappings[..], lines);

    var rt:  u64 = 0;
    var ctx: u64 = 0;
    let ok_eng = !cordis_service::fault_inject("cordis.ts_rt.no_ctx") && cordis_qjs::engine_new(rt, ctx);
    if !ok_eng || ctx == 0 {
        cordis_qjs::engine_free(rt, ctx);
        cordis_guest::call_set_result(c, "cannot create a TypeScript runtime");
        return 0;
    }
    defer cordis_qjs::engine_free(rt, ctx);

    fn fail_js() -> i32 {
        var msg: u8[>..] = [];
        cordis_qjs::js_exception_text(ctx, msg);
        cordis_qjs::remap_stack(msg, GENERATED_NAME, file[..], line, lines[..]);
        cordis_guest::call_set_result(c, msg[..]);
        0
    }

    let glob = cordis_qjs::c_qjs_val_1(cordis_qjs::g_qjs.get_global, ctx);
    let exports = cordis_qjs::c_qjs_val_1(cordis_qjs::g_qjs.new_object, ctx);
    let exemplar = make_bytes(ctx, 0, 0);
    defer cordis_qjs::js_free(ctx, exemplar);
    defer cordis_qjs::js_free(ctx, exports);
    defer cordis_qjs::js_free(ctx, glob);

    if cordis_qjs::js_is_exc(exports) || cordis_qjs::js_is_exc(exemplar) { return fail_js(); }
    let exp_k = cordis_qjs::cstr("exports");
    let def_e = if cordis_service::fault_inject("cordis.ts_rt.def_exports") { -1 }
                else { cordis_qjs::c_qjs_def_prop(cordis_qjs::g_qjs.def_prop_str, ctx, glob, exp_k,
                                                  cordis_qjs::js_dup(exports), cordis_qjs::JS_PROP_C_W_E) };
    ffi::free(exp_k);
    if def_e < 0 { return fail_js(); }

    let ip = ffi::load_u64(c);
    let ilen = ffi::load_i64(c + 8);
    for i in 0..ilen {
        let base = ip + ((i * 40) as u64);
        let bkind = ffi::load_i64(base + 16);
        var val = cordis_qjs::js_undefined();
        if bkind == cordis_guest::KIND_INTEGER {
            val = cordis_qjs::c_qjs_val_i64(cordis_qjs::g_qjs.new_bigint64, ctx, ffi::load_i64(base + 24));
        } else if bkind == cordis_guest::KIND_TEXT {
            var bs: u8[>..] = [];
            let bp = ffi::load_u64(base + 24);
            let bl = ffi::load_i64(base + 32);
            if bp != 0 && bl > 0 { let _ = ffi::bytes(bp, bl, bs); }
            if !cordis_qjs::is_valid_utf8(bs[..]) {
                cordis_guest::call_set_result(c, "TypeScript text binding is not UTF-8");
                return 0;
            }
            val = cordis_qjs::js_string(ctx, bs[..]);
        } else {
            val = make_bytes(ctx, ffi::load_u64(base + 24), ffi::load_i64(base + 32));
        }
        if cordis_qjs::js_is_exc(val) { return fail_js(); }
        let drc = if cordis_service::fault_inject("cordis.ts_rt.def_input") {
            cordis_qjs::js_free(ctx, val);
            -1
        } else {
            cordis_qjs::c_qjs_def_prop(cordis_qjs::g_qjs.def_prop_str, ctx, glob,
                                       ffi::load_u64(base), val, cordis_qjs::JS_PROP_C_W_E)
        };
        if drc < 0 { return fail_js(); }
    }

    let sc_c = cordis_qjs::cstr(script[..]);
    let gn_c = cordis_qjs::cstr(GENERATED_NAME);
    let exec_v = cordis_qjs::c_qjs_eval(cordis_qjs::g_qjs.eval, ctx, sc_c, script.len as u64, gn_c,
                                        cordis_qjs::JS_EVAL_TYPE_GLOBAL);
    ffi::free(gn_c);
    ffi::free(sc_c);
    if cordis_qjs::js_is_exc(exec_v) { return fail_js(); }
    cordis_qjs::js_free(ctx, exec_v);

    let ak = cordis_qjs::cstr("answer");
    let answer = cordis_qjs::c_qjs_val_prop(cordis_qjs::g_qjs.get_prop_str, ctx, exports, ak);
    ffi::free(ak);
    defer cordis_qjs::js_free(ctx, answer);
    if cordis_qjs::js_is_exc(answer) { return fail_js(); }
    if cordis_qjs::js_is_undef(answer) {
        cordis_guest::call_set_result(c, "TypeScript block did not export answer");
        return 0;
    }

    if kind == cordis_guest::KIND_INTEGER && cordis_qjs::js_is_bigint(answer) {
        var ntxt: u8[>..] = [];
        cordis_qjs::js_text(ctx, answer, ntxt);
        if cordis_qjs::c_qjs_i32_1(cordis_qjs::g_qjs.has_exception, ctx) != 0 { return fail_js(); }
        let num, ok = parse_i64_exact(ntxt[..]);
        if !ok {
            cordis_guest::call_set_result(c, "TypeScript answer is outside i64");
            return 0;
        }
        ffi::store_i64(c + 16, num);
        return 1;
    }
    if kind == cordis_guest::KIND_TEXT && cordis_qjs::js_is_str(answer) {
        var txt: u8[>..] = [];
        cordis_qjs::js_text(ctx, answer, txt);
        if cordis_qjs::c_qjs_i32_1(cordis_qjs::g_qjs.has_exception, ctx) != 0 { return fail_js(); }
        if !cordis_qjs::is_valid_utf8(txt[..]) {
            cordis_guest::call_set_result(c, "TypeScript answer is not UTF-8");
            return 0;
        }
        cordis_guest::call_set_result(c, txt[..]);
        return 1;
    }
    if kind == cordis_guest::KIND_BYTES &&
       cordis_qjs::c_qjs_u32_val(cordis_qjs::g_qjs.get_class_id, answer) ==
       cordis_qjs::c_qjs_u32_val(cordis_qjs::g_qjs.get_class_id, exemplar) {
        let slots = ffi::alloc(32); // 0:off, 8:len, 16:bpe, 24:cap
        let ab = cordis_qjs::c_qjs_get_ta_buf(cordis_qjs::g_qjs.get_ta_buffer, ctx, answer,
                                              slots, slots + 8, slots + 16);
        if cordis_qjs::js_is_exc(ab) { ffi::free(slots); return fail_js(); }
        let bptr = cordis_qjs::c_qjs_get_ab(cordis_qjs::g_qjs.get_ab, ctx, slots + 24, ab);
        let off = ffi::load_u64(slots);
        let blen = ffi::load_u64(slots + 8);
        let cap = ffi::load_u64(slots + 24);
        ffi::free(slots);
        cordis_qjs::js_free(ctx, ab);
        if cordis_qjs::c_qjs_i32_1(cordis_qjs::g_qjs.has_exception, ctx) != 0 { return fail_js(); }
        if off <= cap && blen <= cap - off && (bptr != 0 || blen == 0) {
            var out_b: u8[>..] = [];
            if blen > 0 { let _ = ffi::bytes(bptr + off, blen as i64, out_b); }
            cordis_guest::call_set_result(c, out_b[..]);
            return 1;
        }
    }
    cordis_guest::call_set_result(c, "TypeScript answer has the wrong type");
    0
}
