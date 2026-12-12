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

fn main() {
    for capacity in [1, 2, 3, 7, 64, 257] { exercise(capacity); }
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
