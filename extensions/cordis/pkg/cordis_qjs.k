// Pure-K QuickJS dynamic binding, TypeScript transpiler, VLQ source-map decoder,
// and UTF-8 validator shared by all Cordis TypeScript adapters
// (replaces typescript_engine.h, typescript_compiler.h, typescript_sourcemap.h).

namespace cordis_qjs;

import std;
import os;
import ffi;
import json;
import .cordis_guest;

// 64-bit QuickJS JSValue layout (16 bytes: u64 union + i64 tag).
struct JsVal {
    u:   u64 = 0,
    tag: i64 = 3, // JS_TAG_UNDEFINED
}

const JS_TAG_BIG_INT:       i64 = -9;
const JS_TAG_STRING:        i64 = -7;
const JS_TAG_STRING_ROPE:   i64 = -6;
const JS_TAG_OBJECT:        i64 = -1;
const JS_TAG_INT:           i64 = 0;
const JS_TAG_BOOL:          i64 = 1;
const JS_TAG_NULL:          i64 = 2;
const JS_TAG_UNDEFINED:     i64 = 3;
const JS_TAG_EXCEPTION:     i64 = 6;
const JS_TAG_SHORT_BIG_INT: i64 = 7;

const JS_PROP_C_W_E:             i32 = 7;
const JS_EVAL_TYPE_GLOBAL:       i32 = 0;
const JS_EVAL_TYPE_MODULE:       i32 = 1;
const JS_EVAL_FLAG_COMPILE_ONLY: i32 = 32;
const JS_TYPED_ARRAY_UINT8:      i32 = 2;
const JS_CFUNC_GENERIC_MAGIC:    i32 = 1;
const JS_PROMISE_PENDING:        i32 = 0;
const JS_PROMISE_FULFILLED:      i32 = 1;
const JS_PROMISE_REJECTED:       i32 = 2;
const JS_GPN_STRING_MASK:        i32 = 1;

fn js_undefined() -> JsVal { JsVal { u: 0, tag: JS_TAG_UNDEFINED } }
fn js_exception() -> JsVal { JsVal { u: 0, tag: JS_TAG_EXCEPTION } }
fn js_bool(b: bool) -> JsVal { JsVal { u: if b { 1 } else { 0 }, tag: JS_TAG_BOOL } }
fn js_is_exc(v: JsVal) -> bool { v.tag == JS_TAG_EXCEPTION }
fn js_is_undef(v: JsVal) -> bool { v.tag == JS_TAG_UNDEFINED }
fn js_is_str(v: JsVal) -> bool { v.tag == JS_TAG_STRING || v.tag == JS_TAG_STRING_ROPE }
fn js_is_bigint(v: JsVal) -> bool { v.tag == JS_TAG_BIG_INT || v.tag == JS_TAG_SHORT_BIG_INT }

// ---- Indirect QuickJS C-API callers -----------------------------------------

extern ptr fn c_qjs_ptr_0(fp: u64) -> u64;
extern ptr fn c_qjs_ptr_1(fp: u64, a: u64) -> u64;
extern ptr fn c_qjs_void_1(fp: u64, a: u64);
extern ptr fn c_qjs_void_2(fp: u64, a: u64, b: u64);
extern ptr fn c_qjs_void_i32(fp: u64, a: u64, v: i32);
extern ptr fn c_qjs_void_val(fp: u64, ctx: u64, v: JsVal);
extern ptr fn c_qjs_val_1(fp: u64, ctx: u64) -> JsVal;
extern ptr fn c_qjs_val_val(fp: u64, ctx: u64, v: JsVal) -> JsVal;
extern ptr fn c_qjs_val_i64(fp: u64, ctx: u64, v: i64) -> JsVal;
extern ptr fn c_qjs_val_str(fp: u64, ctx: u64, s: u64, n: u64) -> JsVal;
extern ptr fn c_qjs_val_prop(fp: u64, ctx: u64, obj: JsVal, prop: u64) -> JsVal;
extern ptr fn c_qjs_def_prop(fp: u64, ctx: u64, obj: JsVal, prop: u64, val: JsVal, fl: i32) -> i32;
extern ptr fn c_qjs_set_prop(fp: u64, ctx: u64, obj: JsVal, prop: u64, val: JsVal) -> i32;
extern ptr fn c_qjs_eval(fp: u64, ctx: u64, inp: u64, len: u64, file: u64, fl: i32) -> JsVal;
extern ptr fn c_qjs_call(fp: u64, ctx: u64, f: JsVal, th: JsVal, argc: i32, argv: u64) -> JsVal;
extern ptr fn c_qjs_call_ctor(fp: u64, ctx: u64, f: JsVal, argc: i32, argv: u64) -> JsVal;
extern ptr fn c_qjs_to_cstr2(fp: u64, ctx: u64, plen: u64, v: JsVal, cesu8: i32) -> u64;
extern ptr fn c_qjs_i32_1(fp: u64, ctx: u64) -> i32;
extern ptr fn c_qjs_i32_2(fp: u64, a: u64, b: u64) -> i32;
extern ptr fn c_qjs_i32_val(fp: u64, ctx: u64, v: JsVal) -> i32;
extern ptr fn c_qjs_u32_val(fp: u64, v: JsVal) -> u32;
extern ptr fn c_qjs_new_ta(fp: u64, ctx: u64, argc: i32, argv: u64, typ: i32) -> JsVal;
extern ptr fn c_qjs_get_ta_buf(fp: u64, ctx: u64, obj: JsVal, poff: u64, plen: u64, pbpe: u64) -> JsVal;
extern ptr fn c_qjs_get_ab(fp: u64, ctx: u64, psize: u64, obj: JsVal) -> u64;
extern ptr fn c_qjs_new_cfunc2(fp: u64, ctx: u64, fn_p: u64, nm: u64, len: i32, proto: i32, magic: i32) -> JsVal;
extern ptr fn c_qjs_set_mod_loader2(fp: u64, rt: u64, norm: u64, load: u64, chk: u64, opq: u64);
extern ptr fn c_qjs_set_rej(fp: u64, rt: u64, cb: u64, opq: u64);
extern ptr fn c_qjs_get_props(fp: u64, ctx: u64, ptab: u64, plen: u64, obj: JsVal, fl: i32) -> i32;
extern ptr fn c_qjs_free_props(fp: u64, ctx: u64, tab: u64, len: u32);
extern ptr fn c_qjs_strndup(fp: u64, ctx: u64, s: u64, n: u64) -> u64;

struct QjsSyms {
    loaded:          bool = false,
    h:               u64  = 0,
    new_runtime:     u64  = 0,
    free_runtime:    u64  = 0,
    set_max_stack:   u64  = 0,
    set_can_block:   u64  = 0,
    new_context:     u64  = 0,
    free_context:    u64  = 0,
    set_ctx_opaque:  u64  = 0,
    get_ctx_opaque:  u64  = 0,
    get_global:      u64  = 0,
    new_object:      u64  = 0,
    new_string_len:  u64  = 0,
    new_bigint64:    u64  = 0,
    new_ab_copy:     u64  = 0,
    new_typed_array: u64  = 0,
    get_ta_buffer:   u64  = 0,
    get_ab:          u64  = 0,
    get_class_id:    u64  = 0,
    def_prop_str:    u64  = 0,
    set_prop_str:    u64  = 0,
    get_prop_str:    u64  = 0,
    eval:            u64  = 0,
    eval_function:   u64  = 0,
    call:            u64  = 0,
    call_ctor:       u64  = 0,
    to_cstr2:        u64  = 0,
    free_cstr:       u64  = 0,
    is_error:        u64  = 0,
    has_exception:   u64  = 0,
    get_exception:   u64  = 0,
    throw_val:       u64  = 0,
    free_value:      u64  = 0,
    set_mod_loader2: u64  = 0,
    set_rej_tracker: u64  = 0,
    new_cfunc2:      u64  = 0,
    exec_job:        u64  = 0,
    promise_state:   u64  = 0,
    promise_result:  u64  = 0,
    get_own_props:   u64  = 0,
    free_prop_enum:  u64  = 0,
    strndup:         u64  = 0,
}

var g_qjs = QjsSyms {};
var g_qjs_lib_path: u8[>..] = [];
var g_qjs_license:  u8[>..] = [];

fn configure(lib_path: const u8[:], license: const u8[:]) {
    if g_qjs_lib_path.len > 0 { return; }
    g_qjs_lib_path.append(lib_path);
    g_qjs_license.append(license);
}

fn load_syms() -> bool {
    if g_qjs.loaded { return true; }
    let h = ffi::dlopen(g_qjs_lib_path[..]);
    if h == 0 { return false; }
    g_qjs.h = h;
    g_qjs.new_runtime = ffi::dlsym(h, "JS_NewRuntime");
    g_qjs.free_runtime = ffi::dlsym(h, "JS_FreeRuntime");
    g_qjs.set_max_stack = ffi::dlsym(h, "JS_SetMaxStackSize");
    g_qjs.set_can_block = ffi::dlsym(h, "JS_SetCanBlock");
    g_qjs.new_context = ffi::dlsym(h, "JS_NewContext");
    g_qjs.free_context = ffi::dlsym(h, "JS_FreeContext");
    g_qjs.set_ctx_opaque = ffi::dlsym(h, "JS_SetContextOpaque");
    g_qjs.get_ctx_opaque = ffi::dlsym(h, "JS_GetContextOpaque");
    g_qjs.get_global = ffi::dlsym(h, "JS_GetGlobalObject");
    g_qjs.new_object = ffi::dlsym(h, "JS_NewObject");
    g_qjs.new_string_len = ffi::dlsym(h, "JS_NewStringLen");
    g_qjs.new_bigint64 = ffi::dlsym(h, "JS_NewBigInt64");
    g_qjs.new_ab_copy = ffi::dlsym(h, "JS_NewArrayBufferCopy");
    g_qjs.new_typed_array = ffi::dlsym(h, "JS_NewTypedArray");
    g_qjs.get_ta_buffer = ffi::dlsym(h, "JS_GetTypedArrayBuffer");
    g_qjs.get_ab = ffi::dlsym(h, "JS_GetArrayBuffer");
    g_qjs.get_class_id = ffi::dlsym(h, "JS_GetClassID");
    g_qjs.def_prop_str = ffi::dlsym(h, "JS_DefinePropertyValueStr");
    g_qjs.set_prop_str = ffi::dlsym(h, "JS_SetPropertyStr");
    g_qjs.get_prop_str = ffi::dlsym(h, "JS_GetPropertyStr");
    g_qjs.eval = ffi::dlsym(h, "JS_Eval");
    g_qjs.eval_function = ffi::dlsym(h, "JS_EvalFunction");
    g_qjs.call = ffi::dlsym(h, "JS_Call");
    g_qjs.call_ctor = ffi::dlsym(h, "JS_CallConstructor");
    g_qjs.to_cstr2 = ffi::dlsym(h, "JS_ToCStringLen2");
    g_qjs.free_cstr = ffi::dlsym(h, "JS_FreeCString");
    g_qjs.is_error = ffi::dlsym(h, "JS_IsError");
    g_qjs.has_exception = ffi::dlsym(h, "JS_HasException");
    g_qjs.get_exception = ffi::dlsym(h, "JS_GetException");
    g_qjs.throw_val = ffi::dlsym(h, "JS_Throw");
    g_qjs.free_value = ffi::dlsym(h, "__JS_FreeValue");
    g_qjs.set_mod_loader2 = ffi::dlsym(h, "JS_SetModuleLoaderFunc2");
    g_qjs.set_rej_tracker = ffi::dlsym(h, "JS_SetHostPromiseRejectionTracker");
    g_qjs.new_cfunc2 = ffi::dlsym(h, "JS_NewCFunction2");
    g_qjs.exec_job = ffi::dlsym(h, "JS_ExecutePendingJob");
    g_qjs.promise_state = ffi::dlsym(h, "JS_PromiseState");
    g_qjs.promise_result = ffi::dlsym(h, "JS_PromiseResult");
    g_qjs.get_own_props = ffi::dlsym(h, "JS_GetOwnPropertyNames");
    g_qjs.free_prop_enum = ffi::dlsym(h, "JS_FreePropertyEnum");
    g_qjs.strndup = ffi::dlsym(h, "js_strndup");
    if g_qjs.new_runtime == 0 || g_qjs.new_context == 0 || g_qjs.eval == 0 || g_qjs.free_value == 0 {
        return false;
    }
    g_qjs.loaded = true;
    true
}

fn cstr(s: const u8[:]) -> u64 {
    let p = ffi::alloc(s.len + 1);
    if s.len > 0 { let _ = ffi::write_bytes(p, s); }
    ffi::store_u8(p + (s.len as u64), 0);
    p
}

fn js_dup(v: JsVal) -> JsVal {
    if v.tag < 0 && v.u != 0 {
        let rc_p = v.u - 4;
        ffi::store_i32(rc_p, ffi::load_i32(rc_p) + 1);
    }
    v
}

fn js_free(ctx: u64, v: JsVal) {
    if v.tag < 0 && v.u != 0 {
        let rc_p = v.u - 4;
        let next = ffi::load_i32(rc_p) - 1;
        ffi::store_i32(rc_p, next);
        if next <= 0 {
            c_qjs_void_val(g_qjs.free_value, ctx, v);
        }
    }
}

fn js_string(ctx: u64, s: const u8[:]) -> JsVal {
    let p = cstr(s);
    let v = c_qjs_val_str(g_qjs.new_string_len, ctx, p, s.len as u64);
    ffi::free(p);
    v
}

fn js_text(ctx: u64, v: JsVal, out: u8[>..]&) {
    let slot = ffi::alloc(8);
    let p = c_qjs_to_cstr2(g_qjs.to_cstr2, ctx, slot, v, 0);
    let sz = ffi::load_u64(slot);
    ffi::free(slot);
    if p != 0 {
        if sz > 0 { let _ = ffi::bytes(p, sz as i64, out); }
        c_qjs_void_2(g_qjs.free_cstr, ctx, p);
    }
}

fn js_describe(ctx: u64, err: JsVal, out: u8[>..]&) {
    out.clear();
    js_text(ctx, err, out);
    if c_qjs_i32_val(g_qjs.is_error, ctx, err) != 0 {
        let sk = cstr("stack");
        let prop = c_qjs_val_prop(g_qjs.get_prop_str, ctx, err, sk);
        ffi::free(sk);
        if js_is_str(prop) {
            var stk: u8[>..] = [];
            js_text(ctx, prop, stk);
            if stk.len > 0 {
                out.push('\n');
                out.append(stk[..]);
            }
        }
        js_free(ctx, prop);
    }
    if out.len == 0 { out.append("JavaScript operation failed"); }
}

fn js_exception_text(ctx: u64, out: u8[>..]&) {
    let err = c_qjs_val_1(g_qjs.get_exception, ctx);
    js_describe(ctx, err, out);
    js_free(ctx, err);
}

// Non-variadic QuickJS error thrower (avoids variadic C ABI).
fn js_throw_named(ctx: u64, ctor_name: const u8[:], msg: const u8[:]) -> JsVal {
    let glob = c_qjs_val_1(g_qjs.get_global, ctx);
    let cn = cstr(ctor_name);
    let ctor = c_qjs_val_prop(g_qjs.get_prop_str, ctx, glob, cn);
    ffi::free(cn);
    js_free(ctx, glob);
    let mv = js_string(ctx, msg);
    let argv = ffi::alloc(16);
    ffi::store_u64(argv, mv.u);
    ffi::store_i64(argv + 8, mv.tag);
    let obj = c_qjs_call_ctor(g_qjs.call_ctor, ctx, ctor, 1, argv);
    ffi::free(argv);
    js_free(ctx, mv);
    js_free(ctx, ctor);
    if js_is_exc(obj) { return js_exception(); }
    c_qjs_val_val(g_qjs.throw_val, ctx, obj)
}

fn engine_new(out_rt: u64&, out_ctx: u64&) -> bool {
    out_rt = 0;
    out_ctx = 0;
    if !load_syms() { return false; }
    let rt = c_qjs_ptr_0(g_qjs.new_runtime);
    if rt == 0 { return false; }
    c_qjs_void_2(g_qjs.set_max_stack, rt, 4194304);
    let ctx = c_qjs_ptr_1(g_qjs.new_context, rt);
    if ctx == 0 {
        c_qjs_void_1(g_qjs.free_runtime, rt);
        return false;
    }
    out_rt = rt;
    out_ctx = ctx;
    true
}

fn engine_free(rt: u64, ctx: u64) {
    if ctx != 0 { c_qjs_void_1(g_qjs.free_context, ctx); }
    if rt != 0 { c_qjs_void_1(g_qjs.free_runtime, rt); }
}

// ---- UTF-8 validation & UTF-16 code-unit -> UTF-8 byte offset ---------------

fn utf8_char_len(s: const u8[:], pos: i64) -> i64 {
    if pos >= s.len { return 0; }
    let b0 = s[pos];
    if b0 < 128 { return 1; }
    if b0 >= 194 && b0 <= 223 {
        if pos + 1 < s.len && (s[pos + 1] & 192) == 128 { return 2; }
        return 0;
    }
    if b0 >= 224 && b0 <= 239 {
        if pos + 2 >= s.len { return 0; }
        let b1 = s[pos + 1];
        let b2 = s[pos + 2];
        if (b1 & 192) != 128 || (b2 & 192) != 128 { return 0; }
        if b0 == 224 && b1 < 160 { return 0; }
        if b0 == 237 && b1 >= 160 { return 0; } // UTF-16 surrogate
        return 3;
    }
    if b0 >= 240 && b0 <= 244 {
        if pos + 3 >= s.len { return 0; }
        let b1 = s[pos + 1];
        let b2 = s[pos + 2];
        let b3 = s[pos + 3];
        if (b1 & 192) != 128 || (b2 & 192) != 128 || (b3 & 192) != 128 { return 0; }
        if b0 == 240 && b1 < 144 { return 0; }
        if b0 == 244 && b1 > 143 { return 0; }
        return 4;
    }
    0
}

fn is_valid_utf8(s: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < s.len {
        let n = utf8_char_len(s, pos);
        if n == 0 { return false; }
        pos += n;
    }
    true
}

fn utf16_to_byte_offset(text: const u8[:], units: i64) -> i64 {
    var rem = units;
    var pos: i64 = 0;
    while rem > 0 && pos < text.len {
        var bytes: i64 = 1;
        var width: i64 = 1;
        if text[pos] >= 128 {
            let n = utf8_char_len(text, pos);
            if n > 0 {
                bytes = n;
                width = if n == 4 { 2 } else { 1 };
            }
        }
        if rem < width { break; }
        rem -= width;
        pos += bytes;
    }
    pos
}

// ---- Source Map v3 VLQ decoder & stack trace remapper -----------------------

fn b64_digit(c: u8) -> i32 {
    if c >= 'A' && c <= 'Z' { return (c - 'A') as i32; }
    if c >= 'a' && c <= 'z' { return (c - 'a') as i32 + 26; }
    if c >= '0' && c <= '9' { return (c - '0') as i32 + 52; }
    if c == '+' { return 62; }
    if c == '/' { return 63; }
    -1
}

fn origin_lines(mappings: const u8[:], lines: i64[>..]&) {
    lines.clear();
    lines.push(-1);
    var original: i64 = 0;
    var source:   i64 = 0;
    var pos:      i64 = 0;
    while pos < mappings.len {
        if mappings[pos] == ';' {
            lines.push(-1);
            pos += 1;
            continue;
        }
        var vals: i64[5] = [0, 0, 0, 0, 0];
        var cnt:  i64    = 0;
        while pos < mappings.len && mappings[pos] != ',' && mappings[pos] != ';' {
            if cnt == 5 { lines.clear(); return; }
            var bits:  u64 = 0;
            var shift: u32 = 0;
            loop {
                if pos >= mappings.len || shift >= 35 { lines.clear(); return; }
                let d = b64_digit(mappings[pos]);
                pos += 1;
                if d < 0 { lines.clear(); return; }
                bits = bits | (((d & 31) as u64) << shift);
                if (d & 32) == 0 { break; }
                shift += 5;
            }
            if bits > 4294967295 { lines.clear(); return; }
            let mag = (bits >> 1) as i64;
            vals[cnt] = if (bits & 1) != 0 { -mag } else { mag };
            cnt += 1;
        }
        if cnt != 1 && cnt != 4 && cnt != 5 { lines.clear(); return; }
        if cnt >= 4 {
            source += vals[1];
            original += vals[2];
            if source == 0 && original >= 0 && lines[lines.len - 1] < 0 {
                lines[lines.len - 1] = original;
            }
        }
        if pos < mappings.len && mappings[pos] == ',' { pos += 1; }
    }
}

fn remap_stack(error: u8[>..]&, generated: const u8[:], file: const u8[:],
               first: i64, lines: const i64[:]) {
    if lines.len == 0 { return; }
    let marker = str(" (", generated, ":");
    var out: u8[>..] = [];
    var pos: i64     = 0;
    while pos < error.len {
        let m = cordis_guest::find_from(error[..], pos, marker[..]);
        if m < 0 {
            out.append(error[pos..error.len]);
            break;
        }
        out.append(error[pos..m]);
        var p = m + marker.len;
        let dstart = p;
        var row: i64 = 0;
        while p < error.len && error[p] >= '0' && error[p] <= '9' {
            if row <= 100000000 { row = row * 10 + (error[p] - '0'); }
            p += 1;
        }
        if p == dstart || row < 1 || row > lines.len || lines[row - 1] < 0 {
            out.append(marker[..]);
            pos = m + marker.len;
            continue;
        }
        if p < error.len && error[p] == ':' {
            var q = p + 1;
            let cstart = q;
            while q < error.len && error[q] >= '0' && error[q] <= '9' { q += 1; }
            if q > cstart { p = q; }
        }
        out.append(" (");
        out.append(file);
        out.push(':');
        format(out, first + lines[row - 1]);
        pos = p;
    }
    error.clear();
    error.append(out[..]);
}

// ---- TypeScript Transpiler (typescript_compiler.h) --------------------------

const TRANSFORM_SCRIPT: const u8[:] =
    "(function (source, file, esm) {\n    const result = ts.transpileModule(source, {\n        fileName: file,\n        reportDiagnostics: true,\n        compilerOptions: {\n            target: ts.ScriptTarget.ES2022,\n            module: esm ? ts.ModuleKind.ESNext : ts.ModuleKind.CommonJS,\n            verbatimModuleSyntax: esm,\n            sourceMap: true,\n            inlineSources: true\n        }\n    });\n    const issue = result.diagnostics.find(d => d.category === ts.DiagnosticCategory.Error);\n    if (issue) {\n        return JSON.stringify({\n            error: ts.flattenDiagnosticMessageText(issue.messageText, \"\\n\"),\n            offset: issue.start === undefined ? 0 : issue.start\n        });\n    }\n    return JSON.stringify({ javascript: result.outputText, source_map: result.sourceMapText });\n})\n";

// Transpiler heap struct (32 bytes):
//   0: rt (u64)
//   8: ctx (u64)
//  16: fn.u (u64)
//  24: fn.tag (i64)

fn transpiler_new() -> u64 {
    let t = ffi::alloc(32);
    if t == 0 { return 0; }
    var rt:  u64 = 0;
    var ctx: u64 = 0;
    if engine_new(rt, ctx) {
        ffi::store_u64(t, rt);
        ffi::store_u64(t + 8, ctx);
    }
    ffi::store_i64(t + 24, JS_TAG_UNDEFINED);
    t
}

fn transpiler_free(t: u64) {
    if t == 0 { return; }
    let rt = ffi::load_u64(t);
    let ctx = ffi::load_u64(t + 8);
    if ctx != 0 {
        let fv = JsVal { u: ffi::load_u64(t + 16), tag: ffi::load_i64(t + 24) };
        js_free(ctx, fv);
    }
    engine_free(rt, ctx);
    ffi::free(t);
}

fn transpiler_load(t: u64, compiler_js: const u8[:], err: u8[>..]&) -> bool {
    err.clear();
    let ctx = if t != 0 { ffi::load_u64(t + 8) } else { 0 };
    if ctx == 0 {
        err.append("cannot create the TypeScript compiler context");
        return false;
    }
    let sc = cstr(compiler_js);
    let fn1 = cstr("typescript.js");
    let loaded = c_qjs_eval(g_qjs.eval, ctx, sc, compiler_js.len as u64, fn1, JS_EVAL_TYPE_GLOBAL);
    ffi::free(fn1);
    ffi::free(sc);
    if js_is_exc(loaded) {
        var ex: u8[>..] = [];
        js_exception_text(ctx, ex);
        err.append("cannot load TypeScript compiler: ");
        err.append(ex[..]);
        return false;
    }
    js_free(ctx, loaded);

    let tsc = cstr(TRANSFORM_SCRIPT);
    let fn2 = cstr("cordis-typescript-transform.js");
    let tf = c_qjs_eval(g_qjs.eval, ctx, tsc, TRANSFORM_SCRIPT.len as u64, fn2, JS_EVAL_TYPE_GLOBAL);
    ffi::free(fn2);
    ffi::free(tsc);
    if js_is_exc(tf) {
        var ex: u8[>..] = [];
        js_exception_text(ctx, ex);
        err.append("cannot load TypeScript transform: ");
        err.append(ex[..]);
        return false;
    }
    let old = JsVal { u: ffi::load_u64(t + 16), tag: ffi::load_i64(t + 24) };
    js_free(ctx, old);
    ffi::store_u64(t + 16, tf.u);
    ffi::store_i64(t + 24, tf.tag);
    true
}

fn transpiler_compile(t: u64, source: const u8[:], name: const u8[:], esm: bool,
                      packet_out: u8[>..]&, err: u8[>..]&) -> bool {
    packet_out.clear();
    err.clear();
    let ctx = if t != 0 { ffi::load_u64(t + 8) } else { 0 };
    if ctx == 0 {
        err.append("cannot create the TypeScript compiler context");
        return false;
    }
    let s_v = js_string(ctx, source);
    let f_v = js_string(ctx, name);
    if js_is_exc(s_v) || js_is_exc(f_v) {
        js_free(ctx, s_v);
        js_free(ctx, f_v);
        var ex: u8[>..] = [];
        js_exception_text(ctx, ex);
        err.append("cannot allocate TypeScript compiler inputs: ");
        err.append(ex[..]);
        return false;
    }
    let b_v = js_bool(esm);
    let argv = ffi::alloc(48);
    ffi::store_u64(argv, s_v.u); ffi::store_i64(argv + 8, s_v.tag);
    ffi::store_u64(argv + 16, f_v.u); ffi::store_i64(argv + 24, f_v.tag);
    ffi::store_u64(argv + 32, b_v.u); ffi::store_i64(argv + 40, b_v.tag);
    let tf = JsVal { u: ffi::load_u64(t + 16), tag: ffi::load_i64(t + 24) };
    let emitted = c_qjs_call(g_qjs.call, ctx, tf, js_undefined(), 3, argv);
    ffi::free(argv);
    js_free(ctx, f_v);
    js_free(ctx, s_v);
    if js_is_exc(emitted) {
        var ex: u8[>..] = [];
        js_exception_text(ctx, ex);
        err.append("TypeScript transform failed: ");
        err.append(ex[..]);
        return false;
    }
    js_text(ctx, emitted, packet_out);
    js_free(ctx, emitted);
    if c_qjs_i32_1(g_qjs.has_exception, ctx) != 0 {
        var ex: u8[>..] = [];
        js_exception_text(ctx, ex);
        err.append("cannot read TypeScript transform output: ");
        err.append(ex[..]);
        return false;
    }
    true
}

fn json_str_field(root: json::Node?, key: const u8[:], out: u8[>..]&) {
    out.clear();
    let m = json::member(root, key);
    if !m { return; }
    match m.val { Str s => { out.append(s.s); }, _ => {} }
}

fn json_error_offset(root: json::Node?, source: const u8[:]) -> i64 {
    let m = json::member(root, "offset");
    if !m { return 0; }
    var off: i64 = -1;
    match m.val {
        Int x => { off = x.v; },
        Num f => { off = f.v as! i64; },
        _ => {},
    }
    if off < 0 || off > source.len { return 0; }
    utf16_to_byte_offset(source, off)
}

// ---- Cordis TypeScript Project C-ABI types & indirect callers ---------------

struct CordisText {
    data: u64 = 0,
    size: u64 = 0,
}

struct CordisSource {
    path:     CordisText = CordisText {},
    contents: CordisText = CordisText {},
}

extern ptr fn c_ts_emit_text(fp: u64, sink: u64, text: CordisText) -> i32;
extern ptr fn c_ts_emit_module(fp: u64, sink: u64, out_ptr: u64) -> i32;
extern ptr fn c_ts_configure(fp: u64, st: u64, compiler: CordisText, err_cb: u64, sink: u64) -> i32;
extern ptr fn c_ts_compile(fp: u64, st: u64, mod_src: CordisSource, emit_cb: u64, sink: u64) -> i32;
extern ptr fn c_ts_read(fp: u64, host: u64, path: CordisText, out_src: u64, out_err: u64) -> i32;
extern ptr fn c_ts_write(fp: u64, host: u64, stream: i32, text: CordisText) -> i32;
extern ptr fn c_ts_run(fp: u64, st: u64, req_ptr: u64) -> i32;

fn cordis_text_of(s: const u8[:]) -> CordisText {
    CordisText { data: ffi::slice_ptr(s), size: s.len as u64 }
}

fn cordis_text_read(t: CordisText, out: u8[>..]&) {
    out.clear();
    if t.data != 0 && t.size > 0 {
        let _ = ffi::bytes(t.data, t.size as i64, out);
    }
}

fn cstr_read(p: u64, out: u8[>..]&) {
    out.clear();
    if p == 0 { return; }
    var n: i64 = 0;
    while ffi::load_u8(p + (n as u64)) != 0 { n += 1; }
    if n > 0 { let _ = ffi::bytes(p, n, out); }
}

fn lexically_normalize(p: const u8[:], out: u8[>..]&) {
    out.clear();
    if p.len == 0 { return; }
    let abs = p[0] == '/';
    var seg_off: i64[>..] = [];
    var seg_len: i64[>..] = [];
    var pos:     i64      = 0;
    while pos < p.len {
        while pos < p.len && p[pos] == '/' { pos += 1; }
        let start = pos;
        while pos < p.len && p[pos] != '/' { pos += 1; }
        let n = pos - start;
        if n == 0 { continue; }
        let seg = p[start..pos];
        if n == 1 && seg[0] == '.' { continue; }
        if n == 2 && seg[0] == '.' && seg[1] == '.' {
            if seg_off.len > 0 {
                let top_o = seg_off[seg_off.len - 1];
                let top_n = seg_len[seg_len.len - 1];
                if !(top_n == 2 && p[top_o] == '.' && p[top_o + 1] == '.') {
                    seg_off.pop();
                    seg_len.pop();
                    continue;
                }
            }
            if !abs {
                seg_off.push(start);
                seg_len.push(n);
            }
            continue;
        }
        seg_off.push(start);
        seg_len.push(n);
    }
    if abs { out.push('/'); }
    for i in 0..seg_off.len {
        if i > 0 { out.push('/'); }
        let o = seg_off[i];
        out.append(p[o..(o + seg_len[i])]);
    }
    if out.len == 0 { out.push('.'); }
}
