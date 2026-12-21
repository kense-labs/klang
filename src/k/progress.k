// Pure-K live terminal progress line for the K compiler
// (replaces the 262-line C11 progress bar in src/k_host.c and legacy src/progress.cpp).
// All state shared with the ticker thread lives in process heap memory guarded by g_prog_mu.

import std;
import os;
import ffi;
import .strutil;

var g_prog_mu:            u64  = 0;
var g_prog_cv:            u64  = 0;
var g_prog_th:            u64  = 0;
var g_prog_ticker_active: bool = false;
var g_prog_stop:          bool = false;
var g_prog_mode:          i64  = -1; // -1=undecided, 0=plain, 1=live
var g_prog_steps:         u64  = 0;  // array of 24B { label_ptr, label_len, announce }
var g_prog_step_count:    i64  = 0;
var g_prog_step_cap:      i64  = 0;
var g_prog_start_ms:      i64  = 0;
var g_prog_detail_ptr:    u64  = 0;
var g_prog_detail_len:    i64  = 0;
var g_prog_partial_ptr:   u64  = 0;  // 1024B scratch buffer on heap
var g_prog_partial_len:   i64  = 0;
var g_prog_escape:        i64  = 0;
var g_prog_shown:         i64  = 0;
var g_prog_spin:          i64  = 0;
var g_prog_is_win:        i64  = -1;

fn prog_init() {
    if g_prog_mu != 0 { return; }
    g_prog_mu = ffi::mutex_new();
    g_prog_cv = ffi::cond_new();
    g_prog_partial_ptr = ffi::alloc(1024);
    var hos: u8[>..] = [];
    g_prog_is_win = if host_os(hos) && sh_bytes_eq(hos[..], "windows") { 1 } else { 0 };
}

fn prog_now_ms() -> i64 { clock_ns() / 1000000 }

fn prog_stderr_is_terminal() -> bool {
    if !is_tty(2) { return false; }
    if g_prog_is_win == 1 { return true; }
    var term: u8[>..] = [];
    if env("TERM", term) && sh_bytes_eq(term[..], "dumb") { return false; }
    true
}

fn prog_cols() -> i64 {
    let c = tty_cols(2) as i64;
    if c > 0 { return c; }
    var col_env: u8[>..] = [];
    if env("COLUMNS", col_env) && col_env.len > 0 {
        var v:   i64 = 0;
        var pos: i64 = 0;
        while pos < col_env.len && col_env[pos] >= '0' && col_env[pos] <= '9' {
            v = v * 10 + (col_env[pos] - '0');
            pos += 1;
        }
        if v > 0 { return v; }
    }
    80
}

fn prog_decide() {
    if g_prog_mode >= 0 { return; }
    var ev: u8[>..] = [];
    if env("K_PROGRESS", ev) {
        if sh_bytes_eq(ev[..], "plain") { g_prog_mode = 0; return; }
        if sh_bytes_eq(ev[..], "live") { g_prog_mode = 1; return; }
    }
    g_prog_mode = if prog_stderr_is_terminal() { 1 } else { 0 };
}

fn prog_write(s: const u8[:]) {
    if s.len > 0 { write_stderr(s); }
    flush_stderr();
}

fn prog_erase() {
    if g_prog_shown <= 0 { return; }
    var b: u8[>..] = [];
    b.push('\r');
    for _ in 0..g_prog_shown { b.push(' '); }
    b.push('\r');
    prog_write(b[..]);
    g_prog_shown = 0;
}

fn prog_set_detail(src_ptr: u64, n: i64) {
    ffi::free(g_prog_detail_ptr);
    g_prog_detail_ptr = 0;
    g_prog_detail_len = 0;
    if n <= 0 || src_ptr == 0 { return; }
    let p = ffi::alloc(n);
    if p == 0 { return; }
    ffi::memcpy(p, src_ptr, n);
    g_prog_detail_ptr = p;
    g_prog_detail_len = n;
}

fn prog_clear_detail() {
    ffi::free(g_prog_detail_ptr);
    g_prog_detail_ptr = 0;
    g_prog_detail_len = 0;
}

fn prog_append_2d(out: u8[>..]&, v: i64) {
    if v < 10 { out.push('0'); }
    format(out, v);
}

fn prog_draw() {
    var cols = prog_cols();
    if cols < 21 || g_prog_step_count <= 0 { return; }
    cols -= 1;

    let top = g_prog_steps + (((g_prog_step_count - 1) * 24) as u64);
    let lp = ffi::load_u64(top);
    let ll = ffi::load_i64(top + 8);
    let ann = ffi::load_i64(top + 16);

    var secs = (prog_now_ms() - g_prog_start_ms) / 1000;
    if secs < 0 { secs = 0; }
    let spin_chars = "|/-\\";
    let spin_ch = spin_chars[g_prog_spin % 4];
    g_prog_spin += 1;

    var line: u8[>..] = [];
    line.append("  ");
    line.push(spin_ch);
    line.push(' ');
    if secs < 60 {
        format(line, secs);
        line.push('s');
    } else if secs < 3600 {
        format(line, secs / 60);
        line.push('m');
        prog_append_2d(line, secs % 60);
        line.push('s');
    } else {
        format(line, secs / 3600);
        line.push('h');
        prog_append_2d(line, (secs / 60) % 60);
        line.push('m');
    }
    line.append("  ");

    let has_name = ann == 0 && lp != 0 && ll > 0;
    if has_name { let _ = ffi::bytes(lp, ll, line); }
    if has_name && g_prog_detail_len > 0 { line.append(": "); }
    if g_prog_detail_len > 0 && g_prog_detail_ptr != 0 {
        let _ = ffi::bytes(g_prog_detail_ptr, g_prog_detail_len, line);
    }

    var width: i64 = 0;
    var cut_byte = line.len;
    for i in 0..line.len {
        if g_prog_is_win == 0 && (line[i] & 192) == 128 { continue; }
        if width == cols - 3 { cut_byte = i; }
        width += 1;
    }
    var clipped: u8[>..] = [];
    if width > cols {
        clipped.append(line[0..cut_byte]);
        clipped.append("...");
        width = cols;
    } else {
        clipped.append(line[..]);
    }

    var out: u8[>..] = [];
    out.push('\r');
    out.append(clipped[..]);
    var pw = width;
    while pw < g_prog_shown {
        out.push(' ');
        pw += 1;
    }
    prog_write(out[..]);
    g_prog_shown = width;
}

export raw "k_sh_prog_ticker" fn prog_ticker_entry(_arg: u64) {
    ffi::mutex_lock(g_prog_mu);
    while !g_prog_stop {
        let _ = ffi::cond_timedwait_ms(g_prog_cv, g_prog_mu, 100);
        if g_prog_stop { break; }
        if g_prog_step_count > 0 && prog_now_ms() - g_prog_start_ms >= 250 {
            prog_draw();
        }
    }
    ffi::mutex_unlock(g_prog_mu);
}

fn klang_sh_host_progress_step_begin(label: const u8[:], announce: i64) {
    prog_init();
    ffi::mutex_lock(g_prog_mu);
    prog_decide();
    flush_stdout();
    let lp = if label.len > 0 { ffi::alloc(label.len) } else { 0 };
    if lp != 0 && label.len > 0 { let _ = ffi::write_bytes(lp, label); }
    if announce != 0 {
        prog_erase();
        if label.len > 0 { write_stderr(label); }
        write_stderr("\n");
        flush_stderr();
    }
    if g_prog_step_count >= g_prog_step_cap {
        let nc = if g_prog_step_cap > 0 { g_prog_step_cap * 2 } else { 8 };
        let np = ffi::realloc(g_prog_steps, nc * 24);
        if np != 0 {
            g_prog_steps = np;
            g_prog_step_cap = nc;
        }
    }
    if g_prog_step_count < g_prog_step_cap && g_prog_steps != 0 {
        let slot = g_prog_steps + ((g_prog_step_count * 24) as u64);
        ffi::store_u64(slot, lp);
        ffi::store_i64(slot + 8, label.len);
        ffi::store_i64(slot + 16, if announce != 0 { 1 } else { 0 });
        g_prog_step_count += 1;
    } else {
        ffi::free(lp);
    }
    prog_clear_detail();
    g_prog_partial_len = 0;
    g_prog_escape = 0;
    if g_prog_mode == 1 && g_prog_step_count == 1 {
        g_prog_start_ms = prog_now_ms();
        g_prog_stop = false;
        g_prog_th = ffi::thread_spawn_raw(c_fn_ptr(prog_ticker_entry), 0);
        g_prog_ticker_active = g_prog_th != 0;
    }
    ffi::mutex_unlock(g_prog_mu);
}

fn klang_sh_host_progress_step_end() {
    prog_init();
    ffi::mutex_lock(g_prog_mu);
    if g_prog_step_count > 0 {
        g_prog_step_count -= 1;
        let slot = g_prog_steps + ((g_prog_step_count * 24) as u64);
        ffi::free(ffi::load_u64(slot));
    }
    prog_clear_detail();
    g_prog_partial_len = 0;
    g_prog_escape = 0;
    if g_prog_step_count > 0 || !g_prog_ticker_active {
        ffi::mutex_unlock(g_prog_mu);
        return;
    }
    g_prog_stop = true;
    let th = g_prog_th;
    g_prog_th = 0;
    ffi::cond_broadcast(g_prog_cv);
    ffi::mutex_unlock(g_prog_mu);

    ffi::thread_join_raw(th);

    ffi::mutex_lock(g_prog_mu);
    g_prog_ticker_active = false;
    prog_erase();
    ffi::mutex_unlock(g_prog_mu);
}

fn prog_shutdown() {
    if g_prog_mu == 0 { return; }
    // Ending the last step joins the ticker before its shared state is freed.
    while g_prog_step_count > 0 { klang_sh_host_progress_step_end(); }
    prog_clear_detail();
    ffi::free(g_prog_steps);
    ffi::free(g_prog_partial_ptr);
    ffi::cond_free(g_prog_cv);
    ffi::mutex_free(g_prog_mu);
    g_prog_steps = 0;
    g_prog_step_cap = 0;
    g_prog_partial_ptr = 0;
    g_prog_cv = 0;
    g_prog_mu = 0;
    g_prog_mode = -1;
}

fn klang_sh_host_progress_print(text: const u8[:]) {
    prog_init();
    ffi::mutex_lock(g_prog_mu);
    flush_stdout();
    prog_erase();
    if text.len > 0 { write_stderr(text); }
    if text.len == 0 || text[text.len - 1] != '\n' { write_stderr("\n"); }
    flush_stderr();
    ffi::mutex_unlock(g_prog_mu);
}

fn klang_sh_host_progress_output(data: const u8[:]) {
    prog_init();
    ffi::mutex_lock(g_prog_mu);
    if g_prog_mode != 1 || g_prog_step_count == 0 {
        ffi::mutex_unlock(g_prog_mu);
        return;
    }
    for i in 0..data.len {
        let c = data[i];
        if g_prog_escape == 1 { g_prog_escape = if c == '[' { 2 } else { 0 }; continue; }
        if g_prog_escape == 2 { if c >= 64 && c <= 126 { g_prog_escape = 0; } continue; }
        if c == 27 {
            g_prog_escape = 1;
        } else if c == '\n' || c == '\r' {
            var b: i64 = 0;
            var e = g_prog_partial_len;
            while b < e && ffi::load_u8(g_prog_partial_ptr + (b as u64)) == ' ' { b += 1; }
            while e > b && ffi::load_u8(g_prog_partial_ptr + ((e - 1) as u64)) == ' ' { e -= 1; }
            if e > b { prog_set_detail(g_prog_partial_ptr + (b as u64), e - b); }
            g_prog_partial_len = 0;
        } else if g_prog_partial_len < 1000 && g_prog_partial_ptr != 0 {
            if c == '\t' {
                ffi::store_u8(g_prog_partial_ptr + (g_prog_partial_len as u64), ' ');
                g_prog_partial_len += 1;
            } else if c >= 32 && c != 127 {
                ffi::store_u8(g_prog_partial_ptr + (g_prog_partial_len as u64), c);
                g_prog_partial_len += 1;
            }
        }
    }
    ffi::mutex_unlock(g_prog_mu);
}

fn klang_sh_host_progress_live() -> i64 {
    prog_init();
    ffi::mutex_lock(g_prog_mu);
    prog_decide();
    let live = g_prog_mode == 1;
    ffi::mutex_unlock(g_prog_mu);
    if live { 1 } else { 0 }
}

fn klang_sh_host_progress_plain() {
    prog_init();
    ffi::mutex_lock(g_prog_mu);
    g_prog_mode = 0;
    ffi::mutex_unlock(g_prog_mu);
}

fn prog_shutdown() {
    if g_prog_mu == 0 { return; }
    ffi::mutex_lock(g_prog_mu);
    var th: u64 = 0;
    if g_prog_ticker_active {
        g_prog_stop = true;
        th = g_prog_th;
        g_prog_th = 0;
        ffi::cond_broadcast(g_prog_cv);
    }
    ffi::mutex_unlock(g_prog_mu);
    if th != 0 {
        ffi::thread_join_raw(th);
        g_prog_ticker_active = false;
    }
    var i: i64 = 0;
    while i < g_prog_step_count {
        let slot = g_prog_steps + ((i * 24) as u64);
        let lp = ffi::load_u64(slot);
        if lp != 0 { ffi::free(lp); }
        i += 1;
    }
    if g_prog_steps != 0 { ffi::free(g_prog_steps); g_prog_steps = 0; }
    g_prog_step_count = 0;
    g_prog_step_cap = 0;
    if g_prog_detail_ptr != 0 { ffi::free(g_prog_detail_ptr); g_prog_detail_ptr = 0; g_prog_detail_len = 0; }
    if g_prog_partial_ptr != 0 { ffi::free(g_prog_partial_ptr); g_prog_partial_ptr = 0; g_prog_partial_len = 0; }
    if g_prog_cv != 0 { ffi::cond_free(g_prog_cv); g_prog_cv = 0; }
    let mu = g_prog_mu;
    g_prog_mu = 0;
    ffi::mutex_free(mu);
}
