// Pure-K TypeScript source-transform provider (replaces extensions/cordis/src/typescript_transform.cpp).

namespace typescript_transform;

import std;
import os;
import ffi;
import json;
import cordis_qjs from "../pkg";

const TS_PROFILE = cordis_guest::Profile {
    language:        "typescript",
    title:           "TypeScript",
    quoted_language: "\"typescript\"",
    reserved:        "exports",
    module:          "cordis_typescript_guest_v1",
    extension:       ".ts",
};

export raw "k_ts_tr_start" fn ts_tr_start(out_st: u64) -> i32 {
    let st = ffi::alloc(32);
    if st == 0 { return 1; }
    cordis_guest::diag_clear(st);
    if out_st != 0 { ffi::store_u64(out_st, st); }
    0
}

export raw "k_ts_tr_stop" fn ts_tr_stop(st: u64) {
    if st == 0 { return; }
    cordis_guest::diag_clear(st);
    ffi::free(st);
}

export raw "k_ts_tr_last_err" fn ts_tr_last_err(st: u64, emit: u64, sink: u64) -> i32 {
    cordis_guest::diag_report(st, emit, sink)
}

export raw "k_ts_tr_transform" fn ts_tr_transform(st: u64, req: u64, emit: u64, sink: u64) -> i32 {
    cordis_guest::diag_clear(st);
    var native:      u8[>..] = [];
    var compiler_js: u8[>..] = [];
    let _ = cordis_guest::request_tracked_input(req, "runtime", native);
    let _ = cordis_guest::request_tracked_input(req, "compiler", compiler_js);
    var rt_path: u8[>..] = [];
    cordis_guest::runtime_asset_path(TS_PROFILE, rt_path);

    let sources = ffi::load_u64(req);
    let src_cnt = ffi::load_u64(req + 8);
    var pool:           u8[>..]                        = [];
    var modules:        cordis_guest::EmittedFile[>..] = [];
    var artifacts:      cordis_guest::EmittedFile[>..] = [];
    var spans:          cordis_guest::EmittedSpan[>..] = [];
    var guests:         cordis_guest::EmittedFile[>..] = [];
    var bridge:         u8[>..]                        = [];
    var blocks_emitted: i64                            = 0;
    var transpiler:     u64                            = 0;
    defer cordis_qjs::transpiler_free(transpiler);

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
        if !cordis_guest::scan_blocks(src[..], TS_PROFILE, scan) {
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
            out_txt.append(TS_PROFILE.module);
            out_txt.append(";\n");
        }
        var rest: i64 = 0;
        for bi in 0..scan.blocks.len {
            let blk = scan.blocks[bi];
            if native.len == 0 {
                let ln, col = cordis_guest::position_of(src[..], blk.start);
                cordis_guest::diag_set(st, si as! i32, ln, col, "TypeScript requires the tracked runtime input");
                return 1;
            }
            if transpiler == 0 {
                if compiler_js.len == 0 {
                    let ln, col = cordis_guest::position_of(src[..], blk.start);
                    cordis_guest::diag_set(st, si as! i32, ln, col, "TypeScript requires the tracked compiler input");
                    return 1;
                }
                transpiler = cordis_qjs::transpiler_new();
                var lerr: u8[>..] = [];
                if !cordis_qjs::transpiler_load(transpiler, compiler_js[..], lerr) {
                    let ln, col = cordis_guest::position_of(src[..], blk.start);
                    cordis_guest::diag_set(st, si as! i32, ln, col, lerr[..]);
                    return 1;
                }
                guests.push(cordis_guest::EmittedFile {
                    path: cordis_graph::pool_put(pool, "typescript/quickjs-license.txt"),
                    text: cordis_graph::pool_put(pool, cordis_qjs::g_qjs_license[..]),
                });
            }
            let num = blocks_emitted;
            blocks_emitted += 1;
            let code = src[blk.body..(blk.body + blk.code_len)];
            let bfile = str("block-", num, ".ts");
            var packet: u8[>..] = [];
            var cerr:   u8[>..] = [];
            if !cordis_qjs::transpiler_compile(transpiler, code, bfile[..], false, packet, cerr) {
                let ln, col = cordis_guest::position_of(src[..], blk.start);
                cordis_guest::diag_set(st, si as! i32, ln, col, cerr[..]);
                return 1;
            }
            var jdoc: json::Node[>..] = [];
            var jdec: u8[>..]         = [];
            let jroot, perr = json::parse(packet[..], jdoc, jdec);
            if !jroot {
                let ln, col = cordis_guest::position_of(src[..], blk.start);
                cordis_guest::diag_set(st, si as! i32, ln, col, if perr.len > 0 { perr[..] } else { "invalid JSON" });
                return 1;
            }
            var ts_err: u8[>..] = [];
            cordis_qjs::json_str_field(jroot, "error", ts_err);
            if ts_err.len > 0 {
                let eoff = blk.body + cordis_qjs::json_error_offset(jroot, code);
                let ln, col = cordis_guest::position_of(src[..], eoff);
                cordis_guest::diag_set(st, si as! i32, ln, col, str("TypeScript: ", ts_err[..])[..]);
                return 1;
            }
            var js_out: u8[>..] = [];
            var sm_out: u8[>..] = [];
            cordis_qjs::json_str_field(jroot, "javascript", js_out);
            cordis_qjs::json_str_field(jroot, "source_map", sm_out);
            let pfx = str(TS_PROFILE.language, "/block-", num);
            guests.push(cordis_guest::EmittedFile {
                path: cordis_graph::pool_put(pool, str(pfx[..], ".js")[..]),
                text: cordis_graph::pool_put(pool, js_out[..]),
            });
            guests.push(cordis_guest::EmittedFile {
                path: cordis_graph::pool_put(pool, str(pfx[..], ".js.map")[..]),
                text: cordis_graph::pool_put(pool, sm_out[..]),
            });
            guests.push(cordis_guest::EmittedFile {
                path: cordis_graph::pool_put(pool, str(pfx[..], ".ts")[..]),
                text: cordis_graph::pool_put(pool, code),
            });

            if bridge.len == 0 { cordis_guest::append_bridge_header(bridge, TS_PROFILE, rt_path[..]); }
            let bln, _ = cordis_guest::position_of(src[..], blk.body);
            cordis_guest::append_wrapper(bridge, TS_PROFILE, scan, blk, num, spath[..], bln, packet[..]);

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
            out_txt.append(TS_PROFILE.module);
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
        let bpath = str(TS_PROFILE.module, ".k");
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
        ffi::store_u64(p + 8, c_fn_ptr(ts_tr_start));
        ffi::store_u64(p + 16, c_fn_ptr(ts_tr_stop));
        ffi::store_u64(p + 24, c_fn_ptr(ts_tr_transform));
        ffi::store_u64(p + 32, c_fn_ptr(ts_tr_last_err));
        g_api_ptr = p;
    }
    g_api_ptr
}
