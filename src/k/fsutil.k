// Shared filesystem, path, and subprocess helpers for self-hosted K CLI tools
// (`k init`, `k new`, `k doc`, `k format`, `k test`, `k doctor`, `--compile-shader`).

import std;
import os;
import ffi;
import .strutil;
import .host_hooks;
import .progress;

// ---- Pure-K replacements for moved src/k_host.c helpers ---------------------

extern ptr fn c_xcselect_sdk(fp: u64, flags: u32, out_ptr_ptr: u64) -> i32;
extern ptr fn c_k_sym_table(fp: u64) -> u64;

fn klang_sh_host_lock_acquire(path: const u8[:], waiting: const u8[:], mode: i64) -> i64 {
    let pushed = waiting.len > 0;
    if pushed { klang_sh_host_progress_step_begin(waiting, 0); }
    let rc = hh_lock_acquire_raw(path, mode);
    if pushed { klang_sh_host_progress_step_end(); }
    rc
}

fn klang_sh_host_fault_inject(name: const u8[:]) -> i64 {
    if name.len <= 0 { return 0; }
    var ev: u8[>..] = [];
    if !env("K_TEST_FAULT_INJECT", ev) || ev.len == 0 { return 0; }
    var pos: i64 = 0;
    while pos <= ev.len {
        var end = pos;
        while end < ev.len && ev[end] != ',' { end += 1; }
        if sh_bytes_eq(ev[pos..end], name) { return 1; }
        pos = end + 1;
    }
    0
}

var g_fs_inherited_path_init: bool    = false;
var g_fs_inherited_path:      u8[>..] = [];

fn fs_inherited_path(out: u8[>..]&) {
    if !g_fs_inherited_path_init {
        let _ = env("PATH", g_fs_inherited_path);
        g_fs_inherited_path_init = true;
    }
    out.append(g_fs_inherited_path[..]);
}

fn klang_sh_host_stderr_color(force_in: i64) -> i64 {
    var force = force_in != 0;
    if !force {
        var nc: u8[>..] = [];
        if env("NO_COLOR", nc) && nc.len > 0 { return 0; }
        var cf: u8[>..] = [];
        if env("CLICOLOR_FORCE", cf) && cf.len > 0 && !sh_bytes_eq(cf[..], "0") { force = true; }
    }
    if !force && !prog_stderr_is_terminal() { return 0; }
    if !enable_vt(2) { return 0; }
    1
}

fn fs_mac_sdk(out: u8[>..]&) {
    if !fs_is_macos() { return; }
    let h = ffi::dlopen_global("libxcselect.dylib");
    if h == 0 { return; }
    let sym = ffi::dlsym(h, "xcselect_host_sdk_path");
    if sym == 0 { return; }
    let slot = ffi::alloc(8);
    if slot == 0 { return; }
    ffi::store_u64(slot, 0);
    let _ = c_xcselect_sdk(sym, 1, slot);
    let p = ffi::load_u64(slot);
    ffi::free(slot);
    if p != 0 {
        let _ = ffi::cstr(p, out);
        ffi::free(p);
    }
}

fn klang_sh_host_make_writable_tree(path: const u8[:]) {
    if !fs_is_win() || path.len == 0 { return; }
    let _ = chmod(path, 438); // 0666 clears Win32 FILE_ATTRIBUTE_READONLY
    var stack: u8[>..]  = [];
    var offs:  i64[>..] = [];
    var lens:  i64[>..] = [];
    offs.push(0);
    lens.push(path.len);
    stack.append(path);
    while offs.len > 0 {
        let o = offs[offs.len - 1];
        let n = lens[lens.len - 1];
        offs.pop();
        lens.pop();
        var dir: u8[>..] = [];
        dir.append(stack[o..(o + n)]);
        var entries: u8[>..] = [];
        if !list_dir(dir[..], entries) { continue; }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            if end > pos {
                var child: u8[>..] = [];
                child.append(dir[..]);
                child.push('/');
                child.append(entries[pos..end]);
                let _ = chmod(child[..], 438);
                if stat_kind(child[..], false) == 2 {
                    offs.push(stack.len);
                    lens.push(child.len);
                    stack.append(child[..]);
                }
            }
            pos = end + 1;
        }
    }
}

// Pure-K JIT dylib symbol loader (replaces klang_sh_host_jit_add_dylib in src/k_host.c).
fn fs_jit_add_dylib(path: const u8[:], err_out: u8[>..]&) -> bool {
    let h = ffi::dlopen(path);
    if h == 0 {
        var why: u8[>..] = [];
        ffi::dlerror(why);
        err_out.append("cannot load ");
        err_out.append(path);
        if why.len > 0 {
            err_out.append(": ");
            err_out.append(why[..]);
        }
        return false;
    }
    let sym = ffi::dlsym(h, "k_symbols");
    if sym == 0 {
        ffi::dlclose(h);
        err_out.append(path);
        err_out.append(" has no k_symbols table");
        return false;
    }
    var cur = c_k_sym_table(sym);
    while cur != 0 {
        let np = ffi::load_u64(cur);
        if np == 0 { break; }
        let addr = ffi::load_u64(cur + 8);
        var nm: u8[>..] = [];
        let _ = ffi::cstr(np, nm);
        hh_jit_add_sym(nm[..], addr);
        cur += 16;
    }
    true
}

// Pure-K mutex-guarded shader compilation cache (replaces g_sc_* in src/k_host.c).
// Heap entry layout (48 bytes):
//   0: stage (i64), 8: path_ptr (u64), 16: path_len (i64),
//  24: src_ptr (u64), 32: src_len (i64), 40: blob_ptr (u64), 48: blob_len (i64) -> 56 bytes!
var g_shc_mu_buf: u8[16] = [0; 16];
var g_shc_items:  u64    = 0;
var g_shc_count:  i64    = 0;
var g_shc_cap:    i64    = 0;

fn shc_mutex() -> u64 {
    let slot = (ffi::slice_ptr(g_shc_mu_buf[..]) + 7) & (~(7 as u64));
    var mu = ffi::atomic_load_i64(slot) as! u64;
    if mu == 0 {
        let cand = ffi::mutex_new();
        if ffi::atomic_cas_i64(slot, 0, cand as! i64) { mu = cand; }
        else { ffi::mutex_free(cand); mu = ffi::atomic_load_i64(slot) as! u64; }
    }
    mu
}

fn sh_bytes_eq_ptr(p: u64, n: i64, s: const u8[:]) -> bool {
    if n != s.len { return false; }
    for i in 0..n {
        if ffi::load_u8(p + (i as u64)) != s[i] { return false; }
    }
    true
}

fn fs_compile_shader_cached(source: const u8[:], path: const u8[:], stage: i64, out: u8[>..]&) -> bool {
    out.clear();
    let mu = shc_mutex();
    ffi::mutex_lock(mu);
    for i in 0..g_shc_count {
        let base = g_shc_items + ((i * 56) as u64);
        if ffi::load_i64(base) == stage &&
           sh_bytes_eq_ptr(ffi::load_u64(base + 8), ffi::load_i64(base + 16), path) &&
           sh_bytes_eq_ptr(ffi::load_u64(base + 24), ffi::load_i64(base + 32), source) {
            let bp = ffi::load_u64(base + 40);
            let bl = ffi::load_i64(base + 48);
            if bp != 0 && bl > 0 { let _ = ffi::bytes(bp, bl, out); }
            ffi::mutex_unlock(mu);
            return true;
        }
    }
    ffi::mutex_unlock(mu);

    let ok = hh_compile_shader_raw(source, path, stage);
    fs_read_host_reply(out);
    if ok == 0 { return false; }

    let pp = if path.len > 0 { ffi::alloc(path.len) } else { 0 };
    if pp != 0 { let _ = ffi::write_bytes(pp, path); }
    let sp = if source.len > 0 { ffi::alloc(source.len) } else { 0 };
    if sp != 0 { let _ = ffi::write_bytes(sp, source); }
    let bp = if out.len > 0 { ffi::alloc(out.len) } else { 0 };
    if bp != 0 { let _ = ffi::write_bytes(bp, out[..]); }

    ffi::mutex_lock(mu);
    if g_shc_count >= g_shc_cap {
        let nc = if g_shc_cap > 0 { g_shc_cap * 2 } else { 16 };
        let np = ffi::realloc(g_shc_items, nc * 56);
        if np != 0 { g_shc_items = np; g_shc_cap = nc; }
    }
    if g_shc_count < g_shc_cap && g_shc_items != 0 {
        let base = g_shc_items + ((g_shc_count * 56) as u64);
        ffi::store_i64(base, stage);
        ffi::store_u64(base + 8, pp);
        ffi::store_i64(base + 16, path.len);
        ffi::store_u64(base + 24, sp);
        ffi::store_i64(base + 32, source.len);
        ffi::store_u64(base + 40, bp);
        ffi::store_i64(base + 48, out.len);
        g_shc_count += 1;
    } else {
        ffi::free(pp);
        ffi::free(sp);
        ffi::free(bp);
    }
    ffi::mutex_unlock(mu);
    true
}

fn fs_read_host_err(out: u8[>..]&) {
    let n = klang_sh_host_err_len();
    if n <= 0 { return; }
    let base = out.len;
    for _ in 0..n { out.push(0); }
    klang_sh_host_err_copy(out[base..(base + n)]);
}

fn fs_read_host_reply(out: u8[>..]&) {
    let n = klang_sh_host_reply_len();
    if n <= 0 { return; }
    let base = out.len;
    for _ in 0..n { out.push(0); }
    klang_sh_host_reply_copy(out[base..(base + n)]);
}

fn fs_fnv1a_hex8(s: const u8[:], out: u8[>..]&) {
    var h: u64 = 14695981039346656037;
    for i in 0..s.len {
        h = (h ^ s[i]) * 1099511628211;
    }
    let top = (h >> 32) & 0xFFFFFFFF;
    let hex = "0123456789abcdef";
    var shift: i64 = 28;
    while shift >= 0 {
        out.push(hex[((top >> (shift as u64)) & 15) as! i64]);
        shift -= 4;
    }
}

fn fs_path_stem(path: const u8[:]) -> const u8[:] {
    let name = fs_filename_of(path);
    var dot: i64 = -1;
    for i in 0..name.len {
        if name[i] == '.' { dot = i; }
    }
    if dot > 0 { return name[0..dot]; }
    name
}

fn fs_write_file_if_changed(path: const u8[:], text: const u8[:]) -> bool {
    var old: u8[>..] = [];
    if read_file(path, old) && sh_bytes_eq(old[..], text) { return true; }
    var tmp: u8[>..] = [];
    tmp.append(path);
    tmp.append(".tmp");
    fs_write_making_dirs(tmp[..], text) && klang_sh_host_rename(tmp[..], path) != 0
}

fn fs_stdlib_dirs(stdlibdir: const u8[:], exe: const u8[:], extra_nul: const u8[:], out_nul: u8[>..]&) {
    var cands: u8[>..] = [];
    if stdlibdir.len > 0 {
        cands.append(stdlibdir); cands.push('/'); cands.push(0);
    }
    var env_std: u8[>..] = [];
    if env("K_STDLIB", env_std) && env_std.len > 0 {
        cands.append(env_std[..]); cands.push('/'); cands.push(0);
    }
    let exedir = fs_dir_of(exe);
    cands.append(exedir); cands.append("stdlib/"); cands.push(0);
    cands.append(exedir); cands.append("../stdlib/"); cands.push(0);
    cands.append(exedir); cands.append("../../stdlib/"); cands.push(0);
    cands.append(exedir); cands.append("../../../stdlib/"); cands.push(0);

    var bp: u8[>..] = [];
    klang_sh_host_build_paths();
    fs_read_host_reply(bp);
    let bp_nul = sh_find_byte(bp[..], 0, 0);
    if bp_nul > 0 {
        cands.append(bp[0..bp_nul]); cands.push('/'); cands.push(0);
    }
    cands.append("stdlib/\0");
    if extra_nul.len > 0 { cands.append(extra_nul); }

    var seen:     u8[>..]  = [];
    var seen_off: i64[>..] = [];
    var seen_len: i64[>..] = [];
    var pos:      i64      = 0;
    while pos < cands.len {
        let nul = sh_find_byte(cands[..], pos, 0);
        if nul < 0 { break; }
        let d = cands[pos..nul];
        pos = nul + 1;
        if d.len == 0 { continue; }
        var key: u8[>..] = [];
        if !realpath(d, key) {
            fs_abs_path(d, key);
        }
        while key.len > 1 && key[key.len - 1] == '/' { key.pop(); }
        var dup = false;
        for si in 0..seen_off.len {
            if seen_len[si] == key.len &&
               sh_bytes_eq(seen[seen_off[si]..(seen_off[si] + seen_len[si])], key[..]) {
                dup = true;
                break;
            }
        }
        if !dup {
            seen_off.push(seen.len);
            seen_len.push(key.len);
            seen.append(key[..]);
            var norm: u8[>..] = [];
            fs_norm_path(d, norm);
            if norm.len > 0 && norm[norm.len - 1] != '/' { norm.push('/'); }
            out_nul.append(norm[..]);
            out_nul.push(0);
        }
    }
}

fn fs_klang_home(out: u8[>..]&) {
    var home: u8[>..] = [];
    if !env("K_HOME", home) || home.len == 0 {
        home.clear();
        var prof: u8[>..] = [];
        let ok = if fs_is_win() { env("USERPROFILE", prof) } else { env("HOME", prof) };
        if ok && prof.len > 0 { home.append(prof[..]); }
        else { home.push('.'); }
        home.append("/.klang");
    }
    for i in 0..home.len {
        if home[i] == '\\' { home[i] = '/'; }
    }
    while home.len > 1 && home[home.len - 1] == '/' { home.pop(); }
    out.append(home[..]);
}

fn fs_parent_of(path: const u8[:]) -> const u8[:] {
    var end = path.len;
    while end > 1 && fs_is_sep(path[end - 1]) { end -= 1; }
    if end == 0 { return ""; }
    var i = end - 1;
    while i >= 0 {
        if fs_is_sep(path[i]) {
            if i == 0 { return path[0..1]; }
            if i == 2 && sh_is_alpha(path[0]) && path[1] == ':' { return path[0..3]; }
            return path[0..i];
        }
        i -= 1;
    }
    ""
}

fn fs_is_root_path(norm_path: const u8[:]) -> bool {
    if norm_path.len == 0 { return false; }
    if norm_path.len == 1 && fs_is_sep(norm_path[0]) { return true; }
    if norm_path.len == 2 && sh_is_alpha(norm_path[0]) && norm_path[1] == ':' { return true; }
    norm_path.len == 3 && sh_is_alpha(norm_path[0]) && norm_path[1] == ':' && fs_is_sep(norm_path[2])
}

fn fs_is_win() -> bool {
    var buf: u8[>..] = [];
    if !host_os(buf) { return false; }
    sh_bytes_eq(buf[..], "windows")
}

fn fs_is_macos() -> bool {
    var buf: u8[>..] = [];
    if !host_os(buf) { return false; }
    sh_bytes_eq(buf[..], "darwin")
}

// 0 = macOS/other, 1 = Linux, 2 = Windows (matches Builder::HostOs).
fn fs_host_os_id() -> i64 {
    var buf: u8[>..] = [];
    if !host_os(buf) { return 0; }
    if sh_bytes_eq(buf[..], "windows") { return 2; }
    if sh_bytes_eq(buf[..], "linux") { return 1; }
    0
}

fn fs_is_apple_arm64() -> i64 {
    if !fs_is_macos() { return 0; }
    var arch: u8[>..] = [];
    if !host_arch(arch) { return 0; }
    if sh_bytes_eq(arch[..], "arm64") { 1 } else { 0 }
}

fn fs_path_parts(path: const u8[:], buf: u8[>..]&, offs: i64[>..]&, lens: i64[>..]&) {
    var cur: u8[>..] = [];
    var i:   i64     = 0;
    while i <= path.len {
        let c: u8 = if i < path.len { path[i] } else { '/' };
        if c != '/' && c != '\\' {
            cur.push(c);
            i += 1;
            continue;
        }
        if i == 0 && i < path.len {
            offs.push(buf.len);
            lens.push(0);
        } else if cur.len == 0 || (cur.len == 1 && cur[0] == '.') {
            // drop
        } else if cur.len == 2 && cur[0] == '.' && cur[1] == '.' && offs.len > 0 &&
                  !(lens[offs.len - 1] == 2 && buf[offs[offs.len - 1]] == '.' && buf[offs[offs.len - 1] + 1] == '.') {
            let _ = offs.pop();
            let _ = lens.pop();
        } else {
            offs.push(buf.len);
            lens.push(cur.len);
            buf.append(cur[..]);
        }
        cur.clear();
        i += 1;
    }
}

// Exact port of `paths.h:RelativeTo`.
fn fs_relative_to(path: const u8[:], dir: const u8[:], out: u8[>..]&) {
    var pb:   u8[>..]  = [];
    var po:   i64[>..] = [];
    var pl:   i64[>..] = [];
    var db:   u8[>..]  = [];
    var doff: i64[>..] = [];
    var dlen: i64[>..] = [];
    fs_path_parts(path, pb, po, pl);
    fs_path_parts(dir, db, doff, dlen);
    if po.len == 0 {
        out.append(path);
        return;
    }
    for i in 0..po.len {
        if pl[i] == 2 && pb[po[i]] == '.' && pb[po[i] + 1] == '.' {
            out.append(path);
            return;
        }
    }
    for i in 0..doff.len {
        if dlen[i] == 2 && db[doff[i]] == '.' && db[doff[i] + 1] == '.' {
            out.append(path);
            return;
        }
    }
    let p_rooted = po.len > 0 && (pl[0] == 0 || pb[po[0] + pl[0] - 1] == ':');
    let d_rooted = doff.len > 0 && (dlen[0] == 0 || db[doff[0] + dlen[0] - 1] == ':');
    if p_rooted != d_rooted {
        out.append(path);
        return;
    }
    if p_rooted && !(pl[0] == dlen[0] && sh_bytes_eq(pb[po[0]..(po[0] + pl[0])], db[doff[0]..(doff[0] + dlen[0])])) {
        out.append(path);
        return;
    }
    var i: i64 = 0;
    while i + 1 < po.len && i < doff.len &&
          pl[i] == dlen[i] && sh_bytes_eq(pb[po[i]..(po[i] + pl[i])], db[doff[i]..(doff[i] + dlen[i])]) {
        i += 1;
    }
    var up = i;
    while up < doff.len {
        out.append("../");
        up += 1;
    }
    var j = i;
    while j < po.len {
        out.append(pb[po[j]..(po[j] + pl[j])]);
        if j + 1 < po.len { out.push('/'); }
        j += 1;
    }
}

// Exact port of `process.cpp:CommandLineText` on a NUL-separated argv buffer.
fn fs_cmd_line_text(argv_nul: const u8[:], out: u8[>..]&) {
    var pos:   i64  = 0;
    var first: bool = true;
    while pos < argv_nul.len {
        let nul = sh_find_byte(argv_nul, pos, 0);
        if nul < 0 { break; }
        let a = argv_nul[pos..nul];
        pos = nul + 1;
        if !first { out.push(' '); }
        first = false;
        var needs_quote = a.len == 0;
        if !needs_quote {
            for i in 0..a.len {
                let c = a[i];
                if c == ' ' || c == '\t' || c == '"' || c == '\'' || c == '&' || c == '|' ||
                   c == '<' || c == '>' || c == '^' || c == '(' || c == ')' || c == ';' ||
                   c == '$' || c == '`' || c == '\\' || c == '*' || c == '?' || c == '[' {
                    needs_quote = true;
                    break;
                }
            }
        }
        if !needs_quote {
            out.append(a);
            continue;
        }
        out.push('"');
        for i in 0..a.len {
            if a[i] == '"' { out.push('\\'); }
            out.push(a[i]);
        }
        out.push('"');
    }
}

// Exact port of `jit.h:JitLibPath`.
fn fs_jit_lib_path(exedir: const u8[:], out: u8[>..]&) {
    var env_val: u8[>..] = [];
    if env("K_TCCLIB", env_val) {
        out.append(env_val[..]);
        return;
    }
    var beside: u8[>..] = [];
    beside.append(exedir);
    beside.append("tcclib");
    var probe: u8[>..] = [];
    probe.append(beside[..]);
    probe.append("/include/tccdefs.h");
    if file_exists(probe[..]) {
        out.append(beside[..]);
        return;
    }
    var bp: u8[>..] = [];
    klang_sh_host_build_paths();
    fs_read_host_reply(bp);
    var cur = ShCursor { pos: 0 };
    let _, _ = sh_cur_str(bp[..], cur);
    let ta, tb = sh_cur_str(bp[..], cur);
    out.append(bp[ta..tb]);
}

fn fs_is_sep(c: u8) -> bool {
    c == '/' || c == '\\'
}

fn fs_dir_of(path: const u8[:]) -> const u8[:] {
    var i = path.len - 1;
    while i >= 0 {
        if fs_is_sep(path[i]) { return path[0..(i + 1)]; }
        i -= 1;
    }
    ""
}

fn fs_filename_of(path: const u8[:]) -> const u8[:] {
    var end = path.len;
    while end > 0 && fs_is_sep(path[end - 1]) { end -= 1; }
    if end == 0 { return ""; }
    var i = end - 1;
    while i >= 0 {
        if fs_is_sep(path[i]) { return path[(i + 1)..end]; }
        i -= 1;
    }
    path[0..end]
}

fn fs_join_path(dir: const u8[:], name: const u8[:], out: u8[>..]&) {
    if dir.len == 0 || (dir.len == 1 && dir[0] == '.') {
        out.append(name);
        return;
    }
    out.append(dir);
    if !fs_is_sep(dir[dir.len - 1]) { out.push('/'); }
    out.append(name);
}

// Matches `std::filesystem::path(p).lexically_normal().generic_string()`.
fn fs_norm_path(path: const u8[:], out: u8[>..]&) {
    if path.len == 0 { return; }
    var p: u8[>..] = [];
    for i in 0..path.len {
        let c = path[i];
        p.push(if c == '\\' { '/' } else { c });
    }
    let has_drive = p.len >= 2 && sh_is_alpha(p[0]) && p[1] == ':';
    let abs = if has_drive { p.len >= 3 && p[2] == '/' } else { p[0] == '/' };
    var seg_s: i64[>..] = [];
    var seg_e: i64[>..] = [];
    var pos:   i64      = 0;
    if has_drive {
        pos = 2;
        if pos < p.len && p[pos] == '/' { pos += 1; }
    }
    while pos < p.len {
        while pos < p.len && p[pos] == '/' { pos += 1; }
        if pos >= p.len { break; }
        var end = pos;
        while end < p.len && p[end] != '/' { end += 1; }
        let seg = p[pos..end];
        if seg.len == 1 && seg[0] == '.' {
            // drop
        } else if seg.len == 2 && seg[0] == '.' && seg[1] == '.' {
            if seg_s.len > 0 {
                let ps = seg_s[seg_s.len - 1];
                let pe = seg_e[seg_e.len - 1];
                if !(pe - ps == 2 && p[ps] == '.' && p[ps + 1] == '.') {
                    seg_s.pop();
                    seg_e.pop();
                } else if !abs {
                    seg_s.push(pos);
                    seg_e.push(end);
                }
            } else if !abs {
                seg_s.push(pos);
                seg_e.push(end);
            }
        } else {
            seg_s.push(pos);
            seg_e.push(end);
        }
        pos = end;
    }
    if has_drive {
        out.push(p[0]);
        out.push(':');
    }
    if abs { out.push('/'); }
    for si in 0..seg_s.len {
        if si > 0 { out.push('/'); }
        out.append(p[seg_s[si]..seg_e[si]]);
    }
    if !abs && !has_drive && seg_s.len == 0 {
        out.push('.');
    }
}

fn fs_is_abs_path(path: const u8[:]) -> bool {
    if path.len == 0 { return false; }
    if fs_is_sep(path[0]) { return true; }
    path.len >= 3 && sh_is_alpha(path[0]) && path[1] == ':' && fs_is_sep(path[2])
}

fn fs_abs_path(path: const u8[:], out: u8[>..]&) {
    if fs_is_abs_path(path) {
        fs_norm_path(path, out);
        return;
    }
    var cur: u8[>..] = [];
    if !cwd(cur) {
        fs_norm_path(path, out);
        return;
    }
    var combined: u8[>..] = [];
    combined.append(cur[..]);
    if path.len > 0 && !(path.len == 1 && path[0] == '.') {
        if combined.len > 0 && !fs_is_sep(combined[combined.len - 1]) { combined.push('/'); }
        combined.append(path);
    }
    fs_norm_path(combined[..], out);
}

fn fs_make_dirs(path: const u8[:]) -> bool {
    if path.len == 0 { return true; }
    if is_dir(path) { return true; }
    var p: u8[>..] = [];
    for i in 0..path.len {
        let c = path[i];
        p.push(if c == '\\' { '/' } else { c });
    }
    while p.len > 1 && p[p.len - 1] == '/' { p.pop(); }
    if is_dir(p[..]) { return true; }
    var start: i64 = 0;
    if p.len >= 2 && sh_is_alpha(p[0]) && p[1] == ':' {
        start = 2;
        if start < p.len && p[start] == '/' { start += 1; }
    } else if p.len > 0 && p[0] == '/' {
        start = 1;
    }
    var i = start;
    while i <= p.len {
        if i == p.len || p[i] == '/' {
            if i > start {
                let sub = p[0..i];
                if !is_dir(sub) {
                    if !make_dir(sub) { return false; }
                }
            }
        }
        i += 1;
    }
    is_dir(p[..])
}

fn fs_write_making_dirs(path: const u8[:], data: const u8[:]) -> bool {
    let dir = fs_dir_of(path);
    if dir.len > 0 {
        var d: u8[>..] = [];
        d.append(dir);
        while d.len > 1 && fs_is_sep(d[d.len - 1]) { d.pop(); }
        if d.len > 0 && !fs_make_dirs(d[..]) { return false; }
    }
    write_file(path, data)
}

fn fs_remove_all(root: const u8[:]) {
    let rk = stat_kind(root, false);
    if rk == 0 { return; }
    if rk != 2 {
        let _ = delete_file(root);
        return;
    }
    var dirs:   u8[>..]  = [];
    var d_off:  i64[>..] = [];
    var d_len:  i64[>..] = [];
    var post_o: i64[>..] = [];
    var post_l: i64[>..] = [];
    d_off.push(0);
    d_len.push(root.len);
    dirs.append(root);
    while d_off.len > 0 {
        let off = d_off.pop();
        let len = d_len.pop();
        post_o.push(off);
        post_l.push(len);
        var entries: u8[>..] = [];
        if list_dir(dirs[off..(off + len)], entries) {
            var pos: i64 = 0;
            while pos < entries.len {
                var end = sh_find_byte(entries[..], pos, '\n');
                if end < 0 { end = entries.len; }
                if end > pos {
                    var child: u8[>..] = [];
                    fs_join_path(dirs[off..(off + len)], entries[pos..end], child);
                    let k = stat_kind(child[..], false);
                    if k == 2 {
                        d_off.push(dirs.len);
                        d_len.push(child.len);
                        dirs.append(child[..]);
                    } else if k != 0 {
                        let _ = delete_file(child[..]);
                    }
                }
                pos = end + 1;
            }
        }
    }
    var i = post_o.len - 1;
    while i >= 0 {
        let _ = delete_dir(dirs[post_o[i]..(post_o[i] + post_l[i])]);
        i -= 1;
    }
}

fn fs_read_source(path: const u8[:], out: u8[>..]&) -> bool {
    var raw: u8[>..] = [];
    if !read_file(path, raw) { return false; }
    if raw.len >= 3 && raw[0] == 239 && raw[1] == 187 && raw[2] == 191 {
        out.append(raw[3..raw.len]);
    } else {
        out.append(raw[..]);
    }
    true
}

fn fs_dir_bytes(root: const u8[:]) -> u64 {
    if stat_kind(root, false) != 2 { return 0; }
    var dirs:  u8[>..]  = [];
    var d_off: i64[>..] = [];
    var d_len: i64[>..] = [];
    d_off.push(0);
    d_len.push(root.len);
    dirs.append(root);
    var total: u64 = 0;
    while d_off.len > 0 {
        let off = d_off.pop();
        let len = d_len.pop();
        var entries: u8[>..] = [];
        if !list_dir(dirs[off..(off + len)], entries) { continue; }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            if end > pos {
                var child: u8[>..] = [];
                fs_join_path(dirs[off..(off + len)], entries[pos..end], child);
                let k = stat_kind(child[..], false);
                if k == 1 {
                    let sz = stat_size(child[..], false);
                    if sz > 0 { total += sz as u64; }
                } else if k == 2 {
                    d_off.push(dirs.len);
                    d_len.push(child.len);
                    dirs.append(child[..]);
                }
            }
            pos = end + 1;
        }
    }
    total
}

fn sh_bytes_lt(a: const u8[:], b: const u8[:]) -> bool {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in 0..n {
        if a[i] != b[i] { return a[i] < b[i]; }
    }
    a.len < b.len
}

fn sh_lex_sort_nul(in_nul: const u8[:], out_nul: u8[>..]&) {
    var offs: i64[>..] = [];
    var lens: i64[>..] = [];
    var pos:  i64      = 0;
    while pos < in_nul.len {
        let nul = sh_find_byte(in_nul, pos, 0);
        if nul < 0 { break; }
        offs.push(pos);
        lens.push(nul - pos);
        pos = nul + 1;
    }
    var i: i64 = 1;
    while i < offs.len {
        let ko = offs[i];
        let kl = lens[i];
        let kv = in_nul[ko..(ko + kl)];
        var j = i - 1;
        while j >= 0 && sh_bytes_lt(kv, in_nul[offs[j]..(offs[j] + lens[j])]) {
            offs[j + 1] = offs[j];
            lens[j + 1] = lens[j];
            j -= 1;
        }
        offs[j + 1] = ko;
        lens[j + 1] = kl;
        i += 1;
    }
    for k in 0..offs.len {
        out_nul.append(in_nul[offs[k]..(offs[k] + lens[k])]);
        out_nul.push(0);
    }
}

fn fs_collect_k_files(target: const u8[:], tests_only: bool, out_nul: u8[>..]&, err: u8[>..]&) -> bool {
    let k = stat_kind(target, true);
    if k == 1 {
        var norm: u8[>..] = [];
        fs_norm_path(target, norm);
        out_nul.append(norm[..]);
        out_nul.push(0);
        return true;
    }
    if k != 2 {
        if k == 0 {
            err.append("path not found: ");
        } else {
            err.append("not a regular file or directory: ");
        }
        err.append(target);
        return false;
    }
    var raw:   u8[>..]  = [];
    var dirs:  u8[>..]  = [];
    var d_off: i64[>..] = [];
    var d_len: i64[>..] = [];
    d_off.push(0);
    d_len.push(target.len);
    dirs.append(target);
    while d_off.len > 0 {
        let off = d_off.pop();
        let len = d_len.pop();
        var entries: u8[>..] = [];
        if !list_dir(dirs[off..(off + len)], entries) {
            err.append("cannot enumerate ");
            err.append(dirs[off..(off + len)]);
            return false;
        }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            if end > pos {
                let name = entries[pos..end];
                var child: u8[>..] = [];
                fs_join_path(dirs[off..(off + len)], name, child);
                let ck = stat_kind(child[..], false);
                if ck == 2 {
                    if !sh_is_skipped_project_dir(name) {
                        d_off.push(dirs.len);
                        d_len.push(child.len);
                        dirs.append(child[..]);
                    }
                } else if ck == 1 && sh_ends_with(name, ".k") {
                    let keep = !tests_only || sh_ends_with(name, "_test.k") || sh_starts_with(name, "test_");
                    if keep {
                        var norm: u8[>..] = [];
                        fs_norm_path(child[..], norm);
                        raw.append(norm[..]);
                        raw.push(0);
                    }
                }
            }
            pos = end + 1;
        }
    }
    sh_lex_sort_nul(raw[..], out_nul);
    true
}

fn fs_format_files_under(dir: const u8[:], out_nul: u8[>..]&) -> bool {
    var raw:   u8[>..]  = [];
    var dirs:  u8[>..]  = [];
    var d_off: i64[>..] = [];
    var d_len: i64[>..] = [];
    d_off.push(0);
    d_len.push(dir.len);
    dirs.append(dir);
    while d_off.len > 0 {
        let off = d_off.pop();
        let len = d_len.pop();
        var entries: u8[>..] = [];
        if !list_dir(dirs[off..(off + len)], entries) { return false; }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            if end > pos {
                let name = entries[pos..end];
                var child: u8[>..] = [];
                fs_join_path(dirs[off..(off + len)], name, child);
                let ck = stat_kind(child[..], false);
                if ck == 2 {
                    var cm: u8[>..] = [];
                    fs_join_path(child[..], "CMakeCache.txt", cm);
                    if !(name[0] == '.' || stat_kind(cm[..], true) != 0) {
                        d_off.push(dirs.len);
                        d_len.push(child.len);
                        dirs.append(child[..]);
                    }
                } else if ck == 1 && sh_ends_with(name, ".k") {
                    raw.append(child[..]);
                    raw.push(0);
                }
            }
            pos = end + 1;
        }
    }
    sh_lex_sort_nul(raw[..], out_nul);
    true
}

fn fs_write_formatted(path: const u8[:], text: const u8[:]) -> bool {
    var target: u8[>..] = [];
    if !realpath(path, target) {
        target.append(path);
    }
    let mode = stat_mode(target[..], true);
    if !fs_is_win() && (mode < 0 || (mode & 128) == 0) {
        return false;
    }
    write_file_atomic(target[..], text)
}

fn fs_find_on_path_in(name: const u8[:], pathenv: const u8[:], out: u8[>..]&) -> bool {
    if name.len == 0 { return false; }
    for i in 0..name.len {
        if fs_is_sep(name[i]) {
            if file_exists(name) {
                out.append(name);
                return true;
            }
            return false;
        }
    }
    if pathenv.len == 0 { return false; }
    let win = fs_is_win();
    var exts_nul: u8[>..] = [];
    exts_nul.push(0);
    if win && sh_find_byte(name, 0, '.') < 0 {
        var pe: u8[>..] = [];
        if !env("PATHEXT", pe) || pe.len == 0 {
            pe.clear();
            pe.append(".COM;.EXE;.BAT;.CMD");
        }
        var ep: i64 = 0;
        while ep <= pe.len {
            var ee = sh_find_byte(pe[..], ep, ';');
            if ee < 0 { ee = pe.len; }
            if ee > ep {
                for j in ep..ee { exts_nul.push(sh_to_lower(pe[j])); }
                exts_nul.push(0);
            }
            if ee == pe.len { break; }
            ep = ee + 1;
        }
    }
    let sep: u8 = if win { ';' } else { ':' };
    var pos: i64 = 0;
    while pos <= pathenv.len {
        var end = sh_find_byte(pathenv, pos, sep);
        if end < 0 { end = pathenv.len; }
        if end > pos {
            var dir: u8[>..] = [];
            dir.append(pathenv[pos..end]);
            if dir.len >= 2 && dir[0] == '"' && dir[dir.len - 1] == '"' {
                var trimmed: u8[>..] = [];
                trimmed.append(dir[1..(dir.len - 1)]);
                dir.clear();
                dir.append(trimmed[..]);
            }
            var xp: i64 = 0;
            while xp < exts_nul.len {
                let xe = sh_find_byte(exts_nul[..], xp, 0);
                if xe < 0 { break; }
                var cand: u8[>..] = [];
                fs_join_path(dir[..], name, cand);
                cand.append(exts_nul[xp..xe]);
                if file_exists(cand[..]) {
                    out.append(cand[..]);
                    return true;
                }
                xp = xe + 1;
            }
        }
        if end == pathenv.len { break; }
        pos = end + 1;
    }
    false
}

fn fs_find_on_path(name: const u8[:], out: u8[>..]&) -> bool {
    var pathenv: u8[>..] = [];
    let _ = env("PATH", pathenv);
    fs_find_on_path_in(name, pathenv[..], out)
}

fn fs_make_temp_dir_in(parent: const u8[:], prefix: const u8[:], out: u8[>..]&) -> bool {
    if parent.len == 0 { return false; }
    let hex = "0123456789abcdef";
    for _ in 0..64 {
        var seed = random_seed() ^ (clock_ns() as! u64) ^ (getpid() as! u64);
        var cand: u8[>..] = [];
        fs_join_path(parent, prefix, cand);
        for _ in 0..8 {
            cand.push(hex[(seed & 15) as i64]);
            seed = seed >> 4;
        }
        if stat_kind(cand[..], false) == 0 && make_dir(cand[..]) {
            out.append(cand[..]);
            return true;
        }
    }
    false
}

fn fs_make_temp_dir(prefix: const u8[:], out: u8[>..]&) -> bool {
    var base: u8[>..] = [];
    if !temp_dir(base) { return false; }
    fs_make_temp_dir_in(base[..], prefix, out)
}

fn fs_copy_file(src: const u8[:], dst: const u8[:], preserve_mode: bool, err: u8[>..]&) -> bool {
    if stat_kind(src, true) != 1 {
        err.append("cannot copy ");
        err.append(src);
        err.append(": source file does not exist");
        return false;
    }
    let id = os_reader::open(src);
    if id == 0 {
        err.append("cannot copy ");
        err.append(src);
        err.append(": cannot open source");
        return false;
    }
    defer os_reader::close(id);
    var first = true;
    var chunk: u8[>..] = [];
    while true {
        chunk.clear();
        let n = os_reader::read(id, chunk, 65536);
        if n < 0 {
            err.append("cannot copy ");
            err.append(src);
            err.append(": read error");
            return false;
        }
        if n == 0 {
            if first {
                if !write_file(dst, "") {
                    err.append("cannot copy ");
                    err.append(src);
                    err.append(": cannot write destination");
                    return false;
                }
            }
            break;
        }
        let ok = if first { write_file(dst, chunk[..]) } else { append_file(dst, chunk[..]) };
        if !ok {
            err.append("cannot copy ");
            err.append(src);
            err.append(": write error");
            return false;
        }
        first = false;
    }
    if preserve_mode && !fs_is_win() {
        let mode = stat_mode(src, true);
        if mode >= 0 {
            let _ = chmod(dst, mode & 511);
        }
    }
    true
}

fn fs_copy_tree(src_root: const u8[:], dst_root: const u8[:], err: u8[>..]&) -> bool {
    if stat_kind(src_root, true) != 2 {
        err.append("source directory not found: ");
        err.append(src_root);
        return false;
    }
    if !fs_make_dirs(dst_root) {
        err.append("cannot create directory: ");
        err.append(dst_root);
        return false;
    }
    var srcs:  u8[>..]  = [];
    var s_off: i64[>..] = [];
    var s_len: i64[>..] = [];
    var dsts:  u8[>..]  = [];
    var d_off: i64[>..] = [];
    var d_len: i64[>..] = [];
    s_off.push(0); s_len.push(src_root.len); srcs.append(src_root);
    d_off.push(0); d_len.push(dst_root.len); dsts.append(dst_root);
    while s_off.len > 0 {
        let so = s_off.pop(); let sl = s_len.pop();
        let doff = d_off.pop(); let dlen = d_len.pop();
        var entries: u8[>..] = [];
        if !list_dir(srcs[so..(so + sl)], entries) {
            err.append("cannot read directory: ");
            err.append(srcs[so..(so + sl)]);
            return false;
        }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = sh_find_byte(entries[..], pos, '\n');
            if end < 0 { end = entries.len; }
            if end > pos {
                let name = entries[pos..end];
                var sc: u8[>..] = [];
                var dc: u8[>..] = [];
                fs_join_path(srcs[so..(so + sl)], name, sc);
                fs_join_path(dsts[doff..(doff + dlen)], name, dc);
                let ck = stat_kind(sc[..], false);
                if ck == 3 {
                    var target: u8[>..] = [];
                    if !readlink(sc[..], target) || !symlink(target[..], dc[..]) {
                        err.append("cannot copy symlink: ");
                        err.append(sc[..]);
                        return false;
                    }
                } else if ck == 2 {
                    if !fs_make_dirs(dc[..]) {
                        err.append("cannot create directory: ");
                        err.append(dc[..]);
                        return false;
                    }
                    s_off.push(srcs.len); s_len.push(sc.len); srcs.append(sc[..]);
                    d_off.push(dsts.len); d_len.push(dc.len); dsts.append(dc[..]);
                } else if ck == 1 {
                    if !fs_copy_file(sc[..], dc[..], true, err) { return false; }
                }
            }
            pos = end + 1;
        }
    }
    true
}

// POSIX ignores the final empty sentinel. Windows proc_spawn_ex reads
// every field, so drop just that sentinel and retain earlier empty fields.
fn fs_child_argv_len(argv: const u8[:]) -> i64 {
    let n = argv.len;
    if n >= 2 && argv[n - 1] == 0 && argv[n - 2] == 0 && fs_is_win() {
        return n - 1;
    }
    n
}

// Runs a child process capturing combined stdout+stderr up to `max_bytes`, with
// optional echo to stderr (`echo_stderr`) and timeout (`timeout_ms > 0`).
// Returns `(exit_code, flags)`: bit 0 = started, bit 1 = timed_out, bit 2 = truncated.
fn fs_run_proc_capture_ex(argv_nul: const u8[:], echo_stderr: bool, timeout_ms: i64, max_bytes: i64, out: u8[>..]&, separate_errors: bool = false,
                          isolate_stdin: bool = false) -> i64, i64 {
    // A nonempty payload requests a private pipe with the writer closed.
    let pid = proc_spawn_ex(argv_nul[..fs_child_argv_len(argv_nul)], "", "", true, if isolate_stdin { "\n" } else { "" }, true, true);
    if pid < 0 { return -1, 0; }
    let t0 = clock_ns();
    var out_open = true;
    var err_open = true;
    var timed_out = false;
    var truncated = false;
    var sink: u8[>..] = [];
    while out_open || err_open {
        var wait_ms: i32 = 50;
        if timeout_ms > 0 {
            let elapsed_ms = (clock_ns() - t0) / 1000000;
            let rem = timeout_ms - elapsed_ms;
            if rem <= 0 {
                let _ = proc_kill(pid, 9);
                timed_out = true;
                break;
            }
            if rem < 50 { wait_ms = rem as i32; }
        }
        let mask = proc_poll(pid, wait_ms);
        if mask < 0 { break; }
        if out_open && ((mask & 1) != 0 || (mask & 4) != 0) {
            while out_open {
                let before = out.len;
                let n = if out.len < max_bytes {
                    proc_read_out(pid, out, max_bytes - out.len)
                } else {
                    sink.clear();
                    let dn = proc_read_out(pid, sink, 65536);
                    if dn > 0 {
                        truncated = true;
                        if echo_stderr { write_stderr(sink[..]); }
                    }
                    dn
                };
                if n > 0 && echo_stderr && out.len > before {
                    write_stderr(out[before..out.len]);
                }
                if n == 0 || n == -1 { out_open = false; break; }
                if n == -2 { break; }
            }
        }
        if err_open && ((mask & 2) != 0 || (mask & 4) != 0) {
            while err_open {
                let before = out.len;
                let n = if separate_errors {
                    sink.clear();
                    let dn = proc_read_err(pid, sink, 65536);
                    if dn > 0 { write_stderr(sink); }
                    dn
                } else if out.len < max_bytes {
                    proc_read_err(pid, out, max_bytes - out.len)
                } else {
                    sink.clear();
                    let dn = proc_read_err(pid, sink, 65536);
                    if dn > 0 {
                        truncated = true;
                        if echo_stderr { write_stderr(sink[..]); }
                    }
                    dn
                };
                if n > 0 && echo_stderr && out.len > before {
                    write_stderr(out[before..out.len]);
                }
                if n == 0 || n == -1 { err_open = false; break; }
                if n == -2 { break; }
            }
        }
        if (mask & 4) != 0 && !out_open && !err_open { break; }
    }
    let code = proc_wait(pid) as i64;
    proc_close(pid);
    var flags: i64 = 1;
    if timed_out { flags = flags | 2; }
    if truncated { flags = flags | 4; }
    return if timed_out { -1 } else { code }, flags;
}

fn fs_run_proc_capture(argv_nul: const u8[:], timeout_ms: i64, max_bytes: i64, out: u8[>..]&) -> i64, i64 {
    fs_run_proc_capture_ex(argv_nul, false, timeout_ms, max_bytes, out)
}

// Runs a child process for build/git/cmake commands, streaming chunks to stderr
// when `echo_stderr` is true or to the live progress ticker otherwise.
// Returns `(exit_code, started)`.
fn fs_run_proc_progress(argv_nul: const u8[:], echo_stderr: bool, out: u8[>..]&) -> i64, bool {
    let nul0 = sh_find_byte(argv_nul, 0, 0);
    let argv0 = if nul0 > 0 { argv_nul[0..nul0] } else { "" };
    var has_sep = false;
    for i in 0..argv0.len {
        if fs_is_sep(argv0[i]) { has_sep = true; break; }
    }
    if has_sep {
        let sk = stat_kind(argv0, true);
        if sk == 0 {
            out.append("cannot start "); out.append(argv0); out.append(": No such file or directory");
            return -1, false;
        }
        if sk == 2 {
            out.append("cannot start "); out.append(argv0); out.append(": Is a directory");
            return -1, false;
        }
        if !fs_is_win() {
            let mode = stat_mode(argv0, true);
            if mode >= 0 && (mode & 73) == 0 {
                out.append("cannot start "); out.append(argv0); out.append(": Permission denied");
                return -1, false;
            }
        }
    }
    let pid = proc_spawn_ex(argv_nul[..fs_child_argv_len(argv_nul)], "", "", true, "", true, true);
    if pid < 0 {
        out.append("cannot start ");
        if argv0.len > 0 { out.append(argv0); }
        else { out.append("(nothing)"); }
        return -1, false;
    }
    var out_open = true;
    var err_open = true;
    while out_open || err_open {
        let mask = proc_poll(pid, 50);
        if mask < 0 { break; }
        if out_open && ((mask & 1) != 0 || (mask & 4) != 0) {
            while out_open {
                let before = out.len;
                let n = proc_read_out(pid, out, 65536);
                if n > 0 && out.len > before {
                    if echo_stderr { write_stderr(out[before..out.len]); }
                    else { klang_sh_host_progress_output(out[before..out.len]); }
                }
                if n == 0 || n == -1 { out_open = false; break; }
                if n == -2 { break; }
            }
        }
        if err_open && ((mask & 2) != 0 || (mask & 4) != 0) {
            while err_open {
                let before = out.len;
                let n = proc_read_err(pid, out, 65536);
                if n > 0 && out.len > before {
                    if echo_stderr { write_stderr(out[before..out.len]); }
                    else { klang_sh_host_progress_output(out[before..out.len]); }
                }
                if n == 0 || n == -1 { err_open = false; break; }
                if n == -2 { break; }
            }
        }
        if (mask & 4) != 0 && !out_open && !err_open { break; }
    }
    let code = proc_wait(pid) as i64;
    proc_close(pid);
    if code == 127 && out.len == 0 {
        out.append("cannot start ");
        if argv0.len > 0 { out.append(argv0); }
        else { out.append("(nothing)"); }
        out.append(": Exec format error");
        return -1, false;
    }
    return code, true;
}

// Regenerates src/runtime_inline.h from src/runtime/ (`k --gen-runtime-header`).
fn sh_gen_runtime_header(exe: const u8[:], msg_out: u8[>..]&, err: u8[>..]&) -> bool {
    var cands_nul: u8[>..] = [];
    var env_rt:    u8[>..] = [];
    if env("K_RUNTIME", env_rt) && env_rt.len > 0 {
        cands_nul.append(env_rt[..]);
        cands_nul.push('/');
        cands_nul.push(0);
    }
    let exedir = fs_dir_of(exe);
    cands_nul.append(exedir); cands_nul.append("runtime/"); cands_nul.push(0);
    cands_nul.append(exedir); cands_nul.append("../../src/runtime/"); cands_nul.push(0);
    cands_nul.append(exedir); cands_nul.append("../src/runtime/"); cands_nul.push(0);
    cands_nul.append("src/runtime/"); cands_nul.push(0);

    var rt_dir: u8[>..] = [];
    var cp:     i64     = 0;
    while cp < cands_nul.len {
        let ce = sh_find_byte(cands_nul[..], cp, 0);
        if ce < 0 { break; }
        var probe_path: u8[>..] = [];
        probe_path.append(cands_nul[cp..ce]);
        probe_path.append("runtime.h");
        if file_exists(probe_path[..]) {
            rt_dir.append(cands_nul[cp..ce]);
            break;
        }
        cp = ce + 1;
    }
    if rt_dir.len == 0 {
        err.append("cannot locate the runtime sources (src/runtime); set K_RUNTIME");
        return false;
    }

    let names_nul = "runtime.h\0runtime_impl.h\0runtime_threads.h\0runtime_ext.h\0runtime_os.h\0klang.h\0jit_c.h\0runtime_tasks.h\0";
    var out: u8[>..] = [];
    out.append("// Generated by `k --gen-runtime-header` from src/runtime/. Do not edit.\n#pragma once\n\nnamespace klang {\n\nstruct RuntimeFile {\n    const char *name;\n    string_view text;\n};\n\ninline const RuntimeFile runtime_files[] = {\n");
    var np: i64 = 0;
    while np < names_nul.len {
        let ne = sh_find_byte(names_nul, np, 0);
        if ne < 0 { break; }
        let rf = names_nul[np..ne];
        np = ne + 1;
        var fpath: u8[>..] = [];
        fpath.append(rt_dir[..]);
        fpath.append(rf);
        var src: u8[>..] = [];
        if !read_file(fpath[..], src) {
            err.append("cannot read runtime file: ");
            err.append(fpath[..]);
            return false;
        }
        if sh_find_sub(src[..], 0, ")KRT\"") >= 0 {
            err.append(rf);
            err.append(" contains the raw-string delimiter )KRT\"");
            return false;
        }
        out.append("    { \"");
        out.append(rf);
        out.append("\", string_view(\n");
        var pos: i64 = 0;
        while pos < src.len {
            var end = if pos + 8000 < src.len { pos + 8000 } else { src.len };
            var line = pos;
            while line < end {
                let nl = sh_find_byte(src[..], line, '\n');
                if nl < 0 || nl >= end { break; }
                var blank = true;
                var bi = line;
                while bi < nl {
                    let c = src[bi];
                    if c != ' ' && c != '\t' && c != '\r' { blank = false; break; }
                    bi += 1;
                }
                if blank {
                    end = nl + 1;
                    break;
                }
                line = nl + 1;
            }
            if end < src.len && src[end - 1] != '\n' {
                var nl = end - 1;
                while nl >= pos && src[nl] != '\n' { nl -= 1; }
                if nl >= pos { end = nl + 1; }
            }
            out.append("R\"KRT(");
            out.append(src[pos..end]);
            out.append(")KRT\"\n");
            pos = end;
        }
        if src.len == 0 { out.append("\"\"\n"); }
        out.append("    ) },\n");
    }
    out.append("};\n\n}  // namespace klang\n");

    var out_path: u8[>..] = [];
    out_path.append(rt_dir[..]);
    out_path.append("../runtime_inline.h");
    if !write_file(out_path[..], out[..]) {
        err.append("cannot write ");
        err.append(out_path[..]);
        return false;
    }
    msg_out.append("wrote ");
    msg_out.append(out_path[..]);
    msg_out.append(" (");
    sh_append_i64(msg_out, out.len);
    msg_out.append(" bytes)\n");
    true
}
