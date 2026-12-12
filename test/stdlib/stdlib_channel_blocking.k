import std;
import channel;

fn main() {
    let ch = channel::open<i64>(2);
    defer channel::release(ch);
    assert(channel::send_blocking(ch, -12));
    assert(channel::send_async(ch, 71).join());
    let a, ok = channel::recv_blocking(ch);
    assert(ok && a == -12);
    assert(channel::send_blocking(ch, 9));
    channel::close(ch);
    assert(!channel::send_blocking(ch, 42));
    let b, got = channel::recv_async(ch).join();
    assert(got && b == 71);
    let c, last = channel::recv_blocking(ch);
    assert(last && c == 9);
    let d, more = channel::recv_blocking(ch);
    assert(!more && d == 0 && channel::len(ch) == 0);

    let small = channel::open<i64>(1, 1);
    defer channel::release(small);
    assert(!channel::send_blocking(small, 1000000));
    assert(channel::len(small) == 0);
    print(1);
}
