// Pure-K verified native library loader and Cordis service lifecycle manager
// (replaces src/shared_library.cpp and extensions/cordis/src/service.h).

namespace cordis_service;

import std;
import os;
import ffi;
import .cordis_graph;

// Error classification codes matching Cordis GraphError semantics.
const ERR_OK:         i32 = 0;
const ERR_CHANGED:    i32 = 1;
const ERR_ACTIVATION: i32 = 2;
const ERR_ABI:        i32 = 3;

// Foreign task ABI v1 constants (src/runtime/runtime_tasks.h).
const FT_ABI_VERSION:    u32 = 1;
const FT_BASE_SIZE:      u32 = 56;
const FT_READY_SIZE:     u32 = 64;
const TASK_POLL_PENDING: i32 = 0;
const TASK_POLL_READY:   i32 = 1;
const TASK_POLL_ERROR:   i32 = 2;
const TASK_EMPTY:        i32 = 0;
const TASK_CREATED:      i32 = 1;
const TASK_PENDING:      i32 = 2;
const TASK_DRAINING:     i32 = 3;
const TASK_SUCCEEDED:    i32 = 4;
const TASK_FAILED:       i32 = 5;
const TASK_CANCELLED:    i32 = 6;
const TASK_WAKE_READY:   u32 = 1;
const TASK_WAKE_CANCEL:  u32 = 2;

fn fault_inject(name: const u8[:]) -> bool {
    var v: u8[>..] = [];
    if !env("K_TEST_FAULT_INJECT", v) || v.len == 0 { return false; }
    var pos: i64 = 0;
    while pos <= v.len {
        var end = pos;
        while end < v.len && v[end] != ',' { end += 1; }
        if cordis_graph::bytes_eq(v[pos..end], name) { return true; }
        pos = end + 1;
    }
    false
}

fn lazy_mutex_init(slot: u64) -> u64 {
    let fresh = ffi::mutex_new();
    if ffi::atomic_cas_i64(slot, 0, fresh as! i64) { return fresh; }
    ffi::mutex_free(fresh);
    return ffi::atomic_load_i64(slot) as! u64;
}

fn lazy_mutex(buf: const u8[:]) -> u64 {
    let slot = (ffi::slice_ptr(buf) + 7) & (~(7 as u64));
    let cur = ffi::atomic_load_i64(slot);
    if cur != 0 { return cur as! u64; }
    return lazy_mutex_init(slot);
}

fn path_basename(path: const u8[:]) -> const u8[:] {
    var last: i64 = -1;
    for i in 0..path.len {
        if path[i] == '/' || path[i] == '\\' { last = i; }
    }
    if last < 0 { return path; }
    path[(last + 1)..path.len]
}

fn is_win() -> bool {
    var hos: u8[>..] = [];
    if !host_os(hos) { return false; }
    cordis_graph::bytes_eq(hos[..], "windows")
}

// Reads `path`, verifies its SHA-256 matches `expected_sha256`, and writes an
// isolated private snapshot directory/file (reused for native libraries and ONNX runtime).
fn snapshot_verified_file(path: const u8[:], expected_sha256: const u8[:],
                          out_snap_dir: u8[>..]&, out_snap_file: u8[>..]&,
                          err_msg: u8[>..]&) -> i32 {
    out_snap_dir.clear();
    out_snap_file.clear();
    err_msg.clear();
    var bytes: u8[>..] = [];
    if stat_kind(path, true) != 1 || !read_file(path, bytes) {
        err_msg.append("cannot read native input ");
        err_msg.append(path);
        return ERR_ACTIVATION;
    }
    var digest: u8[>..] = [];
    cordis_graph::sha256_hex(bytes[..], digest);
    if !cordis_graph::bytes_eq(digest[..], expected_sha256) {
        err_msg.append("native input changed before loading: ");
        err_msg.append(path);
        return ERR_CHANGED;
    }

    let pfx = if expected_sha256.len >= 16 { expected_sha256[0..16] } else { expected_sha256 };
    let created = create_temp_dir(str("klang-verified-", pfx, "-")[..], out_snap_dir);
    if !created {
        err_msg.append("cannot allocate a private native snapshot directory");
        return ERR_ACTIVATION;
    }
    let base = path_basename(path);
    let snap = str(out_snap_dir[..], "/", if base.len > 0 { base } else { "provider.lib" });
    if !write_file(snap[..], bytes[..]) {
        let _ = delete_dir(out_snap_dir[..]);
        out_snap_dir.clear();
        err_msg.append("cannot write native snapshot ");
        err_msg.append(snap[..]);
        return ERR_ACTIVATION;
    }
    if !is_win() {
        let _ = chmod(out_snap_dir[..], 448); // 0700
        let _ = chmod(snap[..], 256);         // 0400
    }
    out_snap_file.append(snap[..]);
    ERR_OK
}

// Reads `path`, verifies its SHA-256 matches `expected_sha256` (when non-empty),
// writes an isolated private snapshot to avoid TOCTOU, and opens it via dlopen.
fn open_library(path: const u8[:], expected_sha256: const u8[:],
                out_handle: u64&, out_snap_dir: u8[>..]&, out_snap_file: u8[>..]&,
                err_msg: u8[>..]&) -> i32 {
    out_handle = 0;
    out_snap_dir.clear();
    out_snap_file.clear();
    err_msg.clear();

    var load_path: u8[>..] = [];
    if expected_sha256.len > 0 {
        let src_rc = snapshot_verified_file(path, expected_sha256, out_snap_dir, out_snap_file, err_msg);
        if src_rc != ERR_OK { return src_rc; }
        load_path.append(out_snap_file[..]);
    } else {
        load_path.append(path);
    }

    let h = ffi::dlopen(load_path[..]);
    if h == 0 {
        var why: u8[>..] = [];
        ffi::dlerror(why);
        err_msg.append("cannot load ");
        err_msg.append(load_path[..]);
        err_msg.append(": ");
        err_msg.append(if why.len > 0 { why[..] } else { "unknown error" });
        cleanup_snapshot(out_snap_dir[..], out_snap_file[..]);
        out_snap_dir.clear();
        out_snap_file.clear();
        return ERR_ACTIVATION;
    }
    out_handle = h;
    ERR_OK
}

fn cleanup_snapshot(snap_dir: const u8[:], snap_file: const u8[:]) {
    if snap_dir.len == 0 { return; }
    if !is_win() {
        let _ = chmod(snap_dir, 448);
        if snap_file.len > 0 { let _ = chmod(snap_file, 384); }
    }
    if snap_file.len > 0 { let _ = delete_file(snap_file); }
    let _ = delete_dir(snap_dir);
}

fn close_library(handle: u64, snap_dir: const u8[:], snap_file: const u8[:]) {
    if handle != 0 { ffi::dlclose(handle); }
    cleanup_snapshot(snap_dir, snap_file);
}

// ---- Generic C-ABI provider start/stop/entry helpers ------------------------

extern ptr fn call_entry_v1(fp: u64) -> u64;
extern ptr fn call_start_v1(fp: u64, out_state_ptr: u64) -> i32;
extern ptr fn call_stop_v1(fp: u64, state: u64);

fn load_and_start_provider(path: const u8[:], expected_sha256: const u8[:],
                           service_name:       const u8[:], entry_sym: const u8[:],
                           provider_id:        const u8[:], expected_abi: u32, min_struct_size: u32,
                           required_fn_offset: i64,
                           out_handle:         u64&, out_api: u64&, out_state: u64&,
                           out_snap_dir:       u8[>..]&, out_snap_file: u8[>..]&,
                           err_msg: u8[>..]&) -> i32 {
    out_handle = 0;
    out_api = 0;
    out_state = 0;
    let rc = open_library(path, expected_sha256, out_handle, out_snap_dir, out_snap_file, err_msg);
    if rc != ERR_OK { return rc; }

    let entry = ffi::dlsym(out_handle, entry_sym);
    if entry == 0 {
        err_msg.append(path);
        err_msg.append(" has no ");
        err_msg.append(entry_sym);
        err_msg.append(" entry");
        close_library(out_handle, out_snap_dir[..], out_snap_file[..]);
        out_handle = 0;
        out_snap_dir.clear();
        out_snap_file.clear();
        return ERR_ABI;
    }

    let api = call_entry_v1(entry);
    var abi_ok = api != 0;
    var start_fp: u64 = 0;
    var stop_fp:  u64 = 0;
    if abi_ok {
        let ver = ffi::load_u32(api);
        let sz = ffi::load_u32(api + 4);
        if ver != expected_abi || sz < min_struct_size || sz < 24 ||
           (required_fn_offset >= 0 && (required_fn_offset as u32) + 8 > sz) {
            abi_ok = false;
        } else {
            start_fp = ffi::load_u64(api + 8);
            stop_fp = ffi::load_u64(api + 16);
            let req_fp = if required_fn_offset >= 0 { ffi::load_u64(api + (required_fn_offset as u64)) } else { 1 };
            if start_fp == 0 || stop_fp == 0 || req_fp == 0 {
                abi_ok = false;
            }
        }
    }
    if !abi_ok {
        err_msg.append("incompatible Cordis ");
        err_msg.append(service_name);
        err_msg.append(" ABI in ");
        err_msg.append(path);
        close_library(out_handle, out_snap_dir[..], out_snap_file[..]);
        out_handle = 0;
        out_snap_dir.clear();
        out_snap_file.clear();
        return ERR_ABI;
    }

    let state_slot = ffi::alloc(8);
    if state_slot == 0 {
        err_msg.append("out of memory");
        close_library(out_handle, out_snap_dir[..], out_snap_file[..]);
        out_handle = 0;
        out_snap_dir.clear();
        out_snap_file.clear();
        return ERR_ACTIVATION;
    }
    let st_rc = call_start_v1(start_fp, state_slot);
    let state = ffi::load_u64(state_slot);
    ffi::free(state_slot);
    if st_rc != 0 {
        // Cordis ABI contract: stop is called once after start, including after a failed start.
        call_stop_v1(stop_fp, state);
        err_msg.append("Cordis ");
        err_msg.append(service_name);
        err_msg.append(" provider ");
        err_msg.append(provider_id);
        err_msg.append(" failed to start (status ");
        format(err_msg, st_rc);
        err_msg.push(')');
        close_library(out_handle, out_snap_dir[..], out_snap_file[..]);
        out_handle = 0;
        out_snap_dir.clear();
        out_snap_file.clear();
        return ERR_ACTIVATION;
    }
    out_api = api;
    out_state = state;
    ERR_OK
}

fn stop_and_close_provider(handle: u64, api: u64, state: u64,
                           snap_dir: const u8[:], snap_file: const u8[:]) {
    if api != 0 {
        let stop_fp = ffi::load_u64(api + 16);
        if stop_fp != 0 { call_stop_v1(stop_fp, state); }
    }
    close_library(handle, snap_dir, snap_file);
}

// ---- Ref-counted Provider Generations & PinnedForeignTask -------------------
//
// Control block (24 bytes):
//   0: strong (i64, atomic)
//   8: weak   (i64, atomic; starts at 1 for the strong group)
//  16: gen    (u64, pointer to Gen struct, cleared when strong drops to 0)
//
// Gen struct (96 bytes):
//   0: handle    (u64)
//   8: api       (u64)
//  16: state     (u64)
//  24: id_ptr    (u64, NUL-terminated heap string)
//  32: id_len    (i64)
//  40: sdir_ptr  (u64, NUL-terminated heap string)
//  48: sdir_len  (i64)
//  56: sfile_ptr (u64, NUL-terminated heap string)
//  64: sfile_len (i64)
//  72: deps_ptr  (u64, array of strong ctrl u64s)
//  80: deps_len  (i64)
//  88: reserved  (u64)

fn heap_dup_str(s: const u8[:]) -> u64 {
    if s.len == 0 { return 0; }
    let p = ffi::alloc(s.len + 1);
    if p == 0 { return 0; }
    let _ = ffi::write_bytes(p, s);
    ffi::store_u8(p + (s.len as u64), 0);
    p
}

fn gen_new(id: const u8[:], handle: u64, api: u64, state: u64,
           sdir: const u8[:], sfile: const u8[:], deps: const u64[:]) -> u64 {
    let ctrl = ffi::alloc(24);
    let gen = ffi::alloc(96);
    if ctrl == 0 || gen == 0 {
        ffi::free(ctrl);
        ffi::free(gen);
        return 0;
    }
    let id_p = heap_dup_str(id);
    let sdir_p = heap_dup_str(sdir);
    let sfile_p = heap_dup_str(sfile);
    var dp: u64 = 0;
    if deps.len > 0 { dp = ffi::alloc(deps.len * 8); }
    if (id.len > 0 && id_p == 0) || (sdir.len > 0 && sdir_p == 0) ||
       (sfile.len > 0 && sfile_p == 0) || (deps.len > 0 && dp == 0) {
        ffi::free(dp);
        ffi::free(sfile_p);
        ffi::free(sdir_p);
        ffi::free(id_p);
        ffi::free(ctrl);
        ffi::free(gen);
        return 0;
    }
    ffi::store_i64(ctrl, 1);
    ffi::store_i64(ctrl + 8, 1);
    ffi::store_u64(ctrl + 16, gen);
    ffi::store_u64(gen, handle);
    ffi::store_u64(gen + 8, api);
    ffi::store_u64(gen + 16, state);
    ffi::store_u64(gen + 24, id_p);
    ffi::store_i64(gen + 32, id.len);
    ffi::store_u64(gen + 40, sdir_p);
    ffi::store_i64(gen + 48, sdir.len);
    ffi::store_u64(gen + 56, sfile_p);
    ffi::store_i64(gen + 64, sfile.len);
    if deps.len > 0 {
        for i in 0..deps.len {
            let d = deps[i];
            if d != 0 { let _ = gen_retain(d); }
            ffi::store_u64(dp + ((i * 8) as u64), d);
        }
        ffi::store_u64(gen + 72, dp);
        ffi::store_i64(gen + 80, deps.len);
    }
    ctrl
}

fn gen_retain(ctrl: u64) -> u64 {
    if ctrl == 0 { return 0; }
    let _ = ffi::atomic_add_i64(ctrl, 1);
    ctrl
}

fn gen_weak_retain(ctrl: u64) -> u64 {
    if ctrl == 0 { return 0; }
    let _ = ffi::atomic_add_i64(ctrl + 8, 1);
    ctrl
}

fn gen_weak_release(ctrl: u64) {
    if ctrl == 0 { return; }
    if ffi::atomic_add_i64(ctrl + 8, -1) == 1 {
        ffi::free(ctrl);
    }
}

fn gen_weak_expired(ctrl: u64) -> bool {
    ctrl == 0 || ffi::atomic_load_i64(ctrl) == 0
}

fn gen_weak_lock(ctrl: u64) -> u64 {
    if ctrl == 0 { return 0; }
    loop {
        let s = ffi::atomic_load_i64(ctrl);
        if s <= 0 { return 0; }
        if ffi::atomic_cas_i64(ctrl, s, s + 1) { return ctrl; }
    }
}

fn gen_api(ctrl: u64) -> u64 {
    if ctrl == 0 { return 0; }
    let gen = ffi::load_u64(ctrl + 16);
    if gen == 0 { 0 } else { ffi::load_u64(gen + 8) }
}

fn gen_state(ctrl: u64) -> u64 {
    if ctrl == 0 { return 0; }
    let gen = ffi::load_u64(ctrl + 16);
    if gen == 0 { 0 } else { ffi::load_u64(gen + 16) }
}

fn gen_id(ctrl: u64, out: u8[>..]&) {
    if ctrl == 0 { return; }
    let gen = ffi::load_u64(ctrl + 16);
    if gen == 0 { return; }
    let p = ffi::load_u64(gen + 24);
    let n = ffi::load_i64(gen + 32);
    if p != 0 && n > 0 { let _ = ffi::bytes(p, n, out); }
}

fn gen_snap_file(ctrl: u64, out: u8[>..]&) {
    if ctrl == 0 { return; }
    let gen = ffi::load_u64(ctrl + 16);
    if gen == 0 { return; }
    let p = ffi::load_u64(gen + 56);
    let n = ffi::load_i64(gen + 64);
    if p != 0 && n > 0 { let _ = ffi::bytes(p, n, out); }
}

fn gen_snap_file_ptr(ctrl: u64) -> u64 {
    if ctrl == 0 { return 0; }
    let gen = ffi::load_u64(ctrl + 16);
    if gen == 0 { 0 } else { ffi::load_u64(gen + 56) }
}

fn gen_release(ctrl: u64) {
    if ctrl == 0 { return; }
    var stack: u64[>..] = [];
    stack.push(ctrl);
    while stack.len > 0 {
        let cur = stack[stack.len - 1];
        stack.pop();
        if cur == 0 { continue; }
        if ffi::atomic_add_i64(cur, -1) != 1 { continue; }
        let gen = ffi::load_u64(cur + 16);
        ffi::store_u64(cur + 16, 0);
        if gen != 0 {
            let handle = ffi::load_u64(gen);
            let api = ffi::load_u64(gen + 8);
            let state = ffi::load_u64(gen + 16);
            let id_p = ffi::load_u64(gen + 24);
            let sdir_p = ffi::load_u64(gen + 40);
            let sdir_n = ffi::load_i64(gen + 48);
            let sfile_p = ffi::load_u64(gen + 56);
            let sfile_n = ffi::load_i64(gen + 64);
            let deps_p = ffi::load_u64(gen + 72);
            let deps_n = ffi::load_i64(gen + 80);

            var sdir:  u8[>..] = [];
            var sfile: u8[>..] = [];
            if sdir_p != 0 && sdir_n > 0 { let _ = ffi::bytes(sdir_p, sdir_n, sdir); }
            if sfile_p != 0 && sfile_n > 0 { let _ = ffi::bytes(sfile_p, sfile_n, sfile); }
            stop_and_close_provider(handle, api, state, sdir[..], sfile[..]);

            // Push dependencies so LIFO pops them in reverse order (last dep stopped first).
            if deps_p != 0 && deps_n > 0 {
                for di in 0..deps_n {
                    let dep = ffi::load_u64(deps_p + ((di * 8) as u64));
                    if dep != 0 { stack.push(dep); }
                }
                ffi::free(deps_p);
            }
            ffi::free(id_p);
            ffi::free(sdir_p);
            ffi::free(sfile_p);
            ffi::free(gen);
        }
        gen_weak_release(cur);
    }
}

fn verified_file_gen(path: const u8[:], expected_sha256: const u8[:],
                     out_ctrl: u64&, err_msg: u8[>..]&) -> i32 {
    out_ctrl = 0;
    var sdir:  u8[>..] = [];
    var sfile: u8[>..] = [];
    let rc = snapshot_verified_file(path, expected_sha256, sdir, sfile, err_msg);
    if rc != ERR_OK { return rc; }
    var empty_deps: u64[>..] = [];
    let c = gen_new("", 0, 0, 0, sdir[..], sfile[..], empty_deps[..]);
    if c == 0 {
        cleanup_snapshot(sdir[..], sfile[..]);
        err_msg.append("out of memory");
        return ERR_ACTIVATION;
    }
    out_ctrl = c;
    ERR_OK
}

fn start_static_provider(entry_fp: u64, service_name: const u8[:], provider_id: const u8[:],
                         expected_abi: u32, min_struct_size: u32, required_fn_offset: i64,
                         deps: const u64[:], out_ctrl: u64&, err_msg: u8[>..]&) -> i32 {
    out_ctrl = 0;
    err_msg.clear();
    if entry_fp == 0 {
        err_msg.append("missing static Cordis ");
        err_msg.append(service_name);
        err_msg.append(" entry");
        return ERR_ABI;
    }
    let api = call_entry_v1(entry_fp);
    var abi_ok = api != 0;
    var start_fp: u64 = 0;
    var stop_fp:  u64 = 0;
    if abi_ok {
        let ver = ffi::load_u32(api);
        let sz = ffi::load_u32(api + 4);
        if ver != expected_abi || sz < min_struct_size || sz < 24 ||
           (required_fn_offset >= 0 && (required_fn_offset as u32) + 8 > sz) {
            abi_ok = false;
        } else {
            start_fp = ffi::load_u64(api + 8);
            stop_fp = ffi::load_u64(api + 16);
            let req_fp = if required_fn_offset >= 0 { ffi::load_u64(api + (required_fn_offset as u64)) } else { 1 };
            if start_fp == 0 || stop_fp == 0 || req_fp == 0 {
                abi_ok = false;
            }
        }
    }
    if !abi_ok {
        err_msg.append("incompatible Cordis ");
        err_msg.append(service_name);
        err_msg.append(" ABI in ");
        err_msg.append(provider_id);
        return ERR_ABI;
    }
    let state_slot = ffi::alloc(8);
    if state_slot == 0 { err_msg.append("out of memory"); return ERR_ACTIVATION; }
    let st_rc = call_start_v1(start_fp, state_slot);
    let state = ffi::load_u64(state_slot);
    ffi::free(state_slot);
    if st_rc != 0 {
        call_stop_v1(stop_fp, state);
        err_msg.append("Cordis ");
        err_msg.append(service_name);
        err_msg.append(" provider ");
        err_msg.append(provider_id);
        err_msg.append(" failed to start (status ");
        format(err_msg, st_rc);
        err_msg.push(')');
        return ERR_ACTIVATION;
    }
    let c = gen_new(provider_id, 0, api, state, "", "", deps);
    if c == 0 {
        call_stop_v1(stop_fp, state);
        err_msg.append("out of memory");
        return ERR_ACTIVATION;
    }
    out_ctrl = c;
    ERR_OK
}

// Foreign task C-ABI indirect callers + PinnedForeignTask wrapper.
extern ptr fn call_ft_poll(fp: u64, frame: u64, result: u64) -> i32;
extern ptr fn call_ft_cancel(fp: u64, frame: u64);
extern ptr fn call_ft_drain(fp: u64, frame: u64) -> bool;
extern ptr fn call_ft_finish(fp: u64, frame: u64, state: i32, started: bool);
extern ptr fn call_ft_arm(fp: u64, frame: u64, waker: u64) -> bool;
extern ptr fn call_waker_signal(fp: u64, ctx: u64, flags: u32);

fn wake_waker_at(waker_slot: u64, flags: u32) {
    if waker_slot == 0 { return; }
    let ctx = ffi::load_u64(waker_slot);
    let sig = ffi::load_u64(waker_slot + 8);
    if sig != 0 { call_waker_signal(sig, ctx, flags); }
}

fn foreign_task_valid(op: u64) -> bool {
    if op == 0 { return false; }
    let ver = ffi::load_u32(op);
    let sz = ffi::load_u32(op + 4);
    let poll_fp = ffi::load_u64(op + 24);
    let drain_fp = ffi::load_u64(op + 40);
    let finish_fp = ffi::load_u64(op + 48);
    ver == FT_ABI_VERSION && sz >= FT_BASE_SIZE && poll_fp != 0 && drain_fp != 0 && finish_fp != 0
}

fn foreign_task_arm(op: u64, waker: u64) -> bool {
    if op == 0 { return false; }
    let sz = ffi::load_u32(op + 4);
    if sz < FT_READY_SIZE { return false; }
    let arm_fp = ffi::load_u64(op + 56);
    if arm_fp == 0 { return false; }
    call_ft_arm(arm_fp, ffi::load_u64(op + 16), waker)
}

fn foreign_task_discard(token: u64) {
    if !foreign_task_valid(token) { return; }
    let finish_fp = ffi::load_u64(token + 48);
    let frame = ffi::load_u64(token + 16);
    call_ft_finish(finish_fp, frame, TASK_CANCELLED, false);
}

// PinnedForeignTask layout (80 bytes):
//   0..63: k_foreign_task_ready
//  64:     ctrl (strong ref)
//  72:     inner_op (const k_foreign_task *)
export raw "k_cordis_pft_poll" fn pft_poll(frame: u64, result: u64) -> i32 {
    let op = ffi::load_u64(frame + 72);
    call_ft_poll(ffi::load_u64(op + 24), ffi::load_u64(op + 16), result)
}

export raw "k_cordis_pft_cancel" fn pft_cancel(frame: u64) {
    let op = ffi::load_u64(frame + 72);
    let cfp = ffi::load_u64(op + 32);
    if cfp != 0 { call_ft_cancel(cfp, ffi::load_u64(op + 16)); }
}

export raw "k_cordis_pft_drain" fn pft_drain(frame: u64) -> bool {
    let op = ffi::load_u64(frame + 72);
    call_ft_drain(ffi::load_u64(op + 40), ffi::load_u64(op + 16))
}

export raw "k_cordis_pft_finish" fn pft_finish(frame: u64, state: i32, started: bool) {
    let ctrl = ffi::load_u64(frame + 64);
    let op = ffi::load_u64(frame + 72);
    ffi::free(frame);
    call_ft_finish(ffi::load_u64(op + 48), ffi::load_u64(op + 16), state, started);
    gen_release(ctrl);
}

export raw "k_cordis_pft_arm" fn pft_arm(frame: u64, waker: u64) -> bool {
    let op = ffi::load_u64(frame + 72);
    foreign_task_arm(op, waker)
}

fn pin_foreign_task(ctrl: u64, inner_op: u64) -> u64 {
    if ctrl == 0 || !foreign_task_valid(inner_op) { return 0; }
    let box = if fault_inject("cordis.foreign_task.alloc_fail") { 0 } else { ffi::alloc(80) };
    if box == 0 {
        let finish_fp = ffi::load_u64(inner_op + 48);
        call_ft_finish(finish_fp, ffi::load_u64(inner_op + 16), TASK_CANCELLED, false);
        return 0;
    }
    let _ = gen_retain(ctrl);
    ffi::store_u32(box, FT_ABI_VERSION);
    ffi::store_u32(box + 4, FT_READY_SIZE);
    ffi::store_u64(box + 8, ffi::load_u64(inner_op + 8));
    ffi::store_u64(box + 16, box);
    ffi::store_u64(box + 24, c_fn_ptr(pft_poll));
    ffi::store_u64(box + 32, c_fn_ptr(pft_cancel));
    ffi::store_u64(box + 40, c_fn_ptr(pft_drain));
    ffi::store_u64(box + 48, c_fn_ptr(pft_finish));
    ffi::store_u64(box + 56, c_fn_ptr(pft_arm));
    ffi::store_u64(box + 64, ctrl);
    ffi::store_u64(box + 72, inner_op);
    box
}
