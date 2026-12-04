// Pure-K CPython 3.12 dynamic binding shared by python_transform.k and python_runtime.k
// (replaces extensions/cordis/src/python_engine.h).

namespace cordis_python;

import std;
import os;
import ffi;
import .cordis_guest;

const PY_FILE_INPUT: i32 = 257;

struct PyStatus {
    kind:     i32 = 0,
    pad0:     i32 = 0,
    func:     u64 = 0,
    err_msg:  u64 = 0,
    exitcode: i32 = 0,
    pad1:     i32 = 0,
}

// ---- Indirect CPython C-API callers -----------------------------------------

extern ptr fn c_py_i32_0(fp: u64) -> i32;
extern ptr fn c_py_void_0(fp: u64);
extern ptr fn c_py_void_1(fp: u64, a: u64);
extern ptr fn c_py_void_i32(fp: u64, a: i32);
extern ptr fn c_py_ptr_0(fp: u64) -> u64;
extern ptr fn c_py_ptr_1(fp: u64, a: u64) -> u64;
extern ptr fn c_py_ptr_2(fp: u64, a: u64, b: u64) -> u64;
extern ptr fn c_py_ptr_3(fp: u64, a: u64, b: u64, c: u64) -> u64;
extern ptr fn c_py_i32_2(fp: u64, a: u64, b: u64) -> i32;
extern ptr fn c_py_i32_3(fp: u64, a: u64, b: u64, c: u64) -> i32;
extern ptr fn c_py_i64_1(fp: u64, a: u64) -> i64;
extern ptr fn c_py_i64_2(fp: u64, a: u64, b: u64) -> i64;
extern ptr fn c_py_ptr_i64(fp: u64, v: i64) -> u64;
extern ptr fn c_py_ptr_2i64(fp: u64, a: i64, b: u32) -> u64;
extern ptr fn c_py_compile(fp: u64, code: u64, file: u64, start: i32) -> u64;
extern ptr fn c_py_decode_utf8(fp: u64, data: u64, len: i64, errors: u64) -> u64;
extern ptr fn c_py_bytes_from(fp: u64, data: u64, len: i64) -> u64;
extern ptr fn c_py_status_1(fp: u64, cfg: u64) -> PyStatus;
extern ptr fn c_py_status_setbytes(fp: u64, cfg: u64, field: u64, val: u64) -> PyStatus;

struct PySyms {
    loaded:              bool = false,
    lib_h:               u64  = 0,
    is_initialized:      u64  = 0,
    cfg_init_isolated:   u64  = 0,
    cfg_set_bytes:       u64  = 0,
    cfg_clear:           u64  = 0,
    init_from_cfg:       u64  = 0,
    finalize_ex:         u64  = 0,
    eval_save_thread:    u64  = 0,
    gil_ensure:          u64  = 0,
    gil_release:         u64  = 0,
    decref:              u64  = 0,
    compile_string:      u64  = 0,
    eval_code:           u64  = 0,
    dict_new:            u64  = 0,
    dict_set_item_str:   u64  = 0,
    dict_get_item_str:   u64  = 0,
    err_occurred:        u64  = 0,
    err_clear:           u64  = 0,
    err_get_raised:      u64  = 0,
    obj_getattr_str:     u64  = 0,
    obj_str:             u64  = 0,
    obj_call_one_arg:    u64  = 0,
    obj_isinstance:      u64  = 0,
    import_module:       u64  = 0,
    unicode_as_utf8:     u64  = 0,
    unicode_decode_utf8: u64  = 0,
    unicode_new:         u64  = 0,
    unicode_join:        u64  = 0,
    long_from_ll:        u64  = 0,
    long_as_long:        u64  = 0,
    long_as_ll_ovf:      u64  = 0,
    bytes_from_str:      u64  = 0,
    bytes_as_str_size:   u64  = 0,
    long_type:           u64  = 0,
    unicode_type:        u64  = 0,
    bytes_type:          u64  = 0,
}

var g_py = PySyms {};
var g_py_lib_path:   u8[>..] = [];
var g_py_exe_path:   u8[>..] = [];
var g_cfg_size:      i64     = 0;
var g_off_site:      u64     = 0;
var g_off_bytecode:  u64     = 0;
var g_off_buffered:  u64     = 0;
var g_off_prog_name: u64     = 0;

fn configure(lib_path: const u8[:], exe_path: const u8[:], cfg_size: i64,
             off_site: u64, off_bytecode: u64, off_buffered: u64, off_prog_name: u64) {
    if g_py_lib_path.len > 0 { return; }
    g_py_lib_path.append(lib_path);
    g_py_exe_path.append(exe_path);
    g_cfg_size = cfg_size;
    g_off_site = off_site;
    g_off_bytecode = off_bytecode;
    g_off_buffered = off_buffered;
    g_off_prog_name = off_prog_name;
}

fn load_syms(err: u8[>..]&) -> bool {
    if g_py.loaded { return true; }
    let h = ffi::dlopen_global(g_py_lib_path[..]);
    if h == 0 {
        var why: u8[>..] = [];
        ffi::dlerror(why);
        err.clear();
        err.append("cannot load libpython ");
        err.append(g_py_lib_path[..]);
        if why.len > 0 { err.append(": "); err.append(why[..]); }
        return false;
    }
    g_py.lib_h = h;
    g_py.is_initialized = ffi::dlsym(h, "Py_IsInitialized");
    g_py.cfg_init_isolated = ffi::dlsym(h, "PyConfig_InitIsolatedConfig");
    g_py.cfg_set_bytes = ffi::dlsym(h, "PyConfig_SetBytesString");
    g_py.cfg_clear = ffi::dlsym(h, "PyConfig_Clear");
    g_py.init_from_cfg = ffi::dlsym(h, "Py_InitializeFromConfig");
    g_py.finalize_ex = ffi::dlsym(h, "Py_FinalizeEx");
    g_py.eval_save_thread = ffi::dlsym(h, "PyEval_SaveThread");
    g_py.gil_ensure = ffi::dlsym(h, "PyGILState_Ensure");
    g_py.gil_release = ffi::dlsym(h, "PyGILState_Release");
    g_py.decref = ffi::dlsym(h, "Py_DecRef");
    g_py.compile_string = ffi::dlsym(h, "Py_CompileString");
    g_py.eval_code = ffi::dlsym(h, "PyEval_EvalCode");
    g_py.dict_new = ffi::dlsym(h, "PyDict_New");
    g_py.dict_set_item_str = ffi::dlsym(h, "PyDict_SetItemString");
    g_py.dict_get_item_str = ffi::dlsym(h, "PyDict_GetItemString");
    g_py.err_occurred = ffi::dlsym(h, "PyErr_Occurred");
    g_py.err_clear = ffi::dlsym(h, "PyErr_Clear");
    g_py.err_get_raised = ffi::dlsym(h, "PyErr_GetRaisedException");
    g_py.obj_getattr_str = ffi::dlsym(h, "PyObject_GetAttrString");
    g_py.obj_str = ffi::dlsym(h, "PyObject_Str");
    g_py.obj_call_one_arg = ffi::dlsym(h, "PyObject_CallOneArg");
    g_py.obj_isinstance = ffi::dlsym(h, "PyObject_IsInstance");
    g_py.import_module = ffi::dlsym(h, "PyImport_ImportModule");
    g_py.unicode_as_utf8 = ffi::dlsym(h, "PyUnicode_AsUTF8AndSize");
    g_py.unicode_decode_utf8 = ffi::dlsym(h, "PyUnicode_DecodeUTF8");
    g_py.unicode_new = ffi::dlsym(h, "PyUnicode_New");
    g_py.unicode_join = ffi::dlsym(h, "PyUnicode_Join");
    g_py.long_from_ll = ffi::dlsym(h, "PyLong_FromLongLong");
    g_py.long_as_long = ffi::dlsym(h, "PyLong_AsLong");
    g_py.long_as_ll_ovf = ffi::dlsym(h, "PyLong_AsLongLongAndOverflow");
    g_py.bytes_from_str = ffi::dlsym(h, "PyBytes_FromStringAndSize");
    g_py.bytes_as_str_size = ffi::dlsym(h, "PyBytes_AsStringAndSize");
    g_py.long_type = ffi::dlsym(h, "PyLong_Type");
    g_py.unicode_type = ffi::dlsym(h, "PyUnicode_Type");
    g_py.bytes_type = ffi::dlsym(h, "PyBytes_Type");
    if g_py.is_initialized == 0 || g_py.init_from_cfg == 0 || g_py.compile_string == 0 ||
       g_py.decref == 0 || g_py.err_get_raised == 0 {
        err.clear();
        err.append("loaded libpython is missing required CPython 3.12 symbols");
        return false;
    }
    g_py.loaded = true;
    true
}

fn decref(obj: u64) {
    if obj != 0 { c_py_void_1(g_py.decref, obj); }
}

fn cstr(s: const u8[:]) -> u64 {
    let p = ffi::alloc(s.len + 1);
    if s.len > 0 { let _ = ffi::write_bytes(p, s); }
    ffi::store_u8(p + (s.len as u64), 0);
    p
}

fn initialize(err: u8[>..]&) -> bool {
    err.clear();
    if !load_syms(err) { return false; }
    if c_py_i32_0(g_py.is_initialized) != 0 { return true; }
    let cfg = ffi::alloc(if g_cfg_size > 0 { g_cfg_size } else { 1024 });
    if cfg == 0 { err.append("out of memory"); return false; }
    c_py_void_1(g_py.cfg_init_isolated, cfg);
    ffi::store_i32(cfg + g_off_site, 0);
    ffi::store_i32(cfg + g_off_bytecode, 0);
    ffi::store_i32(cfg + g_off_buffered, 0);
    let exe_c = cstr(g_py_exe_path[..]);
    var st = c_py_status_setbytes(g_py.cfg_set_bytes, cfg, cfg + g_off_prog_name, exe_c);
    ffi::free(exe_c);
    if st.kind == 0 { st = c_py_status_1(g_py.init_from_cfg, cfg); }
    if st.kind != 0 {
        if st.err_msg != 0 { let _ = ffi::cstr(st.err_msg, err); }
        if err.len == 0 { err.append("cannot initialize CPython"); }
        c_py_void_1(g_py.cfg_clear, cfg);
        ffi::free(cfg);
        return false;
    }
    c_py_void_1(g_py.cfg_clear, cfg);
    ffi::free(cfg);
    let _ = c_py_ptr_0(g_py.eval_save_thread);
    true
}

fn unicode_to_bytes(obj: u64, out: u8[>..]&) {
    if obj == 0 { return; }
    let sz_slot = ffi::alloc(8);
    let p = c_py_ptr_2(g_py.unicode_as_utf8, obj, sz_slot);
    let sz = ffi::load_i64(sz_slot);
    ffi::free(sz_slot);
    if p != 0 && sz > 0 { let _ = ffi::bytes(p, sz, out); }
}

fn padded_cstr(code: const u8[:], first_line: i64) -> u64 {
    let nls = if first_line > 1 { first_line - 1 } else { 0 };
    let p = ffi::alloc(nls + code.len + 1);
    for i in 0..nls { ffi::store_u8(p + (i as u64), '\n'); }
    if code.len > 0 { let _ = ffi::write_bytes(p + (nls as u64), code); }
    ffi::store_u8(p + ((nls + code.len) as u64), 0);
    p
}
