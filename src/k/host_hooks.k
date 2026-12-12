// Pure-K host hook dispatch table for the self-hosted K compiler.
// Replaces 50+ scattered `extern fn klang_sh_*` declarations with a single
// pointer table bound at startup by `k_main.c` / `k_lsp_test` / `k_core_unit_test`.
// When unbound (e.g. `k test src/k/selfhost_test.k`), safe pure-K defaults apply
// so `selfhost_test.k` requires zero C stub files.

import std;
import os;
import ffi;

var g_hh_tbl: u64 = 0;

// C-ABI slot offsets in KHostApiTable (33 u64 function pointers, 264 bytes):
//   0: host_set(ptr, len)
//   8: host_set_u64(val)
//  16: reply_len() -> i64
//  24: reply_copy(ptr, len)
//  32: err_len() -> i64
//  40: err_copy(ptr, len)
//  48: version()
//  56: build_paths()  [packs stdlib\0tcclib\0ext_lib\0ext_pkg\0]
//  64: builtin_blessed()
//  72: builtin_count() -> i64
//  80: builtin_info(idx) -> i64
//  88: set_binary_stdio()
//  96: fast_exit(code)
// 104: runtime_file(ptr, len) -> i64
// 112: exe_path()
// 120: path_identity(ptr, len, include_ctime)
// 128: lock_acquire(ptr, len, mode) -> i64
// 136: lock_release(handle)
// 144: lock_keep(handle)
// 152: exchange_dirs(ap, al, bp, bl) -> i64
// 160: rename_path(ap, al, bp, bl) -> i64
// 168: stack_low() -> i64
// 176: compile_shader_raw(sp, sl, pp, pl, stage) -> i64
// 184: jit_clear()
// 192: jit_add_builtin(idx)
// 200: jit_add_sym(np, nl, addr)
// 208: jit_prepare(cp, cl, lp, ll, pp, pl, ap, al, dp, dl, is_debug)
// 216: dap_proc_spawn(pp, pl) -> i64
// 224: dap_proc_read_stdout(buf, cap) -> i64
// 232: dap_proc_read_stderr(buf, cap) -> i64
// 240: dap_proc_write_stdin(buf, len) -> i64
// 248: dap_proc_terminate()
// 256: dap_proc_join_destroy()

extern ptr fn c_hh_v0(fp: u64);
extern ptr fn c_hh_v1_i64(fp: u64, a: i64);
extern ptr fn c_hh_v1_u64(fp: u64, a: u64);
extern ptr fn c_hh_v_sl(fp: u64, p: const u8&, n: i64);
extern ptr fn c_hh_v_sl_i64(fp: u64, p: const u8&, n: i64, a: i64);
extern ptr fn c_hh_v_sl_u64(fp: u64, p: const u8&, n: i64, a: u64);
extern ptr fn c_hh_i64_0(fp: u64) -> i64;
extern ptr fn c_hh_i64_1(fp: u64, a: i64) -> i64;
extern ptr fn c_hh_i64_sl(fp: u64, p: const u8&, n: i64) -> i64;
extern ptr fn c_hh_i64_sl_i64(fp: u64, p: const u8&, n: i64, a: i64) -> i64;
extern ptr fn c_hh_i64_sl2(fp: u64, p1: const u8&, n1: i64, p2: const u8&, n2: i64) -> i64;
extern ptr fn c_hh_i64_sl2_i64(fp: u64, p1: const u8&, n1: i64, p2: const u8&, n2: i64, a: i64) -> i64;
extern ptr fn c_hh_jit_prepare(fp: u64, cp: const u8&, cl: i64, lp: const u8&, ll: i64, pp: const u8&, pl: i64,
                               ap: const u8&, al: i64, dp: const u8&, dl: i64, is_debug: i64);

extern ptr fn c_hh_copy(fp: u64, dst: u8&, n: i64);
extern ptr fn c_hh_read(fp: u64, dst: u8&, n: i64) -> i64;

// An empty input still calls the hook, for example to clear a reply.
// Supply a stable byte without indexing the empty slice.
let hh_empty_byte: u8 = 0;

fn hh_input(data: const u8[:]) -> const u8& {
    if data.len == 0 { return hh_empty_byte; }
    return data[0];
}

fn hh_bind(tbl: u64) { g_hh_tbl = tbl; }

fn hh_slot(off: u64) -> u64 {
    if g_hh_tbl == 0 { return 0; }
    ffi::load_u64(g_hh_tbl + off)
}

fn klang_sh_host_set(data: const u8[:]) {
    let fp = hh_slot(0);
    if fp != 0 { c_hh_v_sl(fp, hh_input(data), data.len); }
}

fn klang_sh_host_set_u64(val: u64) {
    let fp = hh_slot(8);
    if fp != 0 { c_hh_v1_u64(fp, val); }
}

fn klang_sh_host_reply_len() -> i64 {
    let fp = hh_slot(16);
    if fp == 0 { 0 } else { c_hh_i64_0(fp) }
}

fn klang_sh_host_reply_copy(dst: u8[:]) {
    let fp = hh_slot(24);
    if fp != 0 && dst.len > 0 { c_hh_copy(fp, dst[0], dst.len); }
}

fn klang_sh_host_err_len() -> i64 {
    let fp = hh_slot(32);
    if fp == 0 { 0 } else { c_hh_i64_0(fp) }
}

fn klang_sh_host_err_copy(dst: u8[:]) {
    let fp = hh_slot(40);
    if fp != 0 && dst.len > 0 { c_hh_copy(fp, dst[0], dst.len); }
}

fn klang_sh_host_version() {
    let fp = hh_slot(48);
    if fp != 0 { c_hh_v0(fp); }
}

fn klang_sh_host_build_paths() {
    let fp = hh_slot(56);
    if fp != 0 { c_hh_v0(fp); }
}

fn klang_sh_host_builtin_blessed() {
    let fp = hh_slot(64);
    if fp != 0 { c_hh_v0(fp); }
}

fn klang_sh_host_builtin_count() -> i64 {
    let fp = hh_slot(72);
    if fp == 0 { 0 } else { c_hh_i64_0(fp) }
}

fn klang_sh_host_builtin_info(idx: i64) -> i64 {
    let fp = hh_slot(80);
    if fp == 0 { 0 } else { c_hh_i64_1(fp, idx) }
}

fn klang_sh_host_set_binary_stdio() {
    let fp = hh_slot(88);
    if fp != 0 { c_hh_v0(fp); }
}

fn klang_sh_host_fast_exit(code: i64) {
    let fp = hh_slot(96);
    if fp != 0 { c_hh_v1_i64(fp, code); }
    else { exit(code as! i32); }
}

fn klang_sh_host_runtime_file(name: const u8[:]) -> i64 {
    let fp = hh_slot(104);
    if fp == 0 { 0 } else { c_hh_i64_sl(fp, hh_input(name), name.len) }
}

fn klang_sh_host_exe_path() {
    let fp = hh_slot(112);
    if fp != 0 { c_hh_v0(fp); }
}

fn klang_sh_host_path_identity(path: const u8[:], include_ctime: i64) {
    let fp = hh_slot(120);
    if fp != 0 { c_hh_v_sl_i64(fp, hh_input(path), path.len, include_ctime); }
}

fn hh_lock_acquire_raw(path: const u8[:], mode: i64) -> i64 {
    let fp = hh_slot(128);
    if fp == 0 { 1 } else { c_hh_i64_sl_i64(fp, hh_input(path), path.len, mode) }
}

fn klang_sh_host_lock_release(handle: i64) {
    let fp = hh_slot(136);
    if fp != 0 { c_hh_v1_i64(fp, handle); }
}

fn klang_sh_host_lock_keep(handle: i64) {
    let fp = hh_slot(144);
    if fp != 0 { c_hh_v1_i64(fp, handle); }
}

fn klang_sh_host_exchange_dirs(a: const u8[:], b: const u8[:]) -> i64 {
    let fp = hh_slot(152);
    if fp == 0 { 0 } else { c_hh_i64_sl2(fp, hh_input(a), a.len, hh_input(b), b.len) }
}

fn klang_sh_host_rename(a: const u8[:], b: const u8[:]) -> i64 {
    let fp = hh_slot(160);
    if fp != 0 { return c_hh_i64_sl2(fp, hh_input(a), a.len, hh_input(b), b.len); }
    if rename_file(a, b) { 1 } else { 0 }
}

fn hh_stack_low_raw() -> i64 {
    let fp = hh_slot(168);
    if fp == 0 { 0 } else { c_hh_i64_0(fp) }
}

fn hh_compile_shader_raw(source: const u8[:], path: const u8[:], stage: i64) -> i64 {
    let fp = hh_slot(176);
    if fp == 0 { 0 } else { c_hh_i64_sl2_i64(fp, hh_input(source), source.len, hh_input(path), path.len, stage) }
}

fn klang_sh_host_jit_clear() {
    let fp = hh_slot(184);
    if fp != 0 { c_hh_v0(fp); }
}

fn klang_sh_host_jit_add_builtin(idx: i64) {
    let fp = hh_slot(192);
    if fp != 0 { c_hh_v1_i64(fp, idx); }
}

fn hh_jit_add_sym(name: const u8[:], addr: u64) {
    let fp = hh_slot(200);
    if fp != 0 { c_hh_v_sl_u64(fp, hh_input(name), name.len, addr); }
}

fn klang_sh_host_jit_prepare(csrc: const u8[:], libpath: const u8[:], progname: const u8[:],
                             progargs_nul: const u8[:], debug_fns_nul: const u8[:], is_debug: i64) {
    let fp = hh_slot(208);
    if fp != 0 {
        c_hh_jit_prepare(fp, hh_input(csrc), csrc.len, hh_input(libpath), libpath.len,
                         hh_input(progname), progname.len, hh_input(progargs_nul), progargs_nul.len,
                         hh_input(debug_fns_nul), debug_fns_nul.len, is_debug);
    }
}

fn hh_dap_proc_spawn(path: const u8[:]) -> i64 {
    let fp = hh_slot(216);
    if fp == 0 { 0 } else { c_hh_i64_sl(fp, hh_input(path), path.len) }
}

fn hh_dap_proc_read_stdout(buf: u8[:]) -> i64 {
    let fp = hh_slot(224);
    if fp == 0 || buf.len == 0 { 0 } else { c_hh_read(fp, buf[0], buf.len) }
}

fn hh_dap_proc_read_stderr(buf: u8[:]) -> i64 {
    let fp = hh_slot(232);
    if fp == 0 || buf.len == 0 { 0 } else { c_hh_read(fp, buf[0], buf.len) }
}

fn hh_dap_proc_write_stdin(wire: const u8[:]) -> i64 {
    let fp = hh_slot(240);
    if fp == 0 { 0 } else { c_hh_i64_sl(fp, hh_input(wire), wire.len) }
}

fn hh_dap_proc_terminate() {
    let fp = hh_slot(248);
    if fp != 0 { c_hh_v0(fp); }
}

fn hh_dap_proc_join_destroy() {
    let fp = hh_slot(256);
    if fp != 0 { c_hh_v0(fp); }
}
