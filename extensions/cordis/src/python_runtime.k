// Pure-K CPython runtime bridge (replaces extensions/cordis/src/python_runtime.cpp).

namespace python_runtime;

import std;
import os;
import ffi;
import cordis_python from "../pkg";

var g_init_mu:   u64     = 0;
var g_init_done: bool    = false;
var g_init_err:  u8[>..] = [];

fn ensure_ready(err_out: u8[>..]&) -> bool {
    if g_init_mu == 0 { g_init_mu = ffi::mutex_new(); }
    ffi::mutex_lock(g_init_mu);
    if !g_init_done {
        let _ = cordis_python::initialize(g_init_err);
        g_init_done = true;
    }
    err_out.clear();
    err_out.append(g_init_err[..]);
    ffi::mutex_unlock(g_init_mu);
    err_out.len == 0
}

fn python_error(out: u8[>..]&) {
    out.clear();
    let err = cordis_python::c_py_ptr_0(cordis_python::g_py.err_get_raised);
    if err == 0 { out.append("Python operation failed"); return; }
    let tb_nm = cordis_python::cstr("traceback");
    let tb = cordis_python::c_py_ptr_1(cordis_python::g_py.import_module, tb_nm);
    ffi::free(tb_nm);
    if tb != 0 {
        let fn_nm = cordis_python::cstr("format_exception");
        let fmt = cordis_python::c_py_ptr_2(cordis_python::g_py.obj_getattr_str, tb, fn_nm);
        ffi::free(fn_nm);
        let lines = if fmt != 0 { cordis_python::c_py_ptr_2(cordis_python::g_py.obj_call_one_arg, fmt, err) } else { 0 };
        let empty = cordis_python::c_py_ptr_2i64(cordis_python::g_py.unicode_new, 0, 0);
        if lines != 0 && empty != 0 {
            let joined = cordis_python::c_py_ptr_2(cordis_python::g_py.unicode_join, empty, lines);
            cordis_python::unicode_to_bytes(joined, out);
            cordis_python::decref(joined);
        }
        cordis_python::decref(empty);
        cordis_python::decref(lines);
        cordis_python::decref(fmt);
        cordis_python::decref(tb);
        if out.len > 0 {
            cordis_python::decref(err);
            return;
        }
    }
    cordis_python::c_py_void_0(cordis_python::g_py.err_clear);
    let fb = cordis_python::c_py_ptr_1(cordis_python::g_py.obj_str, err);
    cordis_python::unicode_to_bytes(fb, out);
    cordis_python::decref(fb);
    cordis_python::decref(err);
    cordis_python::c_py_void_0(cordis_python::g_py.err_clear);
    if out.len == 0 { out.append("Python operation failed"); }
}

fn bind_input(base: u64) -> u64 {
    let kind = ffi::load_i64(base + 16);
    if kind == cordis_guest::KIND_INTEGER {
        return cordis_python::c_py_ptr_i64(cordis_python::g_py.long_from_ll, ffi::load_i64(base + 24));
    }
    let bp = ffi::load_u64(base + 24);
    let bl = ffi::load_i64(base + 32);
    if kind == cordis_guest::KIND_TEXT {
        let strict = cordis_python::cstr("strict");
        let obj = cordis_python::c_py_decode_utf8(cordis_python::g_py.unicode_decode_utf8, bp, bl, strict);
        ffi::free(strict);
        return obj;
    }
    cordis_python::c_py_bytes_from(cordis_python::g_py.bytes_from_str, bp, bl)
}

fn eval_v1(h: cordis_guest::GuestHandle, code_sl: cordis_guest::GuestSlice,
           file_sl: cordis_guest::GuestSlice, line: i64, kind: i32) -> i32 {
    let c = h.token;
    if c == 0 { return -1; }
    cordis_guest::call_clear_result(c);
    if !cordis_guest::slice_valid(code_sl) || !cordis_guest::slice_valid(file_sl) ||
       line < 1 || line > 2147483647 || kind < cordis_guest::KIND_INTEGER || kind > cordis_guest::KIND_BYTES {
        return -1;
    }
    var code: u8[>..] = [];
    var file: u8[>..] = [];
    if code_sl.len > 0 { let _ = ffi::bytes(code_sl.data, code_sl.len, code); }
    if file_sl.len > 0 { let _ = ffi::bytes(file_sl.data, file_sl.len, file); }
    if cordis_graph::has_nul(code[..]) || cordis_graph::has_nul(file[..]) { return -1; }
    if cordis_service::fault_inject("cordis.py_rt.oom") { return -1; }

    var rerr: u8[>..] = [];
    if !ensure_ready(rerr) || cordis_service::fault_inject("cordis.py_rt.init_fail") {
        cordis_guest::call_set_result(c, if rerr.len > 0 { rerr[..] } else { "cannot initialize CPython" });
        return 0;
    }
    let gil = cordis_python::c_py_i32_0(cordis_python::g_py.gil_ensure);
    let globals = cordis_python::c_py_ptr_0(cordis_python::g_py.dict_new);
    let padded = cordis_python::padded_cstr(code[..], line);
    let file_c = cordis_python::cstr(file[..]);
    let prog = cordis_python::c_py_compile(cordis_python::g_py.compile_string, padded, file_c, cordis_python::PY_FILE_INPUT);
    ffi::free(padded);
    ffi::free(file_c);
    if globals == 0 || prog == 0 {
        var perr: u8[>..] = [];
        python_error(perr);
        cordis_guest::call_set_result(c, perr[..]);
        cordis_python::decref(prog);
        cordis_python::decref(globals);
        cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
        return 0;
    }

    let ip = ffi::load_u64(c);
    let ilen = ffi::load_i64(c + 8);
    var bind_ok = true;
    for i in 0..ilen {
        let base = ip + ((i * 40) as u64);
        let val = bind_input(base);
        let rc = if val != 0 {
            cordis_python::c_py_i32_3(cordis_python::g_py.dict_set_item_str, globals, ffi::load_u64(base), val)
        } else { -1 };
        cordis_python::decref(val);
        if rc < 0 { bind_ok = false; break; }
    }
    if !bind_ok {
        var perr: u8[>..] = [];
        python_error(perr);
        cordis_guest::call_set_result(c, perr[..]);
        cordis_python::decref(prog);
        cordis_python::decref(globals);
        cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
        return 0;
    }

    let res = cordis_python::c_py_ptr_3(cordis_python::g_py.eval_code, prog, globals, globals);
    cordis_python::decref(prog);
    if res == 0 {
        var perr: u8[>..] = [];
        python_error(perr);
        cordis_guest::call_set_result(c, perr[..]);
        cordis_python::decref(globals);
        cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
        return 0;
    }
    cordis_python::decref(res);

    let ans_key = cordis_python::cstr("answer");
    let answer = cordis_python::c_py_ptr_2(cordis_python::g_py.dict_get_item_str, globals, ans_key);
    ffi::free(ans_key);
    if answer == 0 {
        cordis_guest::call_set_result(c, "Python block did not assign answer");
        cordis_python::decref(globals);
        cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
        return 0;
    }

    var ret: i32 = 0;
    if kind == cordis_guest::KIND_INTEGER && ffi::load_u64(answer + 8) == cordis_python::g_py.long_type {
        let ovf_slot = ffi::alloc(4);
        let num = cordis_python::c_py_i64_2(cordis_python::g_py.long_as_ll_ovf, answer, ovf_slot);
        let ovf = ffi::load_i32(ovf_slot);
        ffi::free(ovf_slot);
        if ovf != 0 || cordis_python::c_py_ptr_0(cordis_python::g_py.err_occurred) != 0 {
            cordis_python::c_py_void_0(cordis_python::g_py.err_clear);
            cordis_guest::call_set_result(c, "Python answer is outside i64");
        } else {
            ffi::store_i64(c + 16, num);
            ret = 1;
        }
    } else if kind == cordis_guest::KIND_TEXT &&
              cordis_python::c_py_i32_2(cordis_python::g_py.obj_isinstance, answer, cordis_python::g_py.unicode_type) == 1 {
        var txt: u8[>..] = [];
        cordis_python::unicode_to_bytes(answer, txt);
        if cordis_python::c_py_ptr_0(cordis_python::g_py.err_occurred) != 0 {
            var perr: u8[>..] = [];
            python_error(perr);
            cordis_guest::call_set_result(c, perr[..]);
        } else {
            cordis_guest::call_set_result(c, txt[..]);
            ret = 1;
        }
    } else if kind == cordis_guest::KIND_BYTES &&
              cordis_python::c_py_i32_2(cordis_python::g_py.obj_isinstance, answer, cordis_python::g_py.bytes_type) == 1 {
        let slots = ffi::alloc(16);
        let rc = cordis_python::c_py_i32_3(cordis_python::g_py.bytes_as_str_size, answer, slots, slots + 8);
        let bp = ffi::load_u64(slots);
        let bl = ffi::load_i64(slots + 8);
        ffi::free(slots);
        if rc == 0 {
            var bv: u8[>..] = [];
            if bp != 0 && bl > 0 { let _ = ffi::bytes(bp, bl, bv); }
            cordis_guest::call_set_result(c, bv[..]);
            ret = 1;
        } else {
            var perr: u8[>..] = [];
            python_error(perr);
            cordis_guest::call_set_result(c, perr[..]);
        }
    } else {
        cordis_guest::call_set_result(c, "Python answer has the wrong type");
    }
    cordis_python::decref(globals);
    cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
    ret
}
