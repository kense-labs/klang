import std;
import mpmc;

fn check(cap: i64) {
    let q = mpmc::open(cap);
    assert(q.address != 0);
    defer mpmc::release(q);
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

fn main() {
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
    check(257);
    print(1);
}
