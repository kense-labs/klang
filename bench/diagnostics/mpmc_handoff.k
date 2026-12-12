import std;
import os;
import mpmc;

thread_fn producer(address: u64, capacity: i64, n: i64) {
    let q = mpmc::Ring { address: address, capacity: capacity };
    for i in n {
        loop {
            let status = mpmc::try_send(q, i);
            assert(status >= 0);
            if status > 0 { break; }
        }
    }
    mpmc::close(q);
}

fn main() {
    let argv = args();
    assert(argv.len == 3);
    let n, a = parse_int(argv[1]);
    let capacity, b = parse_int(argv[2]);
    assert(a && b && n >= 0 && n <= 4294967295);
    let q = mpmc::open(capacity);
    assert(q.address != 0);
    defer mpmc::release(q);
    let worker = thread_spawn(producer, q.address, capacity, n);
    assert(worker >= 0);
    var total: i64 = 0;
    var count: i64 = 0;
    loop {
        let value, status = mpmc::try_recv(q);
        if status < 0 { break; }
        if status > 0 {
            assert(value == count);
            count++;
            total += value;
        }
    }
    assert(count == n && thread_wait(worker));
    print(total);
}
