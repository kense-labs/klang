import std;
import os;
import channel;

thread_fn produce(id: u64, n: i64, base: i64, finish: bool) {
    let ch = channel::Channel<i64> { id: id };
    for i in n { assert(channel::send_blocking(ch, base + i)); }
    if finish { channel::close(ch); }
}

thread_fn delayed_close(id: u64) {
    sleep_ms(10);
    channel::close(channel::Channel<i64> { id: id });
}

fn stress() {
    let ch = channel::open<i64>(1);
    defer channel::release(ch);
    let a = thread_spawn(produce, ch.id, 1000, 0, false);
    let b = thread_spawn(produce, ch.id, 1000, 1000, false);
    assert(a >= 0 && b >= 0);
    var next: i64[2] = [0, 1000];
    for i in 2000 {
        let v, ok = channel::recv_blocking(ch);
        assert(ok && v >= 0 && v < 2000);
        let source = v / 1000;
        assert(v == next[source]);
        next[source]++;
    }
    assert(thread_wait(a) && thread_wait(b));
    assert(next[0] == 1000 && next[1] == 2000);
    assert(channel::send_blocking(ch, 42));
    let closer = thread_spawn(delayed_close, ch.id);
    assert(closer >= 0 && !channel::send_blocking(ch, 43));
    assert(thread_wait(closer));
    let last, got = channel::recv_blocking(ch);
    assert(got && last == 42 && channel::len(ch) == 0);
    let empty = channel::open<i64>(1);
    defer channel::release(empty);
    let other = thread_spawn(delayed_close, empty.id);
    assert(other >= 0);
    let _, more = channel::recv_blocking(empty);
    assert(!more && thread_wait(other));
    print(1);
}

fn main() {
    let argv = args();
    if argv.len == 1 { stress(); return; }
    assert(argv.len == 3);
    let n, a = parse_int(argv[1]);
    let capacity, b = parse_int(argv[2]);
    assert(a && b && n >= 0 && n <= 65536 && capacity > 0);
    let ch = channel::open<i64>(capacity);
    defer channel::release(ch);
    let worker = thread_spawn(produce, ch.id, n, 0, true);
    assert(worker >= 0);
    var total: i64 = 0;
    for i in n {
        let v, ok = channel::recv_blocking(ch);
        assert(ok && v == i);
        total += v;
    }
    let _, more = channel::recv_blocking(ch);
    assert(!more && thread_wait(worker));
    print(total);
}
