// Pure-K Cordis TCP receive and bounded TCP stream providers + host reader wrapper
// (replaces extensions/cordis/src/tcp_read.cpp, tcp_stream.cpp, tcp_socket.h, tcp_stream_host.h).

namespace cordis_tcp;

import std;
import os;
import ffi;
import net;
import .cordis_service;

const TCP_READ_BYTE:  i32 = 0;
const TCP_READ_EOF:   i32 = 1;
const TCP_READ_ERROR: i32 = 2;

const TCP_STREAM_ABI:          u32 = 1;
const TCP_STREAM_CHUNK_BYTES:  u32 = 4096;
const TCP_STREAM_MAX_CAPACITY: u32 = 1024;
const CHUNK_STRIDE:            u64 = 4104; // 4B size + 4B pad + 4096B payload

const TCP_STREAM_PENDING:   i32 = 0;
const TCP_STREAM_DATA:      i32 = 1;
const TCP_STREAM_EOF:       i32 = 2;
const TCP_STREAM_ERROR:     i32 = 3;
const TCP_STREAM_CANCELLED: i32 = 4;

const RS_IDLE:      i32 = 0;
const RS_SUBMITTED: i32 = 1;
const RS_RECEIVING: i32 = 2;
const RS_COMPLETE:  i32 = 3;

const FL_READER_OPEN:  u32 = 1;
const FL_PUMP_CLAIMED: u32 = 2;
const FL_PUMP_LIVE:    u32 = 4;
const FL_CANCELLED:    u32 = 8;
const FL_STOP:         u32 = 16;

struct TcpStreamReadResult {
    status: i32 = 0,
    error:  i32 = 0,
    count:  u32 = 0,
}

struct TcpStreamStats {
    submitted: u64 = 0,
    queued:    u32 = 0,
    reading:   u32 = 0,
}

// ---- Shared start/stop callbacks --------------------------------------------

export raw "k_cordis_tcp_start_raw" fn tcp_start_raw(out_state: u64) -> i32 {
    if out_state != 0 { ffi::store_u64(out_state, 0); }
    0
}

export raw "k_cordis_tcp_stop_raw" fn tcp_stop_raw(state: u64) {
    let _ = state;
}

// ---- Single-byte TCP Receive Provider (k_cordis_tcp_read_v1) ----------------
//
// Layout (136 bytes):
//   0..63: k_foreign_task_ready (64B)
//  64:     socket (u64)
//  72:     worker (u64)
//  80:     mutex (u64)
//  88:     io (u64)
//  96:     waker_ctx (u64)
// 104:     waker_sig (u64)
// 112:     dest (u64)
// 120:     completed (i64)
// 128:     byte_slot (1B)

export raw "k_cordis_tcp_read_worker_raw" fn tcp_read_worker_raw(frame: u64) {
    let sock = ffi::load_u64(frame + 64);
    let mu = ffi::load_u64(frame + 80);
    let io = ffi::load_u64(frame + 88);
    let dest = ffi::load_u64(frame + 112);
    var err: i32 = 0;
    let count = net::cancelable_read(io, sock, frame + 128, 1, err);
    if dest != 0 {
        if count == 1 {
            ffi::store_i32(dest, TCP_READ_BYTE);
            ffi::store_i32(dest + 4, ffi::load_u8(frame + 128));
            ffi::store_i32(dest + 8, 0);
        } else if count == 0 {
            ffi::store_i32(dest, TCP_READ_EOF);
            ffi::store_i32(dest + 4, 0);
            ffi::store_i32(dest + 8, 0);
        } else {
            ffi::store_i32(dest, TCP_READ_ERROR);
            ffi::store_i32(dest + 4, 0);
            ffi::store_i32(dest + 8, err);
        }
    }
    ffi::mutex_lock(mu);
    ffi::store_i64(frame + 120, 1);
    cordis_service::wake_waker_at(frame + 96, cordis_service::TASK_WAKE_READY);
    ffi::mutex_unlock(mu);
}

export raw "k_cordis_tcp_read_poll_raw" fn tcp_read_poll_raw(frame: u64, result: u64) -> i32 {
    let worker = ffi::load_u64(frame + 72);
    if worker == 0 {
        ffi::store_u64(frame + 112, result);
        if cordis_service::fault_inject("cordis.tcp_read.thread_fail") {
            return cordis_service::TASK_POLL_ERROR;
        }
        let th = ffi::thread_spawn_raw(c_fn_ptr(tcp_read_worker_raw), frame);
        if th == 0 { return cordis_service::TASK_POLL_ERROR; }
        ffi::store_u64(frame + 72, th);
        return cordis_service::TASK_POLL_PENDING;
    }
    let mu = ffi::load_u64(frame + 80);
    ffi::mutex_lock(mu);
    let done = ffi::load_i64(frame + 120) != 0;
    ffi::mutex_unlock(mu);
    if done { cordis_service::TASK_POLL_READY } else { cordis_service::TASK_POLL_PENDING }
}

export raw "k_cordis_tcp_read_cancel_raw" fn tcp_read_cancel_raw(frame: u64) {
    if ffi::load_u64(frame + 72) != 0 {
        net::cancelable_interrupt(ffi::load_u64(frame + 88), ffi::load_u64(frame + 64));
    }
}

export raw "k_cordis_tcp_read_drain_raw" fn tcp_read_drain_raw(frame: u64) -> bool {
    let mu = ffi::load_u64(frame + 80);
    ffi::mutex_lock(mu);
    let ok = ffi::load_u64(frame + 72) == 0 || ffi::load_i64(frame + 120) != 0;
    ffi::mutex_unlock(mu);
    ok
}

export raw "k_cordis_tcp_read_arm_raw" fn tcp_read_arm_raw(frame: u64, waker: u64) -> bool {
    let mu = ffi::load_u64(frame + 80);
    ffi::mutex_lock(mu);
    if ffi::load_i64(frame + 120) != 0 {
        ffi::mutex_unlock(mu);
        return false;
    }
    if waker != 0 && ffi::load_u64(waker + 8) != 0 {
        ffi::store_u64(frame + 96, ffi::load_u64(waker));
        ffi::store_u64(frame + 104, ffi::load_u64(waker + 8));
    }
    ffi::mutex_unlock(mu);
    true
}

export raw "k_cordis_tcp_read_finish_raw" fn tcp_read_finish_raw(frame: u64, state: i32, started: bool) {
    let _ = state;
    let _ = started;
    let th = ffi::load_u64(frame + 72);
    if th != 0 {
        net::cancelable_interrupt(ffi::load_u64(frame + 88), ffi::load_u64(frame + 64));
        ffi::thread_join_raw(th);
    }
    net::raw_close(ffi::load_u64(frame + 64));
    net::cancelable_free(ffi::load_u64(frame + 88));
    ffi::mutex_free(ffi::load_u64(frame + 80));
    ffi::free(frame);
}

export raw "k_cordis_tcp_read_receive_raw" fn tcp_read_receive_raw(state: u64, token: u64) -> u64 {
    let _ = state;
    if !net::raw_valid(token) { return 0; }
    if cordis_service::fault_inject("cordis.tcp_read.alloc_fail") { return 0; }
    let r = ffi::alloc(136);
    if r == 0 { return 0; }
    let mu = ffi::mutex_new();
    let io = net::cancelable_new();
    if mu == 0 || io == 0 {
        if mu != 0 { ffi::mutex_free(mu); }
        if io != 0 { net::cancelable_free(io); }
        ffi::free(r);
        return 0;
    }
    ffi::store_u32(r, cordis_service::FT_ABI_VERSION);
    ffi::store_u32(r + 4, cordis_service::FT_READY_SIZE);
    ffi::store_u64(r + 8, 12); // sizeof(k_tcp_read_result)
    ffi::store_u64(r + 16, r);
    ffi::store_u64(r + 24, c_fn_ptr(tcp_read_poll_raw));
    ffi::store_u64(r + 32, c_fn_ptr(tcp_read_cancel_raw));
    ffi::store_u64(r + 40, c_fn_ptr(tcp_read_drain_raw));
    ffi::store_u64(r + 48, c_fn_ptr(tcp_read_finish_raw));
    ffi::store_u64(r + 56, c_fn_ptr(tcp_read_arm_raw));
    ffi::store_u64(r + 64, token);
    ffi::store_u64(r + 80, mu);
    ffi::store_u64(r + 88, io);
    r
}

var g_tcp_read_api: u64 = 0;

fn get_tcp_read_api() -> u64 {
    if g_tcp_read_api == 0 {
        let p = ffi::alloc(32);
        ffi::store_u32(p, 1);
        ffi::store_u32(p + 4, 32);
        ffi::store_u64(p + 8, c_fn_ptr(tcp_start_raw));
        ffi::store_u64(p + 16, c_fn_ptr(tcp_stop_raw));
        ffi::store_u64(p + 24, c_fn_ptr(tcp_read_receive_raw));
        g_tcp_read_api = p;
    }
    g_tcp_read_api
}

// ---- Bounded TCP Stream Provider (k_cordis_tcp_stream_v1) -------------------
//
// Layout (200 bytes):
//   0..63: k_foreign_task_ready (64B)
//  64:     socket (u64)
//  72:     chunks (u64, array of cap * CHUNK_STRIDE)
//  80:     cap (u32)
//  84:     queued (u32)
//  88:     head (u64)
//  96:     head_offset (u32)
// 100:     read_state (i32)
// 104:     submissions (u64)
// 112:     term_status (i32)
// 116:     term_error (i32)
// 120:     term_count (u32)
// 124:     flags (u32)
// 128:     mutex (u64)
// 136:     cond (u64)
// 144:     worker (u64)
// 152:     reserved (u64)
// 160:     recv_count (i32)
// 164:     recv_err (i32)
// 168:     io (u64)
// 176:     waker_ctx (u64)
// 184:     waker_sig (u64)
// 192:     socket_open (i32)

fn stream_close_socket(s: u64) {
    if ffi::load_i32(s + 192) != 0 {
        ffi::store_i32(s + 192, 0);
        net::raw_close(ffi::load_u64(s + 64));
    }
}

fn stream_destroy(s: u64) {
    if s == 0 { return; }
    stream_close_socket(s);
    net::cancelable_free(ffi::load_u64(s + 168));
    ffi::cond_free(ffi::load_u64(s + 136));
    ffi::mutex_free(ffi::load_u64(s + 128));
    ffi::free(ffi::load_u64(s + 72));
    ffi::free(s);
}

export raw "k_cordis_tcp_stream_worker_raw" fn tcp_stream_worker_raw(s: u64) {
    let mu = ffi::load_u64(s + 128);
    let cv = ffi::load_u64(s + 136);
    let chunks = ffi::load_u64(s + 72);
    let io = ffi::load_u64(s + 168);
    let sock = ffi::load_u64(s + 64);
    ffi::mutex_lock(mu);
    loop {
        while (ffi::load_u32(s + 124) & FL_STOP) == 0 && ffi::load_i32(s + 100) != RS_SUBMITTED {
            ffi::cond_wait(cv, mu);
        }
        if (ffi::load_u32(s + 124) & FL_STOP) != 0 {
            ffi::mutex_unlock(mu);
            return;
        }
        let resv = ffi::load_u64(s + 152);
        let dst = chunks + resv * CHUNK_STRIDE + 8;
        ffi::store_i32(s + 100, RS_RECEIVING);
        ffi::mutex_unlock(mu);

        var err: i32 = 0;
        let count = net::cancelable_read(io, sock, dst, TCP_STREAM_CHUNK_BYTES as i32, err);

        ffi::mutex_lock(mu);
        ffi::store_i32(s + 160, count);
        ffi::store_i32(s + 164, err);
        ffi::store_i32(s + 100, RS_COMPLETE);
        cordis_service::wake_waker_at(s + 176, cordis_service::TASK_WAKE_READY);
    }
}

export raw "k_cordis_tcp_stream_poll_raw" fn tcp_stream_poll_raw(s: u64, result: u64) -> i32 {
    let mu = ffi::load_u64(s + 128);
    let cv = ffi::load_u64(s + 136);
    let cap = ffi::load_u32(s + 80);
    ffi::mutex_lock(mu);
    let fl = ffi::load_u32(s + 124);
    if (fl & FL_CANCELLED) != 0 {
        if ffi::load_i32(s + 100) == RS_RECEIVING {
            ffi::mutex_unlock(mu);
            return cordis_service::TASK_POLL_PENDING;
        }
        ffi::store_i32(s + 112, TCP_STREAM_CANCELLED);
        ffi::store_i32(s + 116, 0);
        ffi::store_u32(s + 120, 0);
    } else {
        if ffi::load_u64(s + 144) == 0 {
            let th = if cordis_service::fault_inject("cordis.tcp_stream.thread_fail") { 0 }
                     else { ffi::thread_spawn_raw(c_fn_ptr(tcp_stream_worker_raw), s) };
            if th == 0 {
                ffi::store_i32(s + 112, TCP_STREAM_ERROR);
                ffi::store_i32(s + 116, net::raw_errno(1));
                ffi::store_u32(s + 120, 0);
            } else {
                ffi::store_u64(s + 144, th);
            }
        }
        if ffi::load_i32(s + 100) == RS_COMPLETE {
            ffi::store_i32(s + 100, RS_IDLE);
            let cnt = ffi::load_i32(s + 160);
            let err = ffi::load_i32(s + 164);
            if cnt > 0 {
                let chunks = ffi::load_u64(s + 72);
                let resv = ffi::load_u64(s + 152);
                ffi::store_u32(chunks + resv * CHUNK_STRIDE, cnt as u32);
                ffi::store_u32(s + 84, ffi::load_u32(s + 84) + 1);
            } else if cnt == 0 {
                ffi::store_i32(s + 112, TCP_STREAM_EOF);
                ffi::store_i32(s + 116, 0);
                ffi::store_u32(s + 120, 0);
            } else {
                ffi::store_i32(s + 112, TCP_STREAM_ERROR);
                ffi::store_i32(s + 116, err);
                ffi::store_u32(s + 120, 0);
            }
        }
    }
    let tstat = ffi::load_i32(s + 112);
    if tstat != TCP_STREAM_PENDING {
        if result != 0 {
            ffi::store_i32(result, tstat);
            ffi::store_i32(result + 4, ffi::load_i32(s + 116));
            ffi::store_u32(result + 8, ffi::load_u32(s + 120));
        }
        ffi::mutex_unlock(mu);
        return cordis_service::TASK_POLL_READY;
    }
    let queued = ffi::load_u32(s + 84);
    if ffi::load_i32(s + 100) == RS_IDLE && queued < cap {
        let head = ffi::load_u64(s + 88);
        let resv = (head + queued) % cap;
        ffi::store_u64(s + 152, resv);
        ffi::store_i32(s + 100, RS_SUBMITTED);
        ffi::store_u64(s + 104, ffi::load_u64(s + 104) + 1);
        ffi::cond_signal(cv);
    }
    ffi::mutex_unlock(mu);
    cordis_service::TASK_POLL_PENDING
}

fn stream_cancel_impl(s: u64) {
    let mu = ffi::load_u64(s + 128);
    ffi::mutex_lock(mu);
    let fl = ffi::load_u32(s + 124);
    if (fl & FL_CANCELLED) != 0 {
        ffi::mutex_unlock(mu);
        return;
    }
    ffi::store_u32(s + 124, fl | FL_CANCELLED);
    ffi::store_u32(s + 84, 0);
    ffi::store_u32(s + 96, 0);
    if ffi::load_i32(s + 100) == RS_RECEIVING {
        net::cancelable_interrupt(ffi::load_u64(s + 168), ffi::load_u64(s + 64));
    } else {
        ffi::store_i32(s + 100, RS_IDLE);
    }
    cordis_service::wake_waker_at(s + 176, cordis_service::TASK_WAKE_READY);
    ffi::mutex_unlock(mu);
}

export raw "k_cordis_tcp_stream_cancel_raw" fn tcp_stream_cancel_raw(s: u64) {
    stream_cancel_impl(s);
}

export raw "k_cordis_tcp_stream_drain_raw" fn tcp_stream_drain_raw(s: u64) -> bool {
    let mu = ffi::load_u64(s + 128);
    ffi::mutex_lock(mu);
    let rs = ffi::load_i32(s + 100);
    let ok = rs != RS_RECEIVING && rs != RS_SUBMITTED;
    ffi::mutex_unlock(mu);
    ok
}

export raw "k_cordis_tcp_stream_arm_raw" fn tcp_stream_arm_raw(s: u64, waker: u64) -> bool {
    let mu = ffi::load_u64(s + 128);
    let cap = ffi::load_u32(s + 80);
    ffi::mutex_lock(mu);
    let rs = ffi::load_i32(s + 100);
    let fl = ffi::load_u32(s + 124);
    let queued = ffi::load_u32(s + 84);
    if rs == RS_COMPLETE {
        ffi::mutex_unlock(mu);
        return false;
    }
    if rs == RS_IDLE && ((fl & FL_CANCELLED) != 0 || queued < cap) {
        ffi::mutex_unlock(mu);
        return false;
    }
    if waker != 0 && ffi::load_u64(waker + 8) != 0 {
        ffi::store_u64(s + 176, ffi::load_u64(waker));
        ffi::store_u64(s + 184, ffi::load_u64(waker + 8));
    }
    ffi::mutex_unlock(mu);
    true
}

export raw "k_cordis_tcp_stream_finish_raw" fn tcp_stream_finish_raw(s: u64, state: i32, started: bool) {
    let _ = started;
    let mu = ffi::load_u64(s + 128);
    let cv = ffi::load_u64(s + 136);
    ffi::mutex_lock(mu);
    ffi::store_i32(s + 100, RS_IDLE);
    ffi::store_u32(s + 124, ffi::load_u32(s + 124) | FL_STOP);
    let th = ffi::load_u64(s + 144);
    ffi::store_u64(s + 144, 0);
    let io = ffi::load_u64(s + 168);
    let sock = ffi::load_u64(s + 64);
    ffi::mutex_unlock(mu);
    ffi::cond_signal(cv);
    if th != 0 {
        net::cancelable_interrupt(io, sock);
        ffi::thread_join_raw(th);
    }
    stream_close_socket(s);
    ffi::mutex_lock(mu);
    if state == cordis_service::TASK_CANCELLED {
        ffi::store_i32(s + 112, TCP_STREAM_CANCELLED);
        ffi::store_i32(s + 116, 0);
        ffi::store_u32(s + 120, 0);
        ffi::store_u32(s + 84, 0);
        ffi::store_u32(s + 96, 0);
    } else if state == cordis_service::TASK_FAILED && ffi::load_i32(s + 112) == TCP_STREAM_PENDING {
        ffi::store_i32(s + 112, TCP_STREAM_ERROR);
        ffi::store_i32(s + 116, net::raw_errno(0));
        ffi::store_u32(s + 120, 0);
    }
    let fl = ffi::load_u32(s + 124) & (~FL_PUMP_LIVE);
    ffi::store_u32(s + 124, fl);
    let destroy = (fl & FL_READER_OPEN) == 0;
    ffi::mutex_unlock(mu);
    if destroy {
        stream_destroy(s);
    }
}

export raw "k_cordis_tcp_stream_open_raw" fn tcp_stream_open_raw(state: u64, token: u64, capacity: u32) -> u64 {
    let _ = state;
    if !net::raw_valid(token) || capacity == 0 || capacity > TCP_STREAM_MAX_CAPACITY { return 0; }
    if cordis_service::fault_inject("cordis.tcp_stream.alloc_fail") { return 0; }
    let s = ffi::alloc(200);
    let chunks = ffi::alloc((capacity as i64) * 4104);
    let mu = ffi::mutex_new();
    let cv = ffi::cond_new();
    let io = net::cancelable_new();
    if s == 0 || chunks == 0 || mu == 0 || cv == 0 || io == 0 {
        if io != 0 { net::cancelable_free(io); }
        if cv != 0 { ffi::cond_free(cv); }
        if mu != 0 { ffi::mutex_free(mu); }
        ffi::free(chunks);
        ffi::free(s);
        return 0;
    }
    ffi::store_u64(s + 64, token);
    ffi::store_u64(s + 72, chunks);
    ffi::store_u32(s + 80, capacity);
    ffi::store_u32(s + 124, FL_READER_OPEN);
    ffi::store_u64(s + 128, mu);
    ffi::store_u64(s + 136, cv);
    ffi::store_u64(s + 168, io);
    ffi::store_i32(s + 192, 1);
    s
}

export raw "k_cordis_tcp_stream_pump_raw" fn tcp_stream_pump_raw(state: u64, s: u64) -> u64 {
    let _ = state;
    if s == 0 { return 0; }
    let fl = ffi::load_u32(s + 124);
    if (fl & FL_PUMP_CLAIMED) != 0 { return 0; }
    ffi::store_u32(s + 124, fl | FL_PUMP_CLAIMED | FL_PUMP_LIVE);
    ffi::store_u32(s, cordis_service::FT_ABI_VERSION);
    ffi::store_u32(s + 4, cordis_service::FT_READY_SIZE);
    ffi::store_u64(s + 8, 12); // sizeof(k_tcp_stream_read_result)
    ffi::store_u64(s + 16, s);
    ffi::store_u64(s + 24, c_fn_ptr(tcp_stream_poll_raw));
    ffi::store_u64(s + 32, c_fn_ptr(tcp_stream_cancel_raw));
    ffi::store_u64(s + 40, c_fn_ptr(tcp_stream_drain_raw));
    ffi::store_u64(s + 48, c_fn_ptr(tcp_stream_finish_raw));
    ffi::store_u64(s + 56, c_fn_ptr(tcp_stream_arm_raw));
    s
}

export raw "k_cordis_tcp_stream_take_raw" fn tcp_stream_take_raw(state: u64, s: u64, dst: u64, capacity: u32) -> TcpStreamReadResult {
    let _ = state;
    if s == 0 || dst == 0 || capacity == 0 {
        return TcpStreamReadResult { status: TCP_STREAM_ERROR, error: net::raw_errno(0), count: 0 };
    }
    let mu = ffi::load_u64(s + 128);
    ffi::mutex_lock(mu);
    let queued = ffi::load_u32(s + 84);
    if queued == 0 {
        let res = TcpStreamReadResult {
            status: ffi::load_i32(s + 112),
            error:  ffi::load_i32(s + 116),
            count:  ffi::load_u32(s + 120),
        };
        ffi::mutex_unlock(mu);
        return res;
    }
    let cap = ffi::load_u32(s + 80);
    let head = ffi::load_u64(s + 88);
    let hoff = ffi::load_u32(s + 96);
    let chunks = ffi::load_u64(s + 72);
    let cbase = chunks + head * CHUNK_STRIDE;
    let csize = ffi::load_u32(cbase);
    let avail = csize - hoff;
    let count = if capacity < avail { capacity } else { avail };
    ffi::memcpy(dst, cbase + 8 + hoff, count);
    let next_off = hoff + count;
    if next_off == csize {
        ffi::store_u64(s + 88, (head + 1) % cap);
        ffi::store_u32(s + 96, 0);
        ffi::store_u32(s + 84, queued - 1);
        if queued == cap {
            cordis_service::wake_waker_at(s + 176, cordis_service::TASK_WAKE_READY);
        }
    } else {
        ffi::store_u32(s + 96, next_off);
    }
    ffi::mutex_unlock(mu);
    TcpStreamReadResult { status: TCP_STREAM_DATA, error: 0, count: count }
}

export raw "k_cordis_tcp_stream_stats_raw" fn tcp_stream_stats_raw(state: u64, s: u64) -> TcpStreamStats {
    let _ = state;
    if s == 0 { return TcpStreamStats {}; }
    let mu = ffi::load_u64(s + 128);
    ffi::mutex_lock(mu);
    let res = TcpStreamStats {
        submitted: ffi::load_u64(s + 104),
        queued:    ffi::load_u32(s + 84),
        reading:   if ffi::load_i32(s + 100) == RS_RECEIVING { 1 } else { 0 },
    };
    ffi::mutex_unlock(mu);
    res
}

export raw "k_cordis_tcp_stream_close_raw" fn tcp_stream_close_raw(state: u64, s: u64) {
    let _ = state;
    if s == 0 { return; }
    let mu = ffi::load_u64(s + 128);
    ffi::mutex_lock(mu);
    let fl = ffi::load_u32(s + 124);
    if (fl & FL_PUMP_LIVE) != 0 {
        ffi::store_u32(s + 124, fl & (~FL_READER_OPEN));
        ffi::mutex_unlock(mu);
        stream_cancel_impl(s);
    } else {
        ffi::mutex_unlock(mu);
        stream_destroy(s);
    }
}

fn alloc_tcp_stream_api(start_fp: u64, stop_fp: u64) -> u64 {
    let p = ffi::alloc(64);
    ffi::store_u32(p, TCP_STREAM_ABI);
    ffi::store_u32(p + 4, 64);
    ffi::store_u64(p + 8, start_fp);
    ffi::store_u64(p + 16, stop_fp);
    ffi::store_u64(p + 24, c_fn_ptr(tcp_stream_open_raw));
    ffi::store_u64(p + 32, c_fn_ptr(tcp_stream_pump_raw));
    ffi::store_u64(p + 40, c_fn_ptr(tcp_stream_take_raw));
    ffi::store_u64(p + 48, c_fn_ptr(tcp_stream_stats_raw));
    ffi::store_u64(p + 56, c_fn_ptr(tcp_stream_close_raw));
    p
}

var g_tcp_stream_api: u64 = 0;

fn get_tcp_stream_api() -> u64 {
    if g_tcp_stream_api == 0 {
        g_tcp_stream_api = alloc_tcp_stream_api(c_fn_ptr(tcp_start_raw), c_fn_ptr(tcp_stop_raw));
    }
    g_tcp_stream_api
}

// ---- Host-side TcpStreamReader wrapper (pins provider Generation) -----------

extern ptr fn call_stream_open(fp: u64, state: u64, socket: u64, cap: u32) -> u64;
extern ptr fn call_stream_pump(fp: u64, state: u64, reader: u64) -> u64;
extern ptr fn call_stream_take(fp: u64, state: u64, reader: u64, dst: u64, cap: u32) -> TcpStreamReadResult;
extern ptr fn call_stream_stats(fp: u64, state: u64, reader: u64) -> TcpStreamStats;
extern ptr fn call_stream_close(fp: u64, state: u64, reader: u64);

fn stream_api_supports(api: u64) -> bool {
    api != 0 &&
    ffi::load_u64(api + 24) != 0 &&
    ffi::load_u64(api + 32) != 0 &&
    ffi::load_u64(api + 40) != 0 &&
    ffi::load_u64(api + 48) != 0 &&
    ffi::load_u64(api + 56) != 0
}

// HostTcpStreamReader layout (16 bytes):
//   0: ctrl (retained strong ref to provider Generation)
//   8: reader (provider's k_tcp_stream_reader *)
fn host_stream_open(ctrl: u64, socket: u64, capacity: u32) -> u64 {
    if ctrl == 0 { return 0; }
    let api = cordis_service::gen_api(ctrl);
    let st = cordis_service::gen_state(ctrl);
    if !stream_api_supports(api) { return 0; }
    let r = call_stream_open(ffi::load_u64(api + 24), st, socket, capacity);
    if r == 0 { return 0; }
    let wrap = ffi::alloc(16);
    if wrap == 0 {
        call_stream_close(ffi::load_u64(api + 56), st, r);
        return 0;
    }
    let _ = cordis_service::gen_retain(ctrl);
    ffi::store_u64(wrap, ctrl);
    ffi::store_u64(wrap + 8, r);
    wrap
}

fn host_stream_pump(wrap: u64) -> u64 {
    if wrap == 0 { return 0; }
    let ctrl = ffi::load_u64(wrap);
    let r = ffi::load_u64(wrap + 8);
    let api = cordis_service::gen_api(ctrl);
    let st = cordis_service::gen_state(ctrl);
    let task = call_stream_pump(ffi::load_u64(api + 32), st, r);
    if task == 0 { return 0; }
    cordis_service::pin_foreign_task(ctrl, task)
}

fn host_stream_take(wrap: u64, dst: u64, len: i64) -> TcpStreamReadResult {
    if wrap == 0 || dst == 0 || len <= 0 {
        return TcpStreamReadResult { status: TCP_STREAM_ERROR, error: net::raw_errno(0), count: 0 };
    }
    let ctrl = ffi::load_u64(wrap);
    let r = ffi::load_u64(wrap + 8);
    let api = cordis_service::gen_api(ctrl);
    let st = cordis_service::gen_state(ctrl);
    let cap: u32 = if len > 4294967295 { 4294967295 } else { len as u32 };
    call_stream_take(ffi::load_u64(api + 40), st, r, dst, cap)
}

fn host_stream_stats(wrap: u64) -> TcpStreamStats {
    if wrap == 0 { return TcpStreamStats {}; }
    let ctrl = ffi::load_u64(wrap);
    let r = ffi::load_u64(wrap + 8);
    let api = cordis_service::gen_api(ctrl);
    let st = cordis_service::gen_state(ctrl);
    call_stream_stats(ffi::load_u64(api + 48), st, r)
}

fn host_stream_provider_id(wrap: u64, out: u8[>..]&) {
    if wrap == 0 { return; }
    cordis_service::gen_id(ffi::load_u64(wrap), out);
}

fn host_stream_close(wrap: u64) {
    if wrap == 0 { return; }
    let ctrl = ffi::load_u64(wrap);
    let r = ffi::load_u64(wrap + 8);
    let api = cordis_service::gen_api(ctrl);
    let st = cordis_service::gen_state(ctrl);
    if api != 0 && r != 0 {
        call_stream_close(ffi::load_u64(api + 56), st, r);
    }
    ffi::free(wrap);
    cordis_service::gen_release(ctrl);
}
