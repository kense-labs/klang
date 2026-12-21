import std;
import spsc;

fn exercise(capacity: i64) {
    let q = spsc::open(capacity);
    assert(q.address != 0);
    defer spsc::release(q);
    for round in 9 {
        let _, empty = spsc::try_recv(q);
        assert(empty == 0);
        for i in capacity {
            assert(spsc::try_send(q, -1 - i - round * capacity) == 1);
        }
        assert(spsc::try_send(q, 99) == 0);
        if round == 8 {
            spsc::close(q);
            spsc::close(q);
            assert(spsc::try_send(q, 99) == -1);
        }
        for i in capacity {
            let value, status = spsc::try_recv(q);
            assert(status == 1 && value == -1 - i - round * capacity);
        }
    }
    let _, drained = spsc::try_recv(q);
    assert(drained == -1 && spsc::try_send(q, 0) == -1);
}

// Alternate a partial drain and refill so the two local cursors cross
// the wrap boundary at different times. Close with a partial batch left.
fn staggered(capacity: i64) {
    let q = spsc::open(capacity);
    assert(q.address != 0);
    defer spsc::release(q);
    var sent: i64 = 0;
    var taken: i64 = 0;
    for round in 32 {
        while sent - taken < capacity {
            assert(spsc::try_send(q, sent) == 1);
            sent++;
        }
        assert(spsc::try_send(q, -1) == 0);
        let amount = 1 + round % capacity;
        for i in amount {
            let value, status = spsc::try_recv(q);
            assert(status == 1 && value == taken);
            taken++;
        }
    }
    spsc::close(q);
    while taken < sent {
        let value, status = spsc::try_recv(q);
        assert(status == 1 && value == taken);
        taken++;
    }
    let _, end = spsc::try_recv(q);
    assert(end == -1);
}

fn check_layout() {
    let offsets: u64[] = [spsc::SEEN_HEAD, spsc::LOCAL_TAIL, spsc::SEEN_TAIL,
                          spsc::LOCAL_HEAD, spsc::SHARED_TAIL, spsc::SHARED_HEAD];
    let q = spsc::open(3);
    assert(q.address != 0);
    defer spsc::release(q);
    let first = spsc::slot(q, 0);
    assert(first == q.address + spsc::HEADER && first % 8 == 0);
    for i in offsets.len {
        assert(offsets[i] % 8 == 0 && q.address + offsets[i] + 8 <= first);
        for j in i { assert(offsets[i] != offsets[j]); }
    }
    assert(spsc::slot(q, 2) == first + 16 && spsc::slot(q, 3) == first);
}

fn main() {
    check_layout();
    for capacity in [1, 2, 3, 7, 64, 257] { exercise(capacity); staggered(capacity); }
    for bad in [-1, 0, 268435456] {
        let q = spsc::open(bad);
        assert(q.address == 0 && spsc::try_send(q, 42) == -1);
        let _, status = spsc::try_recv(q);
        assert(status == -1);
        spsc::close(q);
        spsc::release(q);
    }
    print("ok");
}
