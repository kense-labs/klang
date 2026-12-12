import std;
import os;
import channel;

thread_fn send(id: u64, n: i64, limit: i64) {
    let ch = channel::Channel<i64> { id: id };
    for i in n {
        var tries = 0;
        var sent = false;
        while tries < limit {
            let status = channel::try_send(ch, i);
            assert(status >= 0);
            if status > 0 { sent = true; break; }
            tries++;
        }
        if !sent { assert(channel::send_async(ch, i).join()); }
    }
    channel::close(ch);
}

thread_fn send_bytes(id: u64, n: i64) {
    let ch = channel::ByteChannel { id: id };
    var data: u8[16] = [0; 16];
    for i in n {
        data[0] = (i % 256) as! u8;
        data[1] = (i / 256) as! u8;
        assert(channel::send_async(ch, data).join());
    }
    channel::close(ch);
}

fn raw_handoff(n: i64, capacity: i64) {
    let ch = channel::open_bytes(capacity, 16);
    defer channel::release(ch);
    let worker = thread_spawn(send_bytes, ch.id, n);
    var data: u8[>..] = [];
    var total: i64 = 0;
    for i in n {
        data.resize(0);
        assert(channel::recv_async(ch, data).join());
        assert(data.len == 16);
        let value = data[0] + 256 * (data[1] as i64);
        assert(value == i);
        total += value;
    }
    assert(!channel::recv_async(ch, data).join() && thread_wait(worker));
    print(total);
}

fn main() {
    let argv = args();
    assert(argv.len == 6);
    let n, a = parse_int(argv[1]);
    let capacity, b = parse_int(argv[2]);
    let write_limit, c = parse_int(argv[3]);
    let read_limit, d = parse_int(argv[4]);
    assert(a && b && c && d);
    assert(n >= 0 && n <= 65536 && capacity > 0 && write_limit >= 0 && read_limit >= 0);
    if argv[5] == "raw" {
        assert(write_limit == 0 && read_limit == 0);
        raw_handoff(n, capacity);
        return;
    }
    assert(argv[5] == "typed");
    let ch = channel::open<i64>(capacity);
    defer channel::release(ch);
    let worker = thread_spawn(send, ch.id, n, write_limit);
    var total: i64 = 0;
    for i in n {
        var tries = 0;
        var got = false;
        while tries < read_limit {
            let value, status = channel::try_recv(ch);
            assert(status >= 0);
            if status > 0 { assert(value == i); total += value; got = true; break; }
            tries++;
        }
        if !got {
            let value, ok = channel::recv_async(ch).join();
            assert(ok && value == i);
            total += value;
        }
    }
    let _, more = channel::recv_async(ch).join();
    assert(!more && thread_wait(worker));
    print(total);
}
