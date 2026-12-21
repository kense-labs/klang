// Multi-threaded contention verification for OS Condvar-backed Wave 12 sync primitives
// (Condvar, Once, WaitGroup, Semaphore, writer-fair RwLock).
import std;
import os;
import sync;

thread_fn sync_once_worker(omu: u64, ocv: u64, ost: u64, cnt_h: u64, wg_mu: u64, wg_cnt: u64, wg_tok: u64) {
    let o = sync::Once {
        mu:    sync::Mutex { h: omu },
        cv:    sync::Condvar { h: ocv },
        state: sync::AtomicI64 { h: ost },
    };
    let c = sync::AtomicI64 { h: cnt_h };
    if sync::once_begin(o) {
        sleep_ms(8);
        let _ = sync::atomic_i64_fetch_add(c, 1);
        sync::once_finish(o);
    }
    let wg = sync::WaitGroup {
        mu:       sync::Mutex { h: wg_mu },
        count:    sync::AtomicI64 { h: wg_cnt },
        done_tok: sync::CancelToken { h: wg_tok },
    };
    let _ = sync::wg_done(wg);
}

thread_fn sync_sem_blocker(smu: u64, scv: u64, sp: u64, scap: i64, acc_h: u64) {
    let sem = sync::Semaphore {
        mu:      sync::Mutex { h: smu },
        cv:      sync::Condvar { h: scv },
        permits: sync::AtomicI64 { h: sp },
        cap:     scap,
    };
    let acc = sync::AtomicI64 { h: acc_h };
    // Blocking acquire (timeout_ms = -1) exercises cond_wait -> woken by sem_release.
    assert(sync::sem_acquire(sem, -1));
    let _ = sync::atomic_i64_fetch_add(acc, 1);
    assert(sync::sem_release(sem));
}

thread_fn sync_rw_worker(rmu: u64, rcv: u64, rst: u64, rww: u64, acc_h: u64) {
    let rw = sync::RwLock {
        mu:     sync::Mutex { h: rmu },
        cv:     sync::Condvar { h: rcv },
        state:  sync::AtomicI64 { h: rst },
        wait_w: sync::AtomicI64 { h: rww },
    };
    let acc = sync::AtomicI64 { h: acc_h };
    sync::rwlock_read_lock(rw);
    sleep_ms(4);
    assert(sync::rwlock_read_unlock(rw));
    sync::rwlock_write_lock(rw);
    let _ = sync::atomic_i64_fetch_add(acc, 1);
    assert(sync::rwlock_write_unlock(rw));
}

fn main() {
    // 1. Once (OS Condvar zero-latency wakeup) + WaitGroup
    var o = sync::once_new();
    assert(!sync::once_is_done(o));
    var cnt = sync::atomic_i64_new(0);
    var wg = sync::wg_new();
    assert(sync::wg_wait(wg, 10) && !sync::wg_done(wg) && !sync::wg_add(wg, 0));
    assert(sync::wg_add(wg, 3) && sync::wg_count(wg) == 3);
    let t1 = thread_spawn(sync_once_worker, o.mu.h, o.cv.h, o.state.h, cnt.h, wg.mu.h, wg.count.h, wg.done_tok.h);
    let t2 = thread_spawn(sync_once_worker, o.mu.h, o.cv.h, o.state.h, cnt.h, wg.mu.h, wg.count.h, wg.done_tok.h);
    let t3 = thread_spawn(sync_once_worker, o.mu.h, o.cv.h, o.state.h, cnt.h, wg.mu.h, wg.count.h, wg.done_tok.h);
    assert(sync::wg_wait(wg, 5000));
    thread_wait(t1);
    thread_wait(t2);
    thread_wait(t3);
    assert(sync::once_is_done(o) && !sync::once_begin(o));
    assert(sync::atomic_i64_load(cnt) == 1 && sync::wg_count(wg) == 0);
    sync::once_free(o);
    sync::wg_free(wg);

    // 2. Semaphore blocking cond_wait woken by sem_release
    var sem = sync::sem_new(0, 2);
    let sb = thread_spawn(sync_sem_blocker, sem.mu.h, sem.cv.h, sem.permits.h, sem.cap, cnt.h);
    sleep_ms(6);
    assert(sync::sem_release(sem));
    thread_wait(sb);
    assert(sync::atomic_i64_load(cnt) == 2 && sync::sem_available(sem) == 1);
    sync::sem_free(sem);

    // 3. Writer-fair RwLock: block readers behind writer, then block writer behind reader
    var rw = sync::rwlock_new();
    assert(sync::rwlock_try_write_lock(rw) && !sync::rwlock_try_read_lock(rw));
    let w1 = thread_spawn(sync_rw_worker, rw.mu.h, rw.cv.h, rw.state.h, rw.wait_w.h, cnt.h);
    let w2 = thread_spawn(sync_rw_worker, rw.mu.h, rw.cv.h, rw.state.h, rw.wait_w.h, cnt.h);
    sleep_ms(6);
    assert(sync::rwlock_write_unlock(rw));
    thread_wait(w1);
    thread_wait(w2);
    assert(sync::atomic_i64_load(cnt) == 4);
    sync::rwlock_free(rw);
    sync::atomic_i64_free(cnt);
    print("sync_threads: ok");
}
