import std;
import os;
import mpmc;
import ffi;

thread_fn send(p: u64, cap: i64, base: i64, n: i64) {
    let q = mpmc::Ring { address: p, capacity: cap };
    for i in n {
        loop {
            let status = mpmc::try_send(q, base + i);
            assert(status >= 0);
            if status > 0 { break; }
        }
    }
}

thread_fn receive(p: u64, cap: i64, seen: u64, n: i64) {
    let q = mpmc::Ring { address: p, capacity: cap };
    loop {
        let v, status = mpmc::try_recv(q);
        if status < 0 { return; }
        if status > 0 {
            assert(v >= 0 && v < n);
            assert(ffi::atomic_cas_i64(seen + ((v * 8) as! u64), 0, 1));
        }
    }
}

fn check(cap: i64, n: i64) {
    let q = mpmc::open(cap);
    assert(q.address != 0);
    defer mpmc::release(q);
    let seen = ffi::alloc(16 * n);
    assert(seen != 0);
    defer ffi::free(seen);
    for i in n * 2 { ffi::atomic_store_i64(seen + ((i * 8) as! u64), 0); }
    let a = thread_spawn(send, q.address, cap, 0, n);
    let b = thread_spawn(send, q.address, cap, n, n);
    let c = thread_spawn(receive, q.address, cap, seen, 2 * n);
    let d = thread_spawn(receive, q.address, cap, seen, 2 * n);
    assert(a >= 0 && b >= 0 && c >= 0 && d >= 0);
    assert(thread_wait(a) && thread_wait(b));
    mpmc::close(q);
    assert(thread_wait(c) && thread_wait(d));
    for i in n * 2 { assert(ffi::atomic_load_i64(seen + ((i * 8) as! u64)) == 1); }
    assert(mpmc::try_send(q, 0) == -1);
}

fn main() {
    check(1, 20000);
    check(2, 20000);
    check(7, 20000);
    check(257, 20000);
    print(1);
}
