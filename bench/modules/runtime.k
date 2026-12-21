// Runtime work with explicit message capacity and identical payload checks.
import std;
import os;
import net;
import channel;

extern fn perf_mix(x: i64, y: i64) -> i64;

async fn produce(ch: channel::Channel<i64>, n: i64, fast: bool) -> bool {
    for i in n {
        if fast && channel::try_send<i64>(ch, i) == 1 { continue; }
        if !await channel::send_async<i64>(ch, i) { return false; }
    }
    channel::close<i64>(ch);
    true
}

async fn consume(ch: channel::Channel<i64>, fast: bool) -> i64 {
    var total: i64 = 0;
    while true {
        if fast {
            let ready, status = channel::try_recv<i64>(ch);
            if status == 1 { total += ready; continue; }
            if status < 0 { break; }
        }
        let value, ok = await channel::recv_async<i64>(ch);
        if !ok { break; }
        total += value;
    }
    total
}

async fn channel_run(n: i64, fast: bool, capacity: i64) -> i64 {
    let ch = channel::open<i64>(capacity);
    defer channel::release<i64>(ch);
    let sender = produce(ch, n, fast);
    let receiver = consume(ch, fast);
    let sent, result = await task_join(sender, receiver);
    assert(sent);
    result
}

thread_fn channel_thread_produce(id: u64, count: i64) {
    let ch = channel::Channel<i64> { id: id };
    for value in count {
        assert(channel::send_async(ch, value).join());
    }
    channel::close(ch);
}

fn channel_thread_run(count: i64, capacity: i64) -> i64 {
    let ch = channel::open<i64>(capacity);
    defer channel::release(ch);
    let producer = thread_spawn(channel_thread_produce, ch.id, count);
    var total: i64 = 0;
    for expected in count {
        let value, ok = channel::recv_async(ch).join();
        assert(ok && value == expected);
        total += value;
    }
    let _, ok = channel::recv_async(ch).join();
    assert(!ok);
    thread_wait(producer);
    total
}

thread_fn channel_stream_produce(id: u64, count: i64) {
    let ch = channel::Channel<i64> { id: id };
    assert(produce(ch, count, false).join());
}

async fn receive_ordered(ch: channel::Channel<i64>, count: i64) -> i64 {
    var total: i64 = 0;
    for expected in count {
        let value, ok = await channel::recv_async(ch);
        assert(ok && value == expected);
        total += value;
    }
    let _, ok = await channel::recv_async(ch);
    assert(!ok);
    total
}

fn channel_thread_stream(count: i64, capacity: i64) -> i64 {
    let ch = channel::open<i64>(capacity);
    defer channel::release(ch);
    let producer = thread_spawn(channel_stream_produce, ch.id, count);
    let total = receive_ordered(ch, count).join();
    assert(thread_wait(producer));
    total
}

struct Packet {
    sequence: i64,
    data: u8[],
}

async fn send_packets(ch: channel::Channel<Packet>, count: i64, width: i64) {
    for sequence in count {
        let fill = (sequence % 251) as u8;
        var data: u8[>..] = [];
        data.resize(width + sequence % 13, fill);
        data[0] = fill ^ 37;
        assert(await channel::send_async(ch, Packet { sequence: sequence, data: data[..] }));
    }
    channel::close(ch);
}

async fn receive_packets(ch: channel::Channel<Packet>, count: i64, width: i64) -> i64 {
    var sequence: i64 = 0;
    var checksum: i64 = 0;
    loop {
        match await channel::recv_any_async(ch) {
            Value v => {
                let fill = (sequence % 251) as u8;
                assert(v.item.sequence == sequence && v.item.data.len == width + sequence % 13);
                assert(v.item.data[0] == (fill ^ 37));
                checksum += v.item.data[0];
                for byte in v.item.data[1..] {
                    assert(byte == fill);
                    checksum += byte;
                }
                sequence += 1;
            },
            Empty => { exit(2); },
            Closed => { break; },
        }
    }
    assert(sequence == count);
    return checksum;
}

async fn channel_packets(count: i64, capacity: i64, width: i64) -> i64 {
    let ch = channel::open<Packet>(capacity);
    defer channel::release(ch);
    return await task_join(send_packets(ch, count, width), receive_packets(ch, count, width));
}

thread_fn channel_thread_send_packets(id: u64, count: i64, width: i64) {
    let ch = channel::Channel<Packet> { id: id };
    send_packets(ch, count, width).join();
}

fn channel_thread_packets(count: i64, capacity: i64, width: i64) -> i64 {
    let ch = channel::open<Packet>(capacity);
    defer channel::release(ch);
    let producer = thread_spawn(channel_thread_send_packets, ch.id, count, width);
    let checksum = receive_packets(ch, count, width).join();
    assert(thread_wait(producer));
    checksum
}

async fn owned_bytes(length: i64, value: u8) -> u8[>..] {
    var out: u8[>..] = [];
    out.resize(length, value);
    out[0] = value ^ 91;
    return out;
}

async fn task_bytes_run(n: i64, width: i64) -> i64 {
    var sum: i64 = 0;
    for i in n {
        let data = await owned_bytes(width + i % 113, (i % 251) as u8);
        for byte in data { sum += byte; }
    }
    return sum;
}

async fn tcp_writer(port: i32, blocks: i64, write_size: i64) -> bool {
    let socket = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if socket <= 0 { return false; }
    defer net::close(socket);
    var data: u8[>..] = [];
    data.resize(write_size, 90);
    for i in blocks {
        var offset = 0;
        while offset < data.len {
            let written = await net::write_async(socket, data[offset..], 5000);
            if written <= 0 { return false; }
            offset += written;
        }
    }
    true
}

async fn tcp_reader(listener: i64, read_size: i64) -> i64 {
    let socket = await net::accept_async(listener, 5000);
    assert(socket > 0);
    defer net::close(socket);
    var data: u8[>..] = [];
    var total = 0;
    while true {
        data.clear();
        let count = await net::read_async(socket, data, read_size, 5000);
        assert(count >= 0);
        if count == 0 { break; }
        for byte in data { total += byte; }
    }
    total
}

async fn tcp_run(blocks: i64, write_size: i64, read_size: i64) -> i64 {
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer net::close(listener);
    let server = tcp_reader(listener, read_size);
    let client = tcp_writer(net::local_port(listener), blocks, write_size);
    let result, sent = await task_join(server, client);
    assert(sent);
    result
}

async fn echo_connection(listener: i64, messages: i64, width: i64) -> i64 {
    let socket = await net::accept_async(listener, 15000);
    assert(socket > 0);
    defer net::close(socket);
    var payload: u8[>..] = [];
    for _ in messages {
        payload.clear();
        while payload.len < width {
            let remaining = width - payload.len;
            let received = await net::read_async(socket, payload, remaining, 15000);
            assert(received > 0);
        }
        assert(await net::write_async(socket, payload[..], 15000) == width);
    }
    return messages;
}

async fn echo4(listener: i64, messages: i64, width: i64) -> i64 {
    let a, b, c, d = await task_join(echo_connection(listener, messages, width),
        echo_connection(listener, messages, width), echo_connection(listener, messages, width),
        echo_connection(listener, messages, width));
    return a + b + c + d;
}

async fn echo16(listener: i64, messages: i64, width: i64) -> i64 {
    let a, b, c, d = await task_join(echo4(listener, messages, width), echo4(listener, messages, width),
        echo4(listener, messages, width), echo4(listener, messages, width));
    return a + b + c + d;
}

async fn echo64(listener: i64, messages: i64, width: i64) -> i64 {
    let a, b, c, d = await task_join(echo16(listener, messages, width), echo16(listener, messages, width),
        echo16(listener, messages, width), echo16(listener, messages, width));
    return a + b + c + d;
}

fn echo_server(connections: i64, messages: i64, width: i64) -> i64 {
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer net::close(listener);
    print(net::local_port(listener));
    if connections == 1 { return echo_connection(listener, messages, width).join(); }
    if connections == 4 { return echo4(listener, messages, width).join(); }
    if connections == 16 { return echo16(listener, messages, width).join(); }
    assert(connections == 128);
    let a, b = task_join(echo64(listener, messages, width), echo64(listener, messages, width)).join();
    return a + b;
}

fn main() {
    let argv = args();
    assert(argv.len >= 3 && argv.len <= 5);
    let n, ok = parse_int(argv[2]);
    assert(ok && n > 0);
    if argv[1] == "channel" || argv[1] == "channel-fast" || argv[1] == "channel-thread" || argv[1] == "channel-thread-stream" {
        var capacity: i64 = 64;
        if argv.len == 4 {
            let parsed, valid = parse_int(argv[3]);
            assert(valid && parsed > 0);
            capacity = parsed;
        }
        if argv[1] == "channel-thread" {
            print(channel_thread_run(n, capacity));
        } else if argv[1] == "channel-thread-stream" {
            print(channel_thread_stream(n, capacity));
        } else {
            print(channel_run(n, argv[1] == "channel-fast", capacity).join());
        }
    } else if argv[1] == "tcp" || argv[1] == "tcp4" {
        var write_size: i64 = 4096;
        var read_size: i64 = 16384;
        if argv.len == 5 {
            let wc, write_ok = parse_int(argv[3]);
            let rc, read_ok = parse_int(argv[4]);
            assert(write_ok && read_ok && wc > 0 && rc > 0);
            write_size = wc;
            read_size = rc;
        }
        if argv[1] == "tcp" {
            print(tcp_run(n, write_size, read_size).join());
        } else {
            let a, b, c, d = task_join(
                tcp_run(n, write_size, read_size), tcp_run(n, write_size, read_size),
                tcp_run(n, write_size, read_size), tcp_run(n, write_size, read_size),
            ).join();
            print(a + b + c + d);
        }
    } else if argv[1] == "tcp-echo" {
        assert(argv.len == 5);
        let messages, messages_ok = parse_int(argv[3]);
        let width, width_ok = parse_int(argv[4]);
        assert(messages_ok && width_ok && messages > 0 && width > 0);
        print(echo_server(n, messages, width));
    } else if argv[1] == "channel-packets" || argv[1] == "channel-thread-packets" {
        assert(argv.len == 5);
        let capacity, capacity_ok = parse_int(argv[3]);
        let width, width_ok = parse_int(argv[4]);
        assert(capacity_ok && width_ok && capacity > 0 && width > 0);
        if argv[1] == "channel-thread-packets" {
            print(channel_thread_packets(n, capacity, width));
        } else {
            print(channel_packets(n, capacity, width).join());
        }
    } else if argv[1] == "task-bytes" {
        assert(argv.len == 4);
        let width, valid = parse_int(argv[3]);
        assert(valid && width > 0);
        print(task_bytes_run(n, width).join());
    } else if argv[1] == "ffi" {
        var checksum: i64 = 0;
        for i in n { checksum = perf_mix(checksum, i); }
        print(checksum);
    } else { exit(2); }
}
