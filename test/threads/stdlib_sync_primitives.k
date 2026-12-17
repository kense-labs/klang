// Multi-threaded contention verification for Wave 11 sync primitives
// (Once, WaitGroup, Semaphore, RwLock).
import std;
import os;
import sync;

thread_fn sync_once_worker(oh: u64, cnt_h: u64, wg_mu: u64, wg_cnt: u64, wg_tok: u64) {
    let o = sync::Once { state: sync::AtomicI64 { h: oh } };
    let c = sync::AtomicI64 { h: cnt_h };
    if sync::once_begin(o) {
        sleep_ms(3);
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

thread_fn sync_rw_sem_worker(rw_h: u64, sem_h: u64, sem_cap: i64, acc_h: u64) {
    let rw = sync::RwLock { state: sync::AtomicI64 { h: rw_h } };
    let sem = sync::Semaphore { permits: sync::AtomicI64 { h: sem_h }, cap: sem_cap };
    let acc = sync::AtomicI64 { h: acc_h };
    assert(sync::sem_acquire(sem, 2000));
    sync::rwlock_read_lock(rw);
    sleep_ms(2);
    assert(sync::rwlock_read_unlock(rw));
    sync::rwlock_write_lock(rw);
    let _ = sync::atomic_i64_fetch_add(acc, 1);
    assert(sync::rwlock_write_unlock(rw));
    assert(sync::sem_release(sem));
}

fn main() {
    var o = sync::once_new();
    assert(!sync::once_is_done(o));
    var cnt = sync::atomic_i64_new(0);
    var wg = sync::wg_new();
    assert(sync::wg_wait(wg, 10) && !sync::wg_done(wg) && !sync::wg_add(wg, 0));
    assert(sync::wg_add(wg, 3) && sync::wg_count(wg) == 3);
    let t1 = thread_spawn(sync_once_worker, o.state.h, cnt.h, wg.mu.h, wg.count.h, wg.done_tok.h);
    let t2 = thread_spawn(sync_once_worker, o.state.h, cnt.h, wg.mu.h, wg.count.h, wg.done_tok.h);
    let t3 = thread_spawn(sync_once_worker, o.state.h, cnt.h, wg.mu.h, wg.count.h, wg.done_tok.h);
    assert(sync::wg_wait(wg, 5000));
    thread_wait(t1);
    thread_wait(t2);
    thread_wait(t3);
    assert(sync::once_is_done(o) && !sync::once_begin(o));
    assert(sync::atomic_i64_load(cnt) == 1 && sync::wg_count(wg) == 0);
    sync::once_free(o);
    sync::wg_free(wg);

    var sem = sync::sem_new(2, 2);
    var rw = sync::rwlock_new();
    assert(sync::rwlock_try_write_lock(rw) && !sync::rwlock_try_read_lock(rw));
    let w1 = thread_spawn(sync_rw_sem_worker, rw.state.h, sem.permits.h, sem.cap, cnt.h);
    let w2 = thread_spawn(sync_rw_sem_worker, rw.state.h, sem.permits.h, sem.cap, cnt.h);
    sleep_ms(3);
    assert(sync::rwlock_write_unlock(rw));
    thread_wait(w1);
    thread_wait(w2);
    assert(sync::atomic_i64_load(cnt) == 3 && sync::sem_available(sem) == 2);

    sync::rwlock_free(rw);
    sync::sem_free(sem);
    sync::atomic_i64_free(cnt);
    print("sync_threads: ok");
}
