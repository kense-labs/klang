// Multi-threaded contention test for OS Condvar-backed `cache::Singleflight`.
import std;
import os;
import sync;
import cache;

thread_fn sf_worker(smu: u64, scv: u64, sst: u64, sok: u64, loads_h: u64, done_h: u64) {
    let sf = cache::Singleflight {
        mu:    sync::Mutex { h: smu },
        cv:    sync::Condvar { h: scv },
        state: sync::AtomicI64 { h: sst },
        ok:    sync::AtomicI64 { h: sok },
    };
    let loads = sync::AtomicI64 { h: loads_h };
    let done = sync::AtomicI64 { h: done_h };
    if cache::sf_enter(sf) {
        sleep_ms(12);
        let _ = sync::atomic_i64_fetch_add(loads, 1);
        cache::sf_complete(sf, true);
    }
    assert(cache::sf_last_ok(sf));
    let _ = sync::atomic_i64_fetch_add(done, 1);
}

fn main() {
    var sf = cache::sf_new();
    var loads = sync::atomic_i64_new(0);
    var done = sync::atomic_i64_new(0);
    let t1 = thread_spawn(sf_worker, sf.mu.h, sf.cv.h, sf.state.h, sf.ok.h, loads.h, done.h);
    let t2 = thread_spawn(sf_worker, sf.mu.h, sf.cv.h, sf.state.h, sf.ok.h, loads.h, done.h);
    let t3 = thread_spawn(sf_worker, sf.mu.h, sf.cv.h, sf.state.h, sf.ok.h, loads.h, done.h);
    let t4 = thread_spawn(sf_worker, sf.mu.h, sf.cv.h, sf.state.h, sf.ok.h, loads.h, done.h);
    thread_wait(t1);
    thread_wait(t2);
    thread_wait(t3);
    thread_wait(t4);
    assert(sync::atomic_i64_load(loads) == 1);
    assert(sync::atomic_i64_load(done) == 4);
    cache::sf_free(sf);
    sync::atomic_i64_free(loads);
    sync::atomic_i64_free(done);
    print("singleflight_threads: ok");
}
