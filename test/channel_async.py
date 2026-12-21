"""Bounded async channels (stdlib/channel.k) + explicit task<...> integration:
ByteChannel backpressure & FIFO draining, instant cancellation of blocked
send_async/recv_async without item loss or corruption, cascade wakeup across
multiple blocked senders, generic Channel<T> over primitives, fixed structs,
variable-size structs and payload enums, polymorphic task<...> producers and
consumers, release() with pending waiters, and 32-bit WASI C emission check
across JIT, native, and --standalone."""
import subprocess
import sys
import tempfile
from pathlib import Path

import toolchain as tc


def channel_program():
    return r"""import channel;
import os;
import std;

struct Job {
    id: i32,
    score: f64,
}

struct Packet {
    tag: i32,
    bytes: u8[],
}

enum Msg {
    Ping { seq: i32 },
    Text { body: u8[] },
}

async fn byte_producer(ch: channel::ByteChannel, count: i64) -> i64 {
    var sent: i64 = 0;
    for i in 0..count {
        var msg: u8[>..] = [];
        msg.append("chunk-");
        msg.append(str(i));
        let ok = await channel::send_async(ch, msg[..]);
        if !ok { break; }
        sent += 1;
    }
    channel::close(ch);
    return sent;
}

async fn byte_consumer(ch: channel::ByteChannel) -> i64 {
    var received: i64 = 0;
    var ok_all = true;
    var buf: u8[>..] = [];
    loop {
        buf.clear();
        if !await channel::recv_async(ch, buf) { break; }
        var expected: u8[>..] = [];
        expected.append("chunk-");
        expected.append(str(received));
        if buf != expected { ok_all = false; }
        received += 1;
        if received % 4 == 0 {
            let _ = await delay_ms(2);
        }
    }
    return if ok_all { received } else { -1 };
}

async fn job_producer_even(ch: channel::Channel<Job>, n: i32) -> i64 {
    var sum: i64 = 0;
    var i: i32 = 0;
    while i < n {
        let id = i * 2;
        let ok = await channel::send_async(ch, Job { id: id, score: id * 0.5 });
        if !ok { return -1; }
        sum += id;
        i += 1;
    }
    return sum;
}

async fn job_producer_odd(ch: channel::Channel<Job>, n: i32) -> i64 {
    var sum: i64 = 0;
    var i: i32 = 0;
    while i < n {
        let id = i * 2 + 1;
        if i % 3 == 0 {
            let _ = await delay_ms(1);
        }
        let ok = await channel::send_async(ch, Job { id: id, score: id * 0.5 });
        if !ok { return -1; }
        sum += id;
        i += 1;
    }
    return sum;
}

fn pick_producer(odd: bool, ch: channel::Channel<Job>, n: i32) -> task<i64> {
    if odd { return job_producer_odd(ch, n); }
    return job_producer_even(ch, n);
}

async fn job_consumer(ch: channel::Channel<Job>) -> i64, i64 {
    var count: i64 = 0;
    var sum: i64 = 0;
    loop {
        let job, ok = await channel::recv_async(ch);
        if !ok { break; }
        assert(job.score == job.id * 0.5);
        count += 1;
        sum += job.id;
    }
    return count, sum;
}

async fn packet_producer(ch: channel::Channel<Packet>) -> i64 {
    let ok1 = await channel::send_async(ch, Packet { tag: 10, bytes: "alpha" });
    let ok2 = await channel::send_async(ch, Packet { tag: 20, bytes: "beta-longer" });
    let ok3 = await channel::send_async(ch, Packet { tag: 30, bytes: "" });
    channel::close(ch);
    return if ok1 && ok2 && ok3 { 3 } else { -1 };
}

async fn packet_consumer(ch: channel::Channel<Packet>) -> i64 {
    var seen: i64 = 0;
    loop {
        let r: task<channel::Recv<Packet>..> = channel::recv_any_async(ch);
        match await r {
            Value v => {
                if seen == 0 {
                    assert(v.item.tag == 10 && v.item.bytes == "alpha");
                } else if seen == 1 {
                    assert(v.item.tag == 20 && v.item.bytes == "beta-longer");
                } else if seen == 2 {
                    assert(v.item.tag == 30 && v.item.bytes.len == 0);
                } else {
                    return -1;
                }
                seen += 1;
            },
            Empty => { return -2; },
            Closed => { break; },
        }
    }
    return seen;
}

async fn delayed_release(ch: channel::ByteChannel, delay: i64) -> i32 {
    let _ = await delay_ms(delay);
    channel::release(ch);
    return 1;
}

async fn delayed_recv_one(ch: channel::ByteChannel, delay: i64) -> u8[>..], bool {
    let _ = await delay_ms(delay);
    return await channel::recv_async(ch);
}

fn main() {
    // 1. ByteChannel non-blocking limits, zero-length chunks, and oversized rejection.
    let bc = channel::open_bytes(2, 8);
    assert(channel::capacity(bc) == 2);
    assert(channel::len(bc) == 0);
    assert(!channel::is_closed(bc));
    let s1 = channel::try_send(bc, "aa");
    let s2 = channel::try_send(bc, "");
    let s_full = channel::try_send(bc, "cc");
    let s_big = channel::try_send(bc, "123456789");
    var out1: u8[>..] = [];
    var out2: u8[>..] = [];
    var out3: u8[>..] = [];
    let r1 = channel::try_recv(bc, out1);
    let r2 = channel::try_recv(bc, out2);
    let r_empty = channel::try_recv(bc, out3);
    print("byte_basic ", s1, " ", s2, " ", s_full, " ", s_big, " ",
          r1, " ", out1 == "aa", " ", r2, " ", out2.len == 0, " ", r_empty);

    // 2. Linear handle discard & unstarted send_async().cancel().
    let w_disc = channel::chan_wait_open(bc.id, 2);
    channel::chan_wait_discard(w_disc);
    let s_disc = channel::chan_send_open(bc.id, "never");
    channel::chan_send_discard(s_disc);
    let unstarted = channel::send_async(bc, "also-never");
    unstarted.cancel();
    assert(channel::len(bc) == 0);
    channel::release(bc);

    // Alternate short and long chunks across ring wrap. A pending send owns
    // the bytes it was given even if the caller overwrites its buffer.
    let varied = channel::open_bytes(3, 1024);
    var sizes: i64[7] = [0, 15, 16, 17, 3, 513, 2];
    for size in sizes {
        var bytes: u8[>..] = [];
        bytes.resize(size, 90);
        let pending = channel::send_async(varied, bytes[..]);
        if size > 0 { bytes[0] = 7; }
        assert(pending.join());
        assert(channel::try_send(varied, "marker") == 1);
        let received, got = channel::recv_async(varied).join();
        assert(got && received.len == size);
        for byte in received { assert(byte == 90); }
        var marker: u8[>..] = [];
        assert(channel::try_recv(varied, marker) == 1 && marker == "marker");
    }
    channel::release(varied);

    // 3. Backpressure FIFO streaming across capacity=2 ByteChannel.
    let stream_ch = channel::open_bytes(2, 64);
    var produced: i64 = 0;
    var consumed: i64 = 0;
    task_scope(byte_producer(stream_ch, 20), byte_consumer(stream_ch)) { scope =>
        produced = scope.join(0);
        consumed = scope.join(1);
    }
    print("backpressure ", produced, " ", consumed, " ", channel::is_closed(stream_ch));
    channel::release(stream_ch);

    // 4. Instant cancellation of blocked send_async preserves buffered items intact.
    let sc_ch = channel::open_bytes(2, 64);
    assert(channel::try_send(sc_ch, "KEEP0") == 1);
    assert(channel::try_send(sc_ch, "KEEP1") == 1);
    let t0 = clock_ns();
    task_scope(channel::send_async(sc_ch, "DROPPED"), delay_ms(20)) { scope =>
        let _ = scope.join(1);
        scope.cancel(0);
    }
    let send_cancel_ms = (clock_ns() - t0) / 1000000;
    let k0, ok_k0 = channel::recv_async(sc_ch).join();
    let k1, ok_k1 = channel::recv_async(sc_ch).join();
    print("cancel_send ", send_cancel_ms < 2000, " ", ok_k0 && k0 == "KEEP0", " ",
          ok_k1 && k1 == "KEEP1", " ", channel::len(sc_ch));

    // 5. Instant cancellation of blocked recv_async keeps channel healthy.
    let t1 = clock_ns();
    task_scope(channel::recv_async(sc_ch), delay_ms(20)) { scope =>
        let _ = scope.join(1);
        scope.cancel(0);
    }
    let recv_cancel_ms = (clock_ns() - t1) / 1000000;
    assert(channel::send_async(sc_ch, "AFTER_RECV_CANCEL").join());
    let after_msg, ok_after = channel::recv_async(sc_ch).join();
    print("cancel_recv ", recv_cancel_ms < 2000, " ", ok_after && after_msg == "AFTER_RECV_CANCEL");

    // 6. Multiple blocked senders: cancelling S1 still lets S2 wake and deliver.
    assert(channel::try_send(sc_ch, "SLOT0") == 1);
    assert(channel::try_send(sc_ch, "SLOT1") == 1);
    var s2_ok = false;
    var drained0: u8[>..] = [];
    var drained0_ok = false;
    task_scope(
        channel::send_async(sc_ch, "CANCEL_ME"),
        channel::send_async(sc_ch, "SURVIVOR"),
        delayed_recv_one(sc_ch, 15),
    ) { scope =>
        assert(scope.step());
        assert(scope.step());
        scope.cancel(0);
        let d0, dok = scope.join(2);
        drained0 = copy(d0);
        drained0_ok = dok;
        s2_ok = scope.join(1);
    }
    let rem1, ok_r1 = channel::recv_async(sc_ch).join();
    let rem2, ok_r2 = channel::recv_async(sc_ch).join();
    print("cascade ", drained0_ok && drained0 == "SLOT0", " ", s2_ok, " ",
          ok_r1 && rem1 == "SLOT1", " ", ok_r2 && rem2 == "SURVIVOR");
    channel::release(sc_ch);

    // 7. Generic Channel<Job> with MPMC & polymorphic task<i64> producers.
    let job_ch = channel::open<Job>(2);
    var expected_sum: i64 = 0;
    var c1_cnt: i64 = 0;
    var c1_sum: i64 = 0;
    var c2_cnt: i64 = 0;
    var c2_sum: i64 = 0;
    task_scope(
        pick_producer(false, job_ch, 10),
        pick_producer(true, job_ch, 10),
        job_consumer(job_ch),
        job_consumer(job_ch),
    ) { scope =>
        let s0 = scope.join(0);
        let s1 = scope.join(1);
        expected_sum = s0 + s1;
        channel::close(job_ch);
        let a, b = scope.join(2);
        c1_cnt = a;
        c1_sum = b;
        let c, d = scope.join(3);
        c2_cnt = c;
        c2_sum = d;
    }
    print("mpmc_jobs ", c1_cnt + c2_cnt, " ", c1_sum + c2_sum == expected_sum, " ", expected_sum);
    channel::release(job_ch);

    // 8. Generic Channel<Packet> (variable-size struct) & Channel<Msg..> (variable-size enum).
    let pkt_ch = channel::open<Packet>(1);
    var pkt_sent: i64 = 0;
    var pkt_seen: i64 = 0;
    task_scope(packet_producer(pkt_ch), packet_consumer(pkt_ch)) { scope =>
        pkt_sent = scope.join(0);
        pkt_seen = scope.join(1);
    }
    channel::release(pkt_ch);

    let msg_ch = channel::open<Msg..>(2);
    assert(channel::try_send(msg_ch, Msg.Ping { seq: 7 }) == 1);
    assert(channel::try_send(msg_ch, Msg.Text { body: "hello-enum" }) == 1);
    channel::close(msg_ch);
    var m_ok = true;
    match channel::try_recv_any(msg_ch) {
        Value v => {
            match v.item {
                Ping p => { if p.seq != 7 { m_ok = false; } },
                Text _ => { m_ok = false; },
            }
        },
        _ => { m_ok = false; },
    }
    match channel::recv_any_async(msg_ch).join() {
        Value v => {
            match v.item {
                Text t => { if t.body != "hello-enum" { m_ok = false; } },
                Ping _ => { m_ok = false; },
            }
        },
        _ => { m_ok = false; },
    }
    match channel::recv_any_async(msg_ch).join() {
        Closed => {},
        _ => { m_ok = false; },
    }
    channel::release(msg_ch);
    print("var_types ", pkt_sent, " ", pkt_seen, " ", m_ok);

    // 9. release() with an actively blocked waiter wakes it cleanly with false & stale ID is safe.
    let rel_ch = channel::open_bytes(1, 32);
    var rel_recv_ok = true;
    task_scope(channel::recv_async(rel_ch), delayed_release(rel_ch, 15)) { scope =>
        let _ = scope.join(1);
        let _, ok = scope.join(0);
        rel_recv_ok = ok;
    }
    var stale_out: u8[>..] = [];
    let stale_send = channel::try_send(rel_ch, "x");
    let stale_recv = channel::try_recv(rel_ch, stale_out);
    print("release_live ", !rel_recv_ok, " ", stale_send, " ", stale_recv, " ", channel::is_closed(rel_ch));
}
"""


CHANNEL_EXPECTED = [
    "byte_basic 1 1 0 -1 1 true 1 true 0",
    "backpressure 20 20 true",
    "cancel_send true true true 0",
    "cancel_recv true true",
    "cascade true true true true",
    "mpmc_jobs 20 true 190",
    "var_types 3 3 true",
    "release_live true -1 -1 true",
]


def threaded_channel_program():
    return r"""import channel;

thread_fn threaded_producer(ch_id: u64, start: i64, count: i64) {
    let ch = channel::Channel<i64> { id: ch_id };
    for i in 0..count {
        let ok = channel::send_async(ch, start + i).join();
        assert(ok);
    }
}

fn main() {
    // Two OS-thread producers pushing 100 items each into a capacity=3 channel
    // while the main thread consumes via async recv_async().join().
    let ch = channel::open<i64>(3);
    let h1 = thread_spawn(threaded_producer, ch.id, 1, 100);
    let h2 = thread_spawn(threaded_producer, ch.id, 101, 100);
    var count: i64 = 0;
    var sum: i64 = 0;
    while count < 200 {
        let v, ok = channel::recv_async(ch).join();
        assert(ok);
        count += 1;
        sum += v;
    }
    thread_wait(h1);
    thread_wait(h2);
    channel::close(ch);
    let _, eof_ok = channel::recv_async(ch).join();
    channel::release(ch);
    print("cross_thread ", count, " ", sum, " ", !eof_ok);
}
"""


THREADED_EXPECTED = ["cross_thread 200 20100 true"]


def run(argv, cwd):
    return subprocess.run([str(a) for a in argv], cwd=cwd, stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, errors="replace", timeout=120)


def check_channel_async(exe, cc, base, jit=True):
    """Raises RuntimeError on a failure."""
    base = Path(base).resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="channel-async-", dir=base) as tmp:
        root = Path(tmp)
        source = root / "channel_e2e.k"
        tc.write_text(source, channel_program())

        def verify(label, argv, expected):
            r = run(argv, root)
            lines = [line.strip() for line in r.stdout.splitlines() if line.strip()]
            if r.returncode != 0 or lines != expected:
                raise RuntimeError(
                    f"{label}: exit {r.returncode}, got {lines!r}, "
                    f"wanted {expected!r}\nstdout:\n{r.stdout}\nstderr:\n{r.stderr}"
                )

        if jit:
            verify("channel_e2e (k run)", [exe, "run", source], CHANNEL_EXPECTED)
        if cc:
            app = root / ("channel_e2e" + tc.EXE_SUFFIX)
            r = run([exe, "build", "-o", app, source], root)
            if r.returncode != 0:
                raise RuntimeError(f"channel_e2e k build:\n{r.stdout}{r.stderr}")
            verify("channel_e2e (built)", [app], CHANNEL_EXPECTED)

            app_st = root / ("channel_e2e_standalone" + tc.EXE_SUFFIX)
            r = run([exe, "build", "--standalone", "-o", app_st, source], root)
            if r.returncode != 0:
                raise RuntimeError(f"channel_e2e k build --standalone:\n{r.stdout}{r.stderr}")
            verify("channel_e2e (standalone)", [app_st], CHANNEL_EXPECTED)

            mt_src = root / "channel_mt.k"
            tc.write_text(mt_src, threaded_channel_program())
            mt_app = root / ("channel_mt" + tc.EXE_SUFFIX)
            r = run([exe, "build", "-o", mt_app, mt_src], root)
            if r.returncode != 0:
                raise RuntimeError(f"channel_mt k build:\n{r.stdout}{r.stderr}")
            verify("channel_mt (built)", [mt_app], THREADED_EXPECTED)

            mt_st = root / ("channel_mt_standalone" + tc.EXE_SUFFIX)
            r = run([exe, "build", "--standalone", "-o", mt_st, mt_src], root)
            if r.returncode != 0:
                raise RuntimeError(f"channel_mt k build --standalone:\n{r.stdout}{r.stderr}")
            verify("channel_mt (standalone)", [mt_st], THREADED_EXPECTED)

        # Also verify 32-bit WASI C emission succeeds cleanly.
        wasi_c = root / "channel_e2e_wasi.c"
        r = run([exe, "--target", "wasm32-wasip1", "-o", wasi_c, source], root)
        if r.returncode != 0:
            raise RuntimeError(f"channel_e2e --target wasm32-wasip1:\n{r.stdout}{r.stderr}")


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    exe = Path(sys.argv[1]).resolve()
    check_channel_async(exe, True, Path("build/gen/manual"), jit=True)
    print("channel_async ok")
