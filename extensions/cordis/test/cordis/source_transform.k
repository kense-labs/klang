// Pure-K source-transform test fixture (replaces extensions/cordis/test/cordis/source_transform.c).

import std;
import os;
import ffi;

extern ptr fn call_emit_src(fp: u64, ctx: u64, res: u64) -> i32;
extern ptr fn call_emit_diag(fp: u64, ctx: u64, diag: u64) -> i32;

const K_CORDIS_ERROR: u32 = 1;

var g_api: u64 = 0;

fn log_event(ev: const u8[:]) {
    var path: u8[>..] = [];
    if !env("K_CORDIS_SOURCE_TEST_LOG", path) || path.len == 0 { return; }
    let line = str(ev, "\n");
    let _ = append_file(path[..], line[..]);
}

fn ctext_eq(ptr: u64, sz: u64, expected: const u8[:]) -> bool {
    if sz != (expected.len as u64) { return false; }
    if sz == 0 { return true; }
    if ptr == 0 { return false; }
    var buf: u8[>..] = [];
    if !ffi::bytes(ptr, sz as! i64, buf) { return false; }
    for i in 0..expected.len {
        if buf[i] != expected[i] { return false; }
    }
    true
}

export raw "k_test_src_start" fn src_start(out_state: u64) -> i32 {
    let _ = out_state;
    log_event("start");
    0
}

export raw "k_test_src_stop" fn src_stop(state: u64) {
    let _ = state;
    log_event("stop");
}

export raw "k_test_src_transform" fn src_transform(state: u64, req: u64, emit: u64, ctx: u64) -> i32 {
    let _ = state;
    log_event("transform");
    if req == 0 { return 2; }
    let srcs = ffi::load_u64(req);
    let src_cnt = ffi::load_u64(req + 8);
    let inps = ffi::load_u64(req + 16);
    let inp_cnt = ffi::load_u64(req + 24);
    if src_cnt != 2 || inp_cnt != 1 || srcs == 0 || inps == 0 { return 2; }
    if !ctext_eq(ffi::load_u64(inps), ffi::load_u64(inps + 8), "rules") { return 2; }

    let s0_ptr = ffi::load_u64(srcs + 16);
    let s0_sz = ffi::load_u64(srcs + 24);
    let h_ptr = ffi::load_u64(srcs + 32 + 16);
    let h_sz = ffi::load_u64(srcs + 32 + 24);
    let rules_ptr = ffi::load_u64(inps + 16);
    let rules_sz = ffi::load_u64(inps + 24);

    if s0_sz <= 5 { return 3; }
    var s0_bytes: u8[>..] = [];
    if !ffi::bytes(s0_ptr, s0_sz as! i64, s0_bytes) { return 3; }
    let header = "show\n";
    for i in 0..5 {
        if s0_bytes[i] != header[i] { return 3; }
    }
    let body_len = s0_bytes.len - 5;

    let prefix = "import helper;\nfn main() { print(";
    let suffix = "); }\n";
    var mod_buf: u8[>..] = [];
    mod_buf.append(prefix);
    mod_buf.append(s0_bytes[5..s0_bytes.len]);
    mod_buf.append(suffix);

    if ctext_eq(rules_ptr, rules_sz, "diag-end") { return 8; }
    if ctext_eq(rules_ptr, rules_sz, "fail-status") { return 7; }
    if ctext_eq(rules_ptr, rules_sz, "null-emit") {
        return if call_emit_src(emit, ctx, 0) != 0 { 0 } else { 5 };
    }

    var mod0_name:  u8[>..] = "main.k";
    var mod1_name:  u8[>..] = "helper.k";
    var asset_name: u8[>..] = "guest/data.bin";
    var entry_name: u8[>..] = "main.k";
    var asset_data: u8[3]   = [0, 2, 255];

    if ctext_eq(rules_ptr, rules_sz, "escape") { asset_name.clear(); asset_name.append("../escape.bin"); }
    if ctext_eq(rules_ptr, rules_sz, "dup-mod") { mod1_name.clear(); mod1_name.append("MAIN.K"); }
    if ctext_eq(rules_ptr, rules_sz, "non-k") { mod1_name.clear(); mod1_name.append("helper.txt"); }
    if ctext_eq(rules_ptr, rules_sz, "no-entry") { entry_name.clear(); entry_name.append("missing.k"); }
    if ctext_eq(rules_ptr, rules_sz, "bad-entry") { entry_name.clear(); entry_name.append("../bad.k"); }

    // 2 modules (64 bytes)
    let mods = ffi::alloc(64);
    defer ffi::free(mods);
    ffi::store_u64(mods, ffi::slice_ptr(mod0_name[..]));
    ffi::store_u64(mods + 8, mod0_name.len as u64);
    ffi::store_u64(mods + 16, ffi::slice_ptr(mod_buf[..]));
    ffi::store_u64(mods + 24, mod_buf.len as u64);
    ffi::store_u64(mods + 32, ffi::slice_ptr(mod1_name[..]));
    ffi::store_u64(mods + 40, mod1_name.len as u64);
    ffi::store_u64(mods + 48, h_ptr);
    ffi::store_u64(mods + 56, h_sz);

    // 1 asset (32 bytes)
    let arts = ffi::alloc(32);
    defer ffi::free(arts);
    ffi::store_u64(arts, ffi::slice_ptr(asset_name[..]));
    ffi::store_u64(arts + 8, asset_name.len as u64);
    ffi::store_u64(arts + 16, ffi::slice_ptr(asset_data[..]));
    ffi::store_u64(arts + 24, 3);

    // 2 spans (96 bytes)
    let spans = ffi::alloc(96);
    defer ffi::free(spans);
    let bad_map = ctext_eq(rules_ptr, rules_sz, "bad-map");
    let overlap = ctext_eq(rules_ptr, rules_sz, "overlap");
    ffi::store_u64(spans, ffi::slice_ptr(mod0_name[..]));
    ffi::store_u64(spans + 8, mod0_name.len as u64);
    ffi::store_u64(spans + 16, prefix.len as u64);
    ffi::store_u64(spans + 24, 0);
    ffi::store_u64(spans + 32, if bad_map { s0_sz } else { 5 });
    ffi::store_u64(spans + 40, body_len as u64);
    if overlap {
        ffi::store_u64(spans + 48, ffi::slice_ptr(mod0_name[..]));
        ffi::store_u64(spans + 56, mod0_name.len as u64);
        ffi::store_u64(spans + 64, prefix.len as u64);
        ffi::store_u64(spans + 72, 0);
        ffi::store_u64(spans + 80, if bad_map { s0_sz } else { 5 });
        ffi::store_u64(spans + 88, body_len as u64);
    } else {
        ffi::store_u64(spans + 48, ffi::slice_ptr(mod1_name[..]));
        ffi::store_u64(spans + 56, mod1_name.len as u64);
        ffi::store_u64(spans + 64, 0);
        ffi::store_u64(spans + 72, 1);
        ffi::store_u64(spans + 80, 0);
        ffi::store_u64(spans + 88, h_sz);
    }

    // Result struct (64 bytes)
    let res = ffi::alloc(64);
    defer ffi::free(res);
    if ctext_eq(rules_ptr, rules_sz, "bad-slice") {
        ffi::store_u64(res, 0);
        ffi::store_u64(res + 8, 5);
    } else {
        ffi::store_u64(res, ffi::slice_ptr(entry_name[..]));
        ffi::store_u64(res + 8, entry_name.len as u64);
    }
    ffi::store_u64(res + 16, if ctext_eq(rules_ptr, rules_sz, "null-mods") { 0 } else { mods });
    ffi::store_u64(res + 24, arts);
    ffi::store_u64(res + 32, 2);
    ffi::store_u64(res + 40, 1);
    ffi::store_u64(res + 48, if ctext_eq(rules_ptr, rules_sz, "null-spans") { 0 } else { spans });
    ffi::store_u64(res + 56, 2);

    let accepted = call_emit_src(emit, ctx, res);
    var changed: u8[>..] = [];
    if env("K_CORDIS_SOURCE_TEST_CHANGE", changed) && changed.len > 0 {
        let _ = append_file(changed[..], "!");
    }
    if accepted != 0 { 0 } else { 5 }
}

export raw "k_test_src_last_error" fn src_last_error(state: u64, emit: u64, ctx: u64) -> i32 {
    let _ = state;
    var want: u8[>..] = [];
    if !env("K_CORDIS_SOURCE_TEST_DIAG_END", want) || want.len == 0 { return 0; }
    let msg = "ranged transform diagnostic";
    let d = ffi::alloc(40);
    if d == 0 { return 0; }
    defer ffi::free(d);
    ffi::store_i32(d, 0);
    ffi::store_i32(d + 4, 1);
    ffi::store_i32(d + 8, 1);
    ffi::store_i32(d + 12, 1);
    ffi::store_i32(d + 16, 4);
    ffi::store_u32(d + 20, K_CORDIS_ERROR);
    ffi::store_u64(d + 24, ffi::slice_ptr(msg));
    ffi::store_u64(d + 32, msg.len as u64);
    call_emit_diag(emit, ctx, d)
}

export raw "k_cordis_source_transform_v1" fn entry() -> u64 {
    if g_api == 0 {
        g_api = ffi::alloc(40);
        if g_api != 0 {
            ffi::store_u32(g_api, 1);
            ffi::store_u32(g_api + 4, 40);
            ffi::store_u64(g_api + 8, c_fn_ptr(src_start));
            ffi::store_u64(g_api + 16, c_fn_ptr(src_stop));
            ffi::store_u64(g_api + 24, c_fn_ptr(src_transform));
            ffi::store_u64(g_api + 32, c_fn_ptr(src_last_error));
        }
    }
    g_api
}
