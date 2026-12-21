// Pure-K LSP stdin transport, Content-Length framer, cancel queue, and
// dynamic compiler-extension loader (replaces 400 lines of src/k_host.c).
// All state shared with the stdin reader thread lives in heap memory guarded by g_lsp_io_mu.

import std;
import os;
import ffi;
import .strutil;
import .host_hooks;

// Message node layout (40 bytes on process heap):
//   0: body_ptr (u64)
//   8: body_len (i64; -1 = EOF)
//  16: id_ptr   (u64)
//  24: id_len   (i64)
//  32: next     (u64)
//
// Cancel node layout (24 bytes on process heap):
//   0: id_ptr   (u64)
//   8: id_len   (i64)
//  16: next     (u64)
//
// Cancel atomics (16 bytes on process heap):
//   0: cancel_flag   (i64, atomic)
//   8: cancel_active (i64, atomic)

var g_lsp_io_mu:          u64 = 0;
var g_lsp_io_cv:          u64 = 0;
var g_lsp_q_head:         u64 = 0;
var g_lsp_q_tail:         u64 = 0;
var g_lsp_cancelled:      u64 = 0;
var g_lsp_cancel_atomics: u64 = 0;

// Dynamic compiler extension state (e.g. libk_cordis_ext when -DK_ENABLE_CORDIS=ON).
var g_lsp_ext_probed:  bool = false;
var g_lsp_ext_fn:      u64  = 0;
var g_lsp_ext_free_fn: u64  = 0;

extern ptr fn c_lsp_ext_dispatch(fp: u64, ctx: u64, op: i64, a_ptr: u64, a_len: u64,
                                 b_ptr: u64, b_len: u64, rep_ptr_out: u64, rep_len_out: u64) -> i64;
extern ptr fn c_lsp_ext_free(fp: u64, p: u64);

fn lsp_io_init() {
    if g_lsp_io_mu != 0 { return; }
    g_lsp_io_mu = ffi::mutex_new();
    g_lsp_io_cv = ffi::cond_new();
    g_lsp_cancel_atomics = ffi::alloc(16);
    if g_lsp_cancel_atomics != 0 {
        ffi::atomic_store_i64(g_lsp_cancel_atomics, 0);
        ffi::atomic_store_i64(g_lsp_cancel_atomics + 8, 0);
    }
}

fn lsp_io_cancel_triggered() -> bool {
    if g_lsp_cancel_atomics == 0 { return false; }
    ffi::atomic_load_i64(g_lsp_cancel_atomics + 8) != 0 &&
    ffi::atomic_load_i64(g_lsp_cancel_atomics) != 0
}

fn lsp_io_clear_cancel() {
    if g_lsp_cancel_atomics != 0 { ffi::atomic_store_i64(g_lsp_cancel_atomics, 0); }
}

fn lsp_io_set_cancel_active(active: i64) {
    lsp_io_init();
    if g_lsp_cancel_atomics != 0 {
        ffi::atomic_store_i64(g_lsp_cancel_atomics + 8, if active != 0 { 1 } else { 0 });
    }
}

// ---- Minimal RFC-8259 top-level JSON field scanner --------------------------

fn lsp_j_skip_ws(s: const u8[:], pos: i64) -> i64 {
    var i = pos;
    while i < s.len && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n') { i += 1; }
    i
}

fn lsp_j_skip_str(s: const u8[:], pos: i64) -> i64 {
    if pos >= s.len || s[pos] != '"' { return s.len + 1; }
    var i = pos + 1;
    while i < s.len {
        if s[i] == '\\' { i += 2; }
        else if s[i] == '"' { return i + 1; }
        else { i += 1; }
    }
    s.len + 1
}

fn lsp_j_skip_val(s: const u8[:], pos: i64) -> i64 {
    var i = lsp_j_skip_ws(s, pos);
    if i >= s.len { return s.len + 1; }
    if s[i] == '"' { return lsp_j_skip_str(s, i); }
    if s[i] == '{' || s[i] == '[' {
        var depth: i64 = 0;
        while i < s.len {
            if s[i] == '"' {
                i = lsp_j_skip_str(s, i);
                if i > s.len { return s.len + 1; }
                continue;
            }
            if s[i] == '{' || s[i] == '[' { depth += 1; }
            else if s[i] == '}' || s[i] == ']' {
                depth -= 1;
                if depth == 0 { return i + 1; }
            }
            i += 1;
        }
        return s.len + 1;
    }
    while i < s.len && s[i] != ',' && s[i] != '}' && s[i] != ']' &&
          s[i] != ' ' && s[i] != '\t' && s[i] != '\r' && s[i] != '\n' {
        i += 1;
    }
    i
}

fn lsp_j_find_field(s: const u8[:], key: const u8[:]) -> bool, i64, i64 {
    var i = lsp_j_skip_ws(s, 0);
    if i >= s.len || s[i] != '{' { return false, 0, 0; }
    i += 1;
    loop {
        i = lsp_j_skip_ws(s, i);
        if i >= s.len || s[i] != '"' { return false, 0, 0; }
        let ks = i + 1;
        let ke = lsp_j_skip_str(s, i);
        if ke > s.len { return false, 0, 0; }
        let raw_k = s[ks..(ke - 1)];
        i = lsp_j_skip_ws(s, ke);
        if i >= s.len || s[i] != ':' { return false, 0, 0; }
        let vs = lsp_j_skip_ws(s, i + 1);
        let ve = lsp_j_skip_val(s, vs);
        if ve > s.len { return false, 0, 0; }
        if sh_bytes_eq(raw_k, key) { return true, vs, ve - vs; }
        i = lsp_j_skip_ws(s, ve);
        if i < s.len && s[i] == ',' { i += 1; continue; }
        return false, 0, 0;
    }
    return false, 0, 0;
}

fn lsp_j_eq_str(raw: const u8[:], lit: const u8[:]) -> bool {
    raw.len == lit.len + 2 && raw[0] == '"' && raw[raw.len - 1] == '"' &&
    sh_bytes_eq(raw[1..(raw.len - 1)], lit)
}

fn lsp_heap_dup(s: const u8[:]) -> u64 {
    if s.len <= 0 { return 0; }
    let p = ffi::alloc(s.len);
    if p != 0 { let _ = ffi::write_bytes(p, s); }
    p
}

fn lsp_q_push_locked(node: u64) {
    ffi::store_u64(node + 32, 0);
    if g_lsp_q_tail != 0 { ffi::store_u64(g_lsp_q_tail + 32, node); }
    else { g_lsp_q_head = node; }
    g_lsp_q_tail = node;
}

fn lsp_is_content_length_ci(line: const u8[:]) -> bool {
    if line.len < 15 { return false; }
    let pat = "content-length:";
    for i in 0..15 {
        var c = line[i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        if c != pat[i] { return false; }
    }
    true
}

fn lsp_read_framed(body: u8[>..]&) -> bool {
    var length: i64     = -1;
    var line:   u8[>..] = [];
    loop {
        line.clear();
        if !read_line(line) { return false; }
        if line.len == 0 { break; }
        if lsp_is_content_length_ci(line[..]) {
            var pos: i64 = 15;
            while pos < line.len && (line[pos] == ' ' || line[pos] == '\t') { pos += 1; }
            var v: i64 = 0;
            var any = false;
            while pos < line.len && line[pos] >= '0' && line[pos] <= '9' {
                if v <= 100000000 { v = v * 10 + (line[pos] - '0'); }
                any = true;
                pos += 1;
            }
            if any { length = v; }
        }
    }
    if length < 0 || length > 67108864 { return false; }
    body.clear();
    if length == 0 { return true; }
    if !read_stdin(body, length) || body.len != length { return false; }
    true
}

export raw "k_sh_lsp_reader" fn lsp_io_reader_entry(_arg: u64) {
    var body: u8[>..] = [];
    while lsp_read_framed(body) {
        let has_m, ms, ml = lsp_j_find_field(body[..], "method");
        let has_id, is_off, il = lsp_j_find_field(body[..], "id");
        let mslice = if has_m { body[ms..(ms + ml)] } else { "" };

        if has_m && lsp_j_eq_str(mslice, "$/cancelRequest") {
            let has_p, ps, pl = lsp_j_find_field(body[..], "params");
            if has_p {
                let has_cid, cs, cl = lsp_j_find_field(body[ps..(ps + pl)], "id");
                if has_cid && cl > 0 {
                    let cn = ffi::alloc(24);
                    if cn != 0 {
                        ffi::store_u64(cn, lsp_heap_dup(body[(ps + cs)..(ps + cs + cl)]));
                        ffi::store_i64(cn + 8, cl);
                        ffi::mutex_lock(g_lsp_io_mu);
                        if g_lsp_cancel_atomics != 0 { ffi::atomic_store_i64(g_lsp_cancel_atomics, 1); }
                        ffi::store_u64(cn + 16, g_lsp_cancelled);
                        g_lsp_cancelled = cn;
                        // Cap cancelled-ID list at 1024 to bound memory and O(N) scan
                        var cnt:    i64 = 0;
                        var prev_c: u64 = 0;
                        var cur_c = g_lsp_cancelled;
                        while cur_c != 0 {
                            let nxt_c = ffi::load_u64(cur_c + 16);
                            cnt += 1;
                            if cnt > 1024 {
                                if prev_c != 0 { ffi::store_u64(prev_c + 16, 0); }
                                let cp = ffi::load_u64(cur_c);
                                if cp != 0 { ffi::free(cp); }
                                ffi::free(cur_c);
                            } else {
                                prev_c = cur_c;
                            }
                            cur_c = nxt_c;
                        }
                        ffi::cond_broadcast(g_lsp_io_cv);
                        ffi::mutex_unlock(g_lsp_io_mu);
                    }
                }
            }
            continue;
        }

        let node = ffi::alloc(40);
        if node == 0 { break; }
        ffi::store_u64(node, lsp_heap_dup(body[..]));
        ffi::store_i64(node + 8, body.len);
        ffi::store_u64(node + 16, if has_id && il > 0 { lsp_heap_dup(body[is_off..(is_off + il)]) } else { 0 });
        ffi::store_i64(node + 24, if has_id && il > 0 { il } else { 0 });
        ffi::store_u64(node + 32, 0);

        ffi::mutex_lock(g_lsp_io_mu);
        if has_m && (lsp_j_eq_str(mslice, "textDocument/didChange") ||
                     lsp_j_eq_str(mslice, "textDocument/didOpen") ||
                     lsp_j_eq_str(mslice, "textDocument/didClose")) {
            if g_lsp_cancel_atomics != 0 { ffi::atomic_store_i64(g_lsp_cancel_atomics, 1); }
        }
        lsp_q_push_locked(node);
        ffi::cond_broadcast(g_lsp_io_cv);
        ffi::mutex_unlock(g_lsp_io_mu);
    }

    let eof_node = ffi::alloc(40);
    if eof_node != 0 {
        ffi::store_u64(eof_node, 0);
        ffi::store_i64(eof_node + 8, -1);
        ffi::store_u64(eof_node + 16, 0);
        ffi::store_i64(eof_node + 24, 0);
        ffi::store_u64(eof_node + 32, 0);
        ffi::mutex_lock(g_lsp_io_mu);
        lsp_q_push_locked(eof_node);
        ffi::cond_broadcast(g_lsp_io_cv);
        ffi::mutex_unlock(g_lsp_io_mu);
    }
}

fn lsp_io_start() {
    lsp_io_init();
    lsp_io_clear_cancel();
    lsp_io_set_cancel_active(0);
    let th = ffi::thread_spawn_raw(c_fn_ptr(lsp_io_reader_entry), 0);
    if th != 0 { ffi::thread_detach_raw(th); }
}

// Returns: 0 = timeout, -1 = EOF, 1 = normal msg (written into body_out), 2 = cancelled msg.
fn lsp_io_pop(wait_ms: i64, body_out: u8[>..]&) -> i64 {
    body_out.clear();
    lsp_io_init();
    ffi::mutex_lock(g_lsp_io_mu);
    if wait_ms >= 0 {
        if g_lsp_q_head == 0 {
            let _ = ffi::cond_timedwait_ms(g_lsp_io_cv, g_lsp_io_mu, wait_ms);
        }
        if g_lsp_q_head == 0 {
            ffi::mutex_unlock(g_lsp_io_mu);
            return 0;
        }
    } else {
        while g_lsp_q_head == 0 { ffi::cond_wait(g_lsp_io_cv, g_lsp_io_mu); }
    }
    let node = g_lsp_q_head;
    g_lsp_q_head = ffi::load_u64(node + 32);
    if g_lsp_q_head == 0 { g_lsp_q_tail = 0; }

    let bp = ffi::load_u64(node);
    let bl = ffi::load_i64(node + 8);
    let idp = ffi::load_u64(node + 16);
    let idl = ffi::load_i64(node + 24);

    var is_cancelled = false;
    if bl >= 0 && idp != 0 && idl > 0 {
        var prev: u64 = 0;
        var cur = g_lsp_cancelled;
        while cur != 0 {
            let cip = ffi::load_u64(cur);
            let cil = ffi::load_i64(cur + 8);
            let nxt = ffi::load_u64(cur + 16);
            var same = cil == idl && cip != 0;
            if same {
                for k in 0..idl {
                    if ffi::load_u8(cip + (k as u64)) != ffi::load_u8(idp + (k as u64)) {
                        same = false;
                        break;
                    }
                }
            }
            if same {
                if prev != 0 { ffi::store_u64(prev + 16, nxt); }
                else { g_lsp_cancelled = nxt; }
                ffi::free(cip);
                ffi::free(cur);
                is_cancelled = true;
                break;
            }
            prev = cur;
            cur = nxt;
        }
    }
    ffi::mutex_unlock(g_lsp_io_mu);

    ffi::free(idp);
    ffi::free(node);
    if bl < 0 {
        ffi::free(bp);
        return -1;
    }
    if bp != 0 && bl > 0 { let _ = ffi::bytes(bp, bl, body_out); }
    ffi::free(bp);
    if is_cancelled { 2 } else { 1 }
}

fn lsp_io_send_stdout(body: const u8[:]) {
    let hdr = str("Content-Length: ", body.len, "\r\n\r\n");
    write_stdout(hdr[..]);
    if body.len > 0 { write_stdout(body); }
    flush_stdout();
}

// ---- Dynamic compiler extension loader (libk_cordis_ext) --------------------

fn lsp_io_probe_ext() {
    if g_lsp_ext_probed { return; }
    g_lsp_ext_probed = true;
    klang_sh_host_build_paths();
    let n = klang_sh_host_reply_len();
    if n <= 0 { return; }
    var packed: u8[>..] = [];
    for _ in 0..n { packed.push(0); }
    klang_sh_host_reply_copy(packed[..]);
    // Packed fields: [0]=stdlib, [1]=tcclib, [2]=ext_lib, [3]=ext_pkg_dir
    var z1 = sh_find_byte(packed[..], 0, 0);
    if z1 < 0 { return; }
    var z2 = sh_find_byte(packed[..], z1 + 1, 0);
    if z2 < 0 { return; }
    var z3 = sh_find_byte(packed[..], z2 + 1, 0);
    if z3 < 0 { return; }
    var z4 = sh_find_byte(packed[..], z3 + 1, 0);
    if z4 < 0 { return; }
    let ext_lib = packed[(z2 + 1)..z3];
    let ext_pkg = packed[(z3 + 1)..z4];
    if ext_pkg.len > 0 {
        var existing: u8[>..] = [];
        if !env("K_CORDIS_PKG_PATH", existing) || existing.len == 0 {
            let _ = setenv("K_CORDIS_PKG_PATH", ext_pkg);
        }
    }
    if ext_lib.len == 0 { return; }
    let is_abs = (ext_lib[0] == '/' || ext_lib[0] == '\\') ||
                 (ext_lib.len > 1 && ext_lib[1] == ':');
    var h: u64 = 0;
    if is_abs {
        h = ffi::dlopen(ext_lib);
    } else {
        klang_sh_host_exe_path();
        let en = klang_sh_host_reply_len();
        var exe: u8[>..] = [];
        if en > 0 {
            for _ in 0..en { exe.push(0); }
            klang_sh_host_reply_copy(exe[..]);
        }
        var dir_end: i64 = 0;
        for i in 0..exe.len {
            if exe[i] == '/' || exe[i] == '\\' { dir_end = i + 1; }
        }
        let dir = exe[0..dir_end];
        var base_off: i64 = 0;
        for i in 0..ext_lib.len {
            if ext_lib[i] == '/' || ext_lib[i] == '\\' { base_off = i + 1; }
        }
        let base = ext_lib[base_off..ext_lib.len];
        var cands: u8[>..] = [];
        cands.append(dir); cands.append(ext_lib); cands.push(0);
        cands.append(dir); cands.append("../"); cands.append(ext_lib); cands.push(0);
        cands.append(dir); cands.append("lib/"); cands.append(base); cands.push(0);
        cands.append(dir); cands.append(base); cands.push(0);
        var pos: i64 = 0;
        while pos < cands.len {
            let z = sh_find_byte(cands[..], pos, 0);
            if z < 0 { break; }
            let c = cands[pos..z];
            pos = z + 1;
            if stat_kind(c, true) == 1 {
                h = ffi::dlopen(c);
                if h != 0 { break; }
            }
        }
    }
    if h == 0 { return; }
    let sym = ffi::dlsym(h, "k_cordis_ext_dispatch");
    if sym != 0 {
        g_lsp_ext_fn = sym;
        g_lsp_ext_free_fn = ffi::dlsym(h, "k_cordis_ext_free");
    }
}

fn lsp_io_ext_call(op: i64, a: const u8[:], b: const u8[:], reply_out: u8[>..]&) -> i64 {
    reply_out.clear();
    if g_lsp_ext_fn == 0 { lsp_io_probe_ext(); }
    if g_lsp_ext_fn == 0 { return 0; }
    let slots = ffi::alloc(16); // 0: char *rep, 8: size_t rep_len
    if slots == 0 { return 0; }
    ffi::store_u64(slots, 0);
    ffi::store_u64(slots + 8, 0);
    let rc = c_lsp_ext_dispatch(g_lsp_ext_fn, 0, op,
                                ffi::slice_ptr(a), a.len as u64,
                                ffi::slice_ptr(b), b.len as u64,
                                slots, slots + 8);
    let rep_p = ffi::load_u64(slots);
    let rep_n = ffi::load_u64(slots + 8) as i64;
    ffi::free(slots);
    if rep_p != 0 {
        if rep_n > 0 { let _ = ffi::bytes(rep_p, rep_n, reply_out); }
        if g_lsp_ext_free_fn != 0 { c_lsp_ext_free(g_lsp_ext_free_fn, rep_p); }
    }
    rc
}
