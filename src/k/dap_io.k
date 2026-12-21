// Pure-K DAP I/O transport: client stdin reader thread, backend stdout/stderr
// pipe reader threads, Content-Length framing, JSON response matcher, and
// mutex/condvar queues (replaces ~380 lines of src/k_host.c).
// All cross-thread state lives on the process heap guarded by ffi mutexes.

import std;
import os;
import ffi;
import .strutil;
import .host_hooks;
import .lsp_io;

// Queue item layout (32 bytes on process heap):
//   0: kind    (i64; 1=client req, 2=backend event, 3=client EOF,
//                    4=backend EOF, 5=asynchronous backend response)
//   8: raw_ptr (u64)
//  16: raw_len (i64)
//  24: next    (u64)
//
// Pending request node layout (40 bytes on process heap):
//   0: seq      (i64)
//   8: done     (i64)
//  16: resp_ptr (u64)
//  24: resp_len (i64)
//  32: next     (u64)

const DAP_ERR_CAP: i64 = 16384;

var g_dap_io_init:     bool = false;
var g_dap_q_mu:        u64  = 0;
var g_dap_q_cv:        u64  = 0;
var g_dap_q_head:      u64  = 0;
var g_dap_q_tail:      u64  = 0;
var g_dap_pend_mu:     u64  = 0;
var g_dap_pend_cv:     u64  = 0;
var g_dap_pend_head:   u64  = 0;
var g_dap_backend_eof: i64  = 0;
var g_dap_write_mu:    u64  = 0;
var g_dap_err_mu:      u64  = 0;
var g_dap_err_buf:     u64  = 0;
var g_dap_err_len:     i64  = 0;
var g_dap_started:     bool = false;
var g_dap_joined:      bool = false;
var g_dap_stderr_th:   u64  = 0;
var g_dap_backend_th:  u64  = 0;

fn dap_io_init() {
    if g_dap_io_init { return; }
    g_dap_q_mu = ffi::mutex_new();
    g_dap_q_cv = ffi::cond_new();
    g_dap_pend_mu = ffi::mutex_new();
    g_dap_pend_cv = ffi::cond_new();
    g_dap_write_mu = ffi::mutex_new();
    g_dap_err_mu = ffi::mutex_new();
    g_dap_err_buf = ffi::alloc(DAP_ERR_CAP);
    g_dap_err_len = 0;
    g_dap_io_init = true;
}

fn dap_io_push_item(kind: i64, data: const u8[:]) {
    let node = ffi::alloc(32);
    if node == 0 { return; }
    ffi::store_i64(node, kind);
    ffi::store_u64(node + 8, if data.len > 0 { lsp_heap_dup(data) } else { 0 });
    ffi::store_i64(node + 16, data.len);
    ffi::store_u64(node + 24, 0);
    ffi::mutex_lock(g_dap_q_mu);
    if g_dap_q_tail != 0 { ffi::store_u64(g_dap_q_tail + 24, node); }
    else { g_dap_q_head = node; }
    g_dap_q_tail = node;
    ffi::cond_signal(g_dap_q_cv);
    ffi::mutex_unlock(g_dap_q_mu);
}

fn dap_io_parse_i64(s: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < s.len && (s[i] == ' ' || s[i] == '\t') { i += 1; }
    var neg = false;
    if i < s.len && s[i] == '-' { neg = true; i += 1; }
    else if i < s.len && s[i] == '+' { i += 1; }
    var v: i64 = 0;
    while i < s.len && s[i] >= '0' && s[i] <= '9' {
        let d = (s[i] - '0') as i64;
        if v < 922337203685477580 || (v == 922337203685477580 && d <= 7) {
            v = v * 10 + d;
        } else {
            v = 9223372036854775807;
        }
        i += 1;
    }
    if neg { -v } else { v }
}

fn dap_io_is_content_length_ci(line: const u8[:]) -> bool {
    if line.len < 15 { return false; }
    let pat = "content-length:";
    for i in 0..15 {
        var c = line[i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        if c != pat[i] { return false; }
    }
    true
}

fn dap_io_pipe_refill(rbuf: u8[>..]&, rpos: i64&, tmp: u8[:]) -> bool {
    if rpos > 0 && rpos >= rbuf.len {
        rbuf.clear();
        rpos = 0;
    } else if rpos > 8192 {
        let rem = rbuf.len - rpos;
        var k: i64 = 0;
        while k < rem {
            rbuf[k] = rbuf[rpos + k];
            k += 1;
        }
        rbuf.resize(rem);
        rpos = 0;
    }
    let n = hh_dap_proc_read_stdout(tmp);
    if n <= 0 || n > tmp.len { return false; }
    rbuf.append(tmp[..n]);
    true
}

fn dap_io_pipe_read_line(rbuf: u8[>..]&, rpos: i64&, tmp: u8[:], line: u8[>..]&) -> bool {
    line.clear();
    loop {
        var i = rpos;
        while i < rbuf.len {
            if rbuf[i] == '\n' {
                var end = i;
                if end > rpos && rbuf[end - 1] == '\r' { end -= 1; }
                line.append(rbuf[rpos..end]);
                rpos = i + 1;
                return true;
            }
            i += 1;
        }
        if !dap_io_pipe_refill(rbuf, rpos, tmp) { return false; }
    }
    false
}

fn dap_io_pipe_read_exact(rbuf: u8[>..]&, rpos: i64&, tmp: u8[:], want: i64, out: u8[>..]&) -> bool {
    out.clear();
    while out.len < want {
        let avail = rbuf.len - rpos;
        if avail > 0 {
            var take = want - out.len;
            if avail < take { take = avail; }
            out.append(rbuf[rpos..(rpos + take)]);
            rpos += take;
        } else if !dap_io_pipe_refill(rbuf, rpos, tmp) {
            return false;
        }
    }
    true
}

fn dap_io_pipe_read_msg(rbuf: u8[>..]&, rpos: i64&, tmp: u8[:], body: u8[>..]&) -> bool {
    var length: i64     = -1;
    var line:   u8[>..] = [];
    loop {
        if !dap_io_pipe_read_line(rbuf, rpos, tmp, line) { return false; }
        if line.len == 0 { break; }
        if dap_io_is_content_length_ci(line[..]) {
            length = dap_io_parse_i64(line[15..]);
        }
    }
    if length < 0 || length > 67108864 { return false; }
    dap_io_pipe_read_exact(rbuf, rpos, tmp, length, body)
}

export raw "klang_dap_client_thread" fn dap_client_thread_entry(_arg: u64) {
    var raw: u8[>..] = [];
    while lsp_read_framed(raw) {
        dap_io_push_item(1, raw[..]);
    }
    dap_io_push_item(3, "");
}

export raw "klang_dap_stderr_thread" fn dap_stderr_thread_entry(_arg: u64) {
    let tmp = ffi::alloc(4096);
    if tmp == 0 { return; }
    loop {
        let n = hh_dap_proc_read_stderr(tmp[..]);
        if n <= 0 || n > tmp.len { break; }
        ffi::mutex_lock(g_dap_err_mu);
        if g_dap_err_buf != 0 && g_dap_err_len < DAP_ERR_CAP {
            var take = n;
            if g_dap_err_len + take > DAP_ERR_CAP { take = DAP_ERR_CAP - g_dap_err_len; }
            if take > 0 {
                for i in 0..take {
                    ffi::store_u8(g_dap_err_buf + ((g_dap_err_len + i) as u64),
                                  tmp[i]);
                }
                g_dap_err_len += take;
            }
        }
        ffi::mutex_unlock(g_dap_err_mu);
    }
    ffi::free(tmp);
}

export raw "klang_dap_backend_thread" fn dap_backend_thread_entry(_arg: u64) {
    let tmp = ffi::alloc(4096);
    if tmp != 0 {
        var rbuf: u8[>..] = [];
        var rpos: i64     = 0;
        var raw:  u8[>..] = [];
        while dap_io_pipe_read_msg(rbuf, rpos, tmp, raw) {
            let has_type, ts, tl = lsp_j_find_field(raw[..], "type");
            if has_type && lsp_j_eq_str(raw[ts..(ts + tl)], "response") {
                var rseq: i64 = 0;
                let has_rseq, rs, rl = lsp_j_find_field(raw[..], "request_seq");
                if has_rseq && rl > 0 { rseq = dap_io_parse_i64(raw[rs..(rs + rl)]); }
                ffi::mutex_lock(g_dap_pend_mu);
                var p = g_dap_pend_head;
                while p != 0 {
                    if ffi::load_i64(p) == rseq {
                        ffi::store_u64(p + 16, if raw.len > 0 { lsp_heap_dup(raw[..]) } else { 0 });
                        ffi::store_i64(p + 24, raw.len);
                        ffi::store_i64(p + 8, 1);
                        ffi::cond_broadcast(g_dap_pend_cv);
                        break;
                    }
                    p = ffi::load_u64(p + 32);
                }
                ffi::mutex_unlock(g_dap_pend_mu);
                if p == 0 { dap_io_push_item(5, raw[..]); }
            } else {
                dap_io_push_item(2, raw[..]);
            }
            ffi::mutex_unlock(g_dap_pend_mu);
            // Unclaimed responses may belong to an asynchronous launch.
            // The session thread checks the sequence before forwarding.
            if p == 0 { dap_io_push_item(5, raw[..]); }
        } else {
            dap_io_push_item(2, raw[..]);
        }
    }
    ffi::mutex_lock(g_dap_pend_mu);
    g_dap_backend_eof = 1;
    ffi::cond_broadcast(g_dap_pend_cv);
    ffi::mutex_unlock(g_dap_pend_mu);
    dap_io_push_item(4, "");
}

fn dap_io_start_client() {
    dap_io_init();
    let th = ffi::thread_spawn_raw(c_fn_ptr(dap_client_thread_entry), 0);
    if th != 0 { ffi::thread_detach_raw(th); }
}

fn dap_io_pop(out: u8[>..]&) -> i64 {
    dap_io_init();
    ffi::mutex_lock(g_dap_q_mu);
    while g_dap_q_head == 0 { ffi::cond_wait(g_dap_q_cv, g_dap_q_mu); }
    let node = g_dap_q_head;
    let nxt = ffi::load_u64(node + 24);
    g_dap_q_head = nxt;
    if nxt == 0 { g_dap_q_tail = 0; }
    ffi::mutex_unlock(g_dap_q_mu);

    let kind = ffi::load_i64(node);
    let ptr = ffi::load_u64(node + 8);
    let len = ffi::load_i64(node + 16);
    out.clear();
    if ptr != 0 && len > 0 { let _ = ffi::bytes(ptr, len, out); }
    if ptr != 0 { ffi::free(ptr); }
    ffi::free(node);
    kind
}

fn dap_io_start_backend(path: const u8[:], err_out: u8[>..]&) -> bool {
    dap_io_init();
    if g_dap_started { return true; }
    if hh_dap_proc_spawn(path) == 0 {
        let n = klang_sh_host_reply_len();
        if n > 0 {
            err_out.resize(n, 0);
            klang_sh_host_reply_copy(err_out[..]);
        }
        return false;
    }
    g_dap_started = true;
    g_dap_joined = false;
    g_dap_backend_eof = 0;
    ffi::mutex_lock(g_dap_err_mu);
    g_dap_err_len = 0;
    ffi::mutex_unlock(g_dap_err_mu);
    g_dap_stderr_th = ffi::thread_spawn_raw(c_fn_ptr(dap_stderr_thread_entry), 0);
    g_dap_backend_th = ffi::thread_spawn_raw(c_fn_ptr(dap_backend_thread_entry), 0);
    true
}

fn dap_io_backend_started() -> bool { g_dap_started }

fn dap_io_backend_write(wire: const u8[:]) -> bool {
    if !g_dap_started { return false; }
    ffi::mutex_lock(g_dap_pend_mu);
    let eof = g_dap_backend_eof != 0;
    ffi::mutex_unlock(g_dap_pend_mu);
    if eof { return false; }
    ffi::mutex_lock(g_dap_write_mu);
    let wrote = hh_dap_proc_write_stdin(wire) != 0;
    ffi::mutex_unlock(g_dap_write_mu);
    wrote
}

fn dap_io_backend_req(wire: const u8[:], seq: i64, resp_out: u8[>..]&) -> bool {
    if !g_dap_started { return false; }
    let pend = ffi::alloc(40);
    if pend == 0 { return false; }
    ffi::store_i64(pend, seq);
    ffi::store_i64(pend + 8, 0);
    ffi::store_u64(pend + 16, 0);
    ffi::store_i64(pend + 24, 0);

    ffi::mutex_lock(g_dap_pend_mu);
    if g_dap_backend_eof != 0 {
        ffi::mutex_unlock(g_dap_pend_mu);
        ffi::free(pend);
        return false;
    }
    ffi::store_u64(pend + 32, g_dap_pend_head);
    g_dap_pend_head = pend;
    ffi::mutex_unlock(g_dap_pend_mu);

    let wrote = dap_io_backend_write(wire);

    ffi::mutex_lock(g_dap_pend_mu);
    if wrote {
        while ffi::load_i64(pend + 8) == 0 && g_dap_backend_eof == 0 {
            ffi::cond_wait(g_dap_pend_cv, g_dap_pend_mu);
        }
    }
    // Unlink pend from g_dap_pend_head
    if g_dap_pend_head == pend {
        g_dap_pend_head = ffi::load_u64(pend + 32);
    } else {
        var prev = g_dap_pend_head;
        while prev != 0 {
            let cur = ffi::load_u64(prev + 32);
            if cur == pend {
                ffi::store_u64(prev + 32, ffi::load_u64(pend + 32));
                break;
            }
            prev = cur;
        }
    }
    ffi::mutex_unlock(g_dap_pend_mu);

    let done = ffi::load_i64(pend + 8) != 0;
    let rptr = ffi::load_u64(pend + 16);
    let rlen = ffi::load_i64(pend + 24);
    ffi::free(pend);
    if !done {
        if rptr != 0 { ffi::free(rptr); }
        return false;
    }
    resp_out.clear();
    if rptr != 0 && rlen > 0 { let _ = ffi::bytes(rptr, rlen, resp_out); }
    if rptr != 0 { ffi::free(rptr); }
    true
}

fn dap_io_backend_stderr(out: u8[>..]&) {
    dap_io_init();
    out.clear();
    ffi::mutex_lock(g_dap_err_mu);
    if g_dap_err_buf != 0 && g_dap_err_len > 0 {
        let _ = ffi::bytes(g_dap_err_buf, g_dap_err_len, out);
    }
    ffi::mutex_unlock(g_dap_err_mu);
}

fn dap_io_stop() {
    if !g_dap_started || g_dap_joined { return; }
    ffi::mutex_lock(g_dap_write_mu);
    hh_dap_proc_terminate();
    ffi::mutex_unlock(g_dap_write_mu);
    if g_dap_backend_th != 0 {
        ffi::thread_join_raw(g_dap_backend_th);
        g_dap_backend_th = 0;
    }
    if g_dap_stderr_th != 0 {
        ffi::thread_join_raw(g_dap_stderr_th);
        g_dap_stderr_th = 0;
    }
    hh_dap_proc_join_destroy();
    g_dap_joined = true;
    g_dap_started = false;
}

fn dap_io_shutdown() {
    if !g_dap_io_init { return; }
    dap_io_stop();
    if g_dap_err_buf != 0 { ffi::free(g_dap_err_buf); g_dap_err_buf = 0; g_dap_err_len = 0; }
    if g_dap_q_cv != 0 { ffi::cond_free(g_dap_q_cv); g_dap_q_cv = 0; }
    if g_dap_q_mu != 0 { ffi::mutex_free(g_dap_q_mu); g_dap_q_mu = 0; }
    if g_dap_pend_cv != 0 { ffi::cond_free(g_dap_pend_cv); g_dap_pend_cv = 0; }
    if g_dap_pend_mu != 0 { ffi::mutex_free(g_dap_pend_mu); g_dap_pend_mu = 0; }
    if g_dap_write_mu != 0 { ffi::mutex_free(g_dap_write_mu); g_dap_write_mu = 0; }
    if g_dap_err_mu != 0 { ffi::mutex_free(g_dap_err_mu); g_dap_err_mu = 0; }
    g_dap_io_init = false;
}
