// Multi-threaded contention coverage for stdlib/channel.k and stdlib/mpmc.k (§11.2).
import std;
import os;
import channel;
import mpmc;

thread_fn drain_after_delay(ch: channel::Channel<i64>) {
    sleep_ms(5);
    let v, ok = channel::recv_blocking(ch);
    assert(ok && v == 101);
    let v2, ok2 = channel::recv_blocking(ch);
    assert(ok2 && v2 == 202);
}

thread_fn send_after_delay(ch: channel::Channel<i64>) {
    sleep_ms(5);
    assert(channel::send_blocking(ch, 303));
}

thread_fn send_and_close_bytes(bc: channel::ByteChannel) {
    sleep_ms(5);
    assert(channel::send_async(bc, "hi").join());
    channel::close(bc);
}

thread_fn mpmc_prod(q: mpmc::Ring) {
    var i: i64 = 0;
    while i < 8000 {
        let r = mpmc::try_send(q, i);
        if r == 1 { i += 1; }
        else if r < 0 { break; }
    }
}

thread_fn mpmc_cons(q: mpmc::Ring) {
    var got: i64 = 0;
    while got < 8000 {
        let _, r = mpmc::try_recv(q);
        if r == 1 { got += 1; }
        else if r < 0 { break; }
    }
}

fn main() {
    // Exercise channel::handoff_pause on full send_blocking and empty recv_blocking.
    let one = channel::open<i64>(1);
    defer channel::release(one);
    assert(channel::send_blocking(one, 101));
    let td = thread_spawn(drain_after_delay, one);
    assert(channel::send_blocking(one, 202));
    assert(thread_wait(td));

    let ts = thread_spawn(send_after_delay, one);
    let rv, rok = channel::recv_blocking(one);
    assert(rok && rv == 303);
    assert(thread_wait(ts));

    // Exercise ByteChannel::recv_async waking on close with a buffered item.
    let bc = channel::open_bytes(2);
    defer channel::release(bc);
    let tb = thread_spawn(send_and_close_bytes, bc);
    let payload, bok = channel::recv_async(bc).join();
    assert(bok && payload[..] == "hi");
    let _, bok2 = channel::recv_async(bc).join();
    assert(!bok2);
    assert(thread_wait(tb));

    // Exercise small-ring (< SPLIT) MPMC CAS contention across 4 threads.
    let q = mpmc::open(8);
    assert(q.address != 0);
    defer mpmc::release(q);
    let p1 = thread_spawn(mpmc_prod, q);
    let p2 = thread_spawn(mpmc_prod, q);
    let c1 = thread_spawn(mpmc_cons, q);
    let c2 = thread_spawn(mpmc_cons, q);
    assert(thread_wait(p1) && thread_wait(p2));
    assert(thread_wait(c1) && thread_wait(c2));
    mpmc::close(q);

    print("ok");  // ok
}
