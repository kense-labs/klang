// Pure-K CPython source-transform provider (replaces extensions/cordis/src/python_transform.cpp).

namespace python_transform;

import std;
import os;
import ffi;
import cordis_python from "../pkg";

const PY_PROFILE = cordis_guest::Profile {
    language:        "python",
    title:           "Python",
    quoted_language: "\"python\"",
    reserved:        "__builtins__",
    module:          "cordis_python_guest_v1",
    extension:       ".py",
};

// State layout (40 bytes):
//   0..31: diag (32B)
//  32:     owns_python (i32)

fn original_offset(text: const u8[:], row: i64, column: i64) -> i64 {
    var start: i64 = 0;
    var line:  i64 = 1;
    while line < row {
        let nl = cordis_guest::find_from(text, start, "\n");
        if nl < 0 { return text.len; }
        start = nl + 1;
        line += 1;
    }
    var pt: i64 = 1;
    while pt < column && start < text.len && text[start] != '\n' {
        start += 1;
        while start < text.len && (text[start] & 192) == 128 { start += 1; }
        pt += 1;
    }
    start
}

fn py_attr_long(err_obj: u64, name: const u8[:], fallback: i64) -> i64 {
    let nc = cordis_python::cstr(name);
    let obj = cordis_python::c_py_ptr_2(cordis_python::g_py.obj_getattr_str, err_obj, nc);
    ffi::free(nc);
    var res = fallback;
    if obj != 0 {
        if cordis_python::c_py_i32_2(cordis_python::g_py.obj_isinstance, obj, cordis_python::g_py.long_type) == 1 {
            let v = cordis_python::c_py_i64_1(cordis_python::g_py.long_as_long, obj);
            if cordis_python::c_py_ptr_0(cordis_python::g_py.err_occurred) == 0 && v > 0 { res = v; }
        }
        cordis_python::decref(obj);
    }
    cordis_python::c_py_void_0(cordis_python::g_py.err_clear);
    res
}

fn compile_block(st: u64, code: const u8[:], source: const u8[:], path: const u8[:],
                 blk_start: i64, blk_body: i64, fail_off: i64&, fail_msg: u8[>..]&) -> bool {
    if cordis_graph::has_nul(code) {
        fail_off = blk_body;
        fail_msg.append("NUL in Python source");
        return false;
    }
    var init_err: u8[>..] = [];
    if cordis_service::fault_inject("cordis.py_tr.init_fail") || !cordis_python::load_syms(init_err) {
        fail_off = blk_start;
        fail_msg.append(init_err[..]);
        return false;
    }
    let was_init = cordis_python::c_py_i32_0(cordis_python::g_py.is_initialized) != 0;
    if cordis_service::fault_inject("cordis.py_tr.py_init_fail") || (!was_init && !cordis_python::initialize(init_err)) {
        fail_off = blk_start;
        fail_msg.append(init_err[..]);
        return false;
    }
    if !was_init && ffi::load_i32(st + 32) == 0 { ffi::store_i32(st + 32, 1); }
    let first, _ = cordis_guest::position_of(source, blk_body);
    let gil = cordis_python::c_py_i32_0(cordis_python::g_py.gil_ensure);
    let padded = cordis_python::padded_cstr(code, first);
    let path_c = cordis_python::cstr(path);
    let prog = cordis_python::c_py_compile(cordis_python::g_py.compile_string, padded, path_c, cordis_python::PY_FILE_INPUT);
    ffi::free(padded);
    ffi::free(path_c);
    if prog != 0 {
        cordis_python::decref(prog);
        cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
        return true;
    }
    let err_obj = if cordis_service::fault_inject("cordis.py_tr.no_err") { 0 } else {
        cordis_python::c_py_ptr_0(cordis_python::g_py.err_get_raised)
    };
    if err_obj == 0 {
        cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
        fail_off = blk_body;
        fail_msg.append("Python compilation failed");
        return false;
    }
    let row = py_attr_long(err_obj, "lineno", first);
    let col = py_attr_long(err_obj, "offset", 1);
    let off = original_offset(source, row, col);
    let mc = cordis_python::cstr("msg");
    var mobj = if cordis_service::fault_inject("cordis.py_tr.no_msg") { 0 } else {
        cordis_python::c_py_ptr_2(cordis_python::g_py.obj_getattr_str, err_obj, mc)
    };
    ffi::free(mc);
    if mobj == 0 {
        cordis_python::c_py_void_0(cordis_python::g_py.err_clear);
        mobj = cordis_python::c_py_ptr_1(cordis_python::g_py.obj_str, err_obj);
    }
    var detail: u8[>..] = [];
    cordis_python::unicode_to_bytes(mobj, detail);
    cordis_python::decref(mobj);
    cordis_python::decref(err_obj);
    cordis_python::c_py_void_0(cordis_python::g_py.err_clear);
    cordis_python::c_py_void_i32(cordis_python::g_py.gil_release, gil);
    fail_off = off;
    fail_msg.append("Python syntax error: ");
    fail_msg.append(if detail.len > 0 { detail[..] } else { "cannot compile guest source" });
    false
}

export raw "k_py_tr_start" fn py_tr_start(out_st: u64) -> i32 {
    let st = ffi::alloc(40);
    if st == 0 { return 1; }
    cordis_guest::diag_clear(st);
    if out_st != 0 { ffi::store_u64(out_st, st); }
    0
}

export raw "k_py_tr_stop" fn py_tr_stop(st: u64) {
    if st == 0 { return; }
    if ffi::load_i32(st + 32) != 0 && cordis_python::g_py.loaded {
        let _ = cordis_python::c_py_i32_0(cordis_python::g_py.gil_ensure);
        let _ = cordis_python::c_py_i32_0(cordis_python::g_py.finalize_ex);
    }
    cordis_guest::diag_clear(st);
    ffi::free(st);
}

export raw "k_py_tr_last_err" fn py_tr_last_err(st: u64, emit: u64, sink: u64) -> i32 {
    cordis_guest::diag_report(st, emit, sink)
}

export raw "k_py_tr_transform" fn py_tr_transform(st: u64, req: u64, emit: u64, sink: u64) -> i32 {
    cordis_guest::diag_clear(st);
    var native: u8[>..] = [];
    let _ = cordis_guest::request_tracked_input(req, "runtime", native);
    var rt_path: u8[>..] = [];
    cordis_guest::runtime_asset_path(PY_PROFILE, rt_path);

    let sources = ffi::load_u64(req);
    let src_cnt = ffi::load_u64(req + 8);
    var pool:           u8[>..]                        = [];
    var modules:        cordis_guest::EmittedFile[>..] = [];
    var artifacts:      cordis_guest::EmittedFile[>..] = [];
    var spans:          cordis_guest::EmittedSpan[>..] = [];
    var guests:         cordis_guest::EmittedFile[>..] = [];
    var bridge:         u8[>..]                        = [];
    var blocks_emitted: i64                            = 0;

    var si: u64 = 0;
    while si < src_cnt {
        let base = sources + si * 32;
        var spath: u8[>..] = [];
        var src:   u8[>..] = [];
        let pp = ffi::load_u64(base); let pl = ffi::load_u64(base + 8);
        let cp = ffi::load_u64(base + 16); let cl = ffi::load_u64(base + 24);
        if pp != 0 && pl > 0 { let _ = ffi::bytes(pp, pl as i64, spath); }
        if cp != 0 && cl > 0 { let _ = ffi::bytes(cp, cl as i64, src); }

        var scan = cordis_guest::ScanResult {};
        if !cordis_guest::scan_blocks(src[..], PY_PROFILE, scan) {
            let ln, col = cordis_guest::position_of(src[..], scan.fail_off);
            cordis_guest::diag_set(st, si as! i32, ln, col, scan.fail_msg[..]);
            return 1;
        }
        var mpath: u8[>..] = [];
        cordis_guest::module_path(spath[..], mpath);
        let mpath_sp = cordis_graph::pool_put(pool, mpath[..]);
        var out_txt: u8[>..] = [];
        if scan.blocks.len > 0 {
            out_txt.append("import ");
            out_txt.append(PY_PROFILE.module);
            out_txt.append(";\n");
        }
        var rest: i64 = 0;
        for bi in 0..scan.blocks.len {
            let blk = scan.blocks[bi];
            if native.len == 0 {
                let ln, col = cordis_guest::position_of(src[..], blk.start);
                cordis_guest::diag_set(st, si as! i32, ln, col, "Python requires the tracked runtime input");
                return 1;
            }
            let num = blocks_emitted;
            blocks_emitted += 1;
            let code = src[blk.body..(blk.body + blk.code_len)];
            var foff: i64     = 0;
            var fmsg: u8[>..] = [];
            if !compile_block(st, code, src[..], spath[..], blk.start, blk.body, foff, fmsg) {
                let ln, col = cordis_guest::position_of(src[..], foff);
                cordis_guest::diag_set(st, si as! i32, ln, col, fmsg[..]);
                return 1;
            }
            if bridge.len == 0 { cordis_guest::append_bridge_header(bridge, PY_PROFILE, rt_path[..]); }
            let bln, _ = cordis_guest::position_of(src[..], blk.body);
            cordis_guest::append_wrapper(bridge, PY_PROFILE, scan, blk, num, spath[..], bln, code);
            let gname = str(PY_PROFILE.language, "/block-", num, PY_PROFILE.extension);
            guests.push(cordis_guest::EmittedFile {
                path: cordis_graph::pool_put(pool, gname[..]),
                text: cordis_graph::pool_put(pool, code),
            });
            if blk.start > rest {
                spans.push(cordis_guest::EmittedSpan {
                    gen_path: mpath_sp, gen_off: out_txt.len, src_idx: si as i64,
                    orig_off: rest, size: blk.start - rest,
                });
                out_txt.append(src[rest..blk.start]);
            }
            spans.push(cordis_guest::EmittedSpan {
                gen_path: mpath_sp, gen_off: out_txt.len, src_idx: si as i64,
                orig_off: blk.start, size: 5,
            });
            out_txt.append(PY_PROFILE.module);
            out_txt.append("::block_");
            format(out_txt, num);
            out_txt.push('(');
            for ai in 0..blk.bind_len {
                if ai > 0 { out_txt.append(", "); }
                let b = scan.bindings[blk.bind_off + ai];
                if b.end > b.start {
                    spans.push(cordis_guest::EmittedSpan {
                        gen_path: mpath_sp, gen_off: out_txt.len, src_idx: si as i64,
                        orig_off: b.start, size: b.end - b.start,
                    });
                    out_txt.append(src[b.start..b.end]);
                }
            }
            out_txt.push(')');
            rest = blk.end;
        }
        if src.len > rest {
            spans.push(cordis_guest::EmittedSpan {
                gen_path: mpath_sp, gen_off: out_txt.len, src_idx: si as i64,
                orig_off: rest, size: src.len - rest,
            });
            out_txt.append(src[rest..src.len]);
        }
        modules.push(cordis_guest::EmittedFile {
            path: mpath_sp,
            text: cordis_graph::pool_put(pool, out_txt[..]),
        });
        si += 1;
    }

    if bridge.len > 0 {
        let bpath = str(PY_PROFILE.module, ".k");
        modules.push(cordis_guest::EmittedFile {
            path: cordis_graph::pool_put(pool, bpath[..]),
            text: cordis_graph::pool_put(pool, bridge[..]),
        });
        artifacts.push(cordis_guest::EmittedFile {
            path: cordis_graph::pool_put(pool, rt_path[..]),
            text: cordis_graph::pool_put(pool, native[..]),
        });
        for gi in 0..guests.len { artifacts.push(guests[gi]); }
    }
    cordis_guest::emit_source_result(pool[..], modules[..], artifacts[..], spans[..], emit, sink)
}

var g_api_ptr: u64 = 0;

fn entry() -> u64 {
    if g_api_ptr == 0 {
        let p = ffi::alloc(40);
        ffi::store_u32(p, 1);
        ffi::store_u32(p + 4, 40);
        ffi::store_u64(p + 8, c_fn_ptr(py_tr_start));
        ffi::store_u64(p + 16, c_fn_ptr(py_tr_stop));
        ffi::store_u64(p + 24, c_fn_ptr(py_tr_transform));
        ffi::store_u64(p + 32, c_fn_ptr(py_tr_last_err));
        g_api_ptr = p;
    }
    g_api_ptr
}
