import std;
import mpmc;
import ffi;

fn check(cap: i64) {
    let q = mpmc::open(cap);
    assert(q.address != 0);
    defer mpmc::release(q);
    let state = mpmc::state_address(q.address);
    assert(state % 128 == 0 && state >= q.address && state - q.address < 128);
    if cap >= mpmc::SPLIT {
        let write_guard = state + mpmc::GUARD;
        let read_guard = state + mpmc::READ_POS + mpmc::GUARD;
        ffi::atomic_store_i64(read_guard, 1);
        assert(mpmc::try_send(q, 13) == 1);
        let _, blocked = mpmc::try_recv(q);
        assert(blocked == 0);
        ffi::atomic_store_i64(read_guard, 0);
        ffi::atomic_store_i64(write_guard, 1);
        assert(mpmc::try_send(q, 17) == 0);
        let first, ok = mpmc::try_recv(q);
        assert(ok == 1 && first == 13);
        ffi::atomic_store_i64(write_guard, 0);
    } else {
        // Single-threaded fixture. Both ownership tags must block both APIs.
        let busy: i64[] = [mpmc::WRITING, mpmc::READING];
        assert(busy[0] != busy[1]);
        for tag in busy {
            ffi::atomic_store_i64(state, tag);
            assert(mpmc::try_send(q, 5) == 0);
            let _, retry = mpmc::try_recv(q);
            assert(retry == 0 && ffi::atomic_load_i64(state) == tag);
        }
        ffi::atomic_store_i64(state, 0);
    }
    let _, empty = mpmc::try_recv(q);
    assert(empty == 0);
    for i in cap { assert(mpmc::try_send(q, -1 - i) == 1); }
    for i in cap * 5 + 1 {
        assert(mpmc::try_send(q, 77) == 0);
        let value, ok = mpmc::try_recv(q);
        assert(ok == 1 && value == -1 - i);
        assert(mpmc::try_send(q, -1 - i - cap) == 1);
    }
    mpmc::close(q);
    mpmc::close(q);
    for i in cap {
        assert(mpmc::try_send(q, 11) == -1);
        let value, ok = mpmc::try_recv(q);
        assert(ok == 1 && value == -2 - cap * 5 - i);
    }
    let _, done = mpmc::try_recv(q);
    assert(done == -1);
}

fn check_retry() {
    let w = mpmc::WRITING;
    let r = mpmc::READING;
    let b = mpmc::STRIDE;
    assert(mpmc::same_side(0, w, w) && !mpmc::same_side(0, r, w));
    assert(mpmc::same_side(1, r, r) && !mpmc::same_side(1, w, r));
    // The head can advance or wrap independently of net occupancy.
    assert(mpmc::same_side(2 * b, 1, w));
    assert(!mpmc::same_side(2 * b, 1, r));
    assert(mpmc::same_side(1, b, r));
    assert(!mpmc::same_side(1, b, w));
    assert(!mpmc::same_side(1, b + 1, w));
    assert(!mpmc::same_side(1, 1, r));
    assert(!mpmc::same_side(0, mpmc::CLOSED + 1, w));
    assert(!mpmc::same_side(1, mpmc::CLOSED, r));
}

fn check_lost_race() {
    let q = mpmc::open(8);
    assert(q.address != 0);
    defer mpmc::release(q);
    let state = mpmc::state_address(q.address);
    ffi::atomic_store_i64(state, mpmc::WRITING);
    mpmc::lost_race(state, 8, 0, mpmc::WRITING);
    ffi::atomic_store_i64(state, mpmc::READING);
    mpmc::lost_race(state, 8, 0, mpmc::WRITING);
    ffi::atomic_store_i64(state, 0);
}

fn main() {
    check_retry();
    check_lost_race();
    for offset in 128 {
        let raw = 128 + (offset as! u64);
        let aligned = mpmc::state_address(raw);
        assert(aligned >= raw && aligned - raw < 128 && aligned % 128 == 0);
    }
    let invalid = mpmc::open(0);
    assert(invalid.address == 0 && mpmc::open(-1).address == 0);
    assert(mpmc::open(268435455).address == 0);
    assert(mpmc::try_send(invalid, 3) == -1);
    let _, failed = mpmc::try_recv(invalid);
    assert(failed == -1);
    mpmc::close(invalid);
    mpmc::release(invalid);
    check(1);
    check(2);
    check(7);
    check(31);
    check(32);
    check(33);
    check(257);
    check(1024);
    print(1);
}
