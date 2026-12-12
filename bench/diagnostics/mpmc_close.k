// Close from two threads while a producer is still sending. The reader
// must see exactly the accepted prefix, including any queued at close.
import std;
import os;
import ffi;
import mpmc;

thread_fn produce(p: u64, cap: i64, count: u64) {
    let q = mpmc::Ring { address: p, capacity: cap };
    var sent: i64 = 0;
    loop {
        let status = mpmc::try_send(q, sent);
        if status < 0 { break; }
        if status > 0 { sent++; }
    }
    ffi::atomic_store_i64(count, sent);
}

thread_fn finish(p: u64, cap: i64) {
    mpmc::close(mpmc::Ring { address: p, capacity: cap });
}

fn check(cap: i64) {
    let q = mpmc::open(cap);
    assert(q.address != 0);
    defer mpmc::release(q);
    let count = ffi::alloc(8);
    assert(count != 0);
    defer ffi::free(count);
    ffi::atomic_store_i64(count, -1);
    let writer = thread_spawn(produce, q.address, cap, count);
    assert(writer >= 0);
    var taken: i64 = 0;
    while taken < 4 * cap + 1 {
        let item, status = mpmc::try_recv(q);
        assert(status >= 0);
        if status > 0 { assert(item == taken); taken++; }
    }
    let closer = thread_spawn(finish, q.address, cap);
    assert(closer >= 0);
    mpmc::close(q);
    loop {
        let item, status = mpmc::try_recv(q);
        if status < 0 { break; }
        if status > 0 { assert(item == taken); taken++; }
    }
    assert(thread_wait(closer) && thread_wait(writer));
    assert(ffi::atomic_load_i64(count) == taken);
    assert(mpmc::try_send(q, taken) == -1);
}

fn main() {
    check(31);
    check(32);
    check(33);
    check(1024);
    check(4096);
    print(1);
}
