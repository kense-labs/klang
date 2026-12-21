import channel;
import os;
import std;

struct Receipt {
    words: u64[],
}

thread_fn send_batch(channel_id: u64, start: i64, count: i64) {
    let ch = channel::Channel<i64> { id: channel_id };
    for i in count {
        assert(channel::send_async(ch, start + i).join());
    }
}

thread_fn receive_batch(channel_id: u64, result_id: u64, total: i64, ordered_start: i64) {
    let ch = channel::Channel<i64> { id: channel_id };
    let results = channel::Channel<Receipt> { id: result_id };
    var seen: u64[>..] = [];
    seen.resize((total + 63) / 64, 0);
    var next = ordered_start;
    loop {
        let value, ok = channel::recv_async(ch).join();
        if !ok { break; }
        assert(value >= 0 && value < total);
        if ordered_start >= 0 {
            assert(value == next);
            next += 1;
        }
        let index = value / 64;
        let mask = (1 as u64) << (value % 64);
        assert((seen[index] & mask) == 0);
        seen[index] |= mask;
    }
    assert(channel::send_async(results, Receipt { words: seen[..] }).join());
}

fn run(shared: bool, workers: i64, count: i64, capacity: i64) -> i64 {
    let total = workers * count;
    let results = channel::open<Receipt>(workers);
    defer channel::release(results);
    var channels: channel::Channel<i64>[>..] = [];
    let queue_count = if shared { 1 } else { workers };
    for i in queue_count {
        channels.push(channel::open<i64>(capacity));
    }
    var senders: i64[>..] = [];
    var receivers: i64[>..] = [];
    for worker in workers {
        let ch = channels[if shared { 0 } else { worker }];
        let start = worker * count;
        let ordered_start = if shared { -1 } else { start };
        receivers.push(thread_spawn(receive_batch, ch.id, results.id, total, ordered_start));
        senders.push(thread_spawn(send_batch, ch.id, start, count));
    }
    for sender in senders { assert(thread_wait(sender)); }
    for ch in channels { channel::close(ch); }
    for receiver in receivers { assert(thread_wait(receiver)); }
    channel::close(results);

    var seen: u64[>..] = [];
    seen.resize((total + 63) / 64, 0);
    for worker in workers {
        match channel::recv_any_async(results).join() {
            Value receipt => {
                assert(receipt.item.words.len == seen.len);
                for word in seen.len {
                    let delivered = receipt.item.words[word];
                    assert((seen[word] & delivered) == 0);
                    seen[word] |= delivered;
                }
            },
            _ => { exit(2); },
        }
    }
    match channel::recv_any_async(results).join() {
        Closed => {},
        _ => { exit(2); },
    }
    var checksum: i64 = 0;
    for value in total {
        assert(((seen[value / 64] >> (value % 64)) & 1) != 0);
        checksum += value;
    }
    for ch in channels { channel::release(ch); }
    checksum
}

fn main() {
    let argv = args();
    assert(argv.len == 5);
    assert(argv[1] == "shared" || argv[1] == "isolated");
    let workers, workers_ok = parse_int(argv[2]);
    let count, count_ok = parse_int(argv[3]);
    let capacity, capacity_ok = parse_int(argv[4]);
    assert(workers_ok && count_ok && capacity_ok && workers > 0 && count > 0 && capacity > 0);
    print(run(argv[1] == "shared", workers, count, capacity));
}
