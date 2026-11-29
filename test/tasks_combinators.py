"""Composable, non-blocking async task combinators (task_join, task_select<E>,
stdlib/tasks.k) integrated with stdlib/channel.k, stdlib/os.k, and stdlib/net.k:
nested non-blocking joins over capacity=1 channels (zero driving-thread
starvation), real deadlines via timeout/timeout_any/timeout_void/timeout_bytes
cancelling slow tasks and timers promptly, multi-channel select2/select3 loops,
and async TCP accept/exchange under tasks::timeout across JIT, native,
--standalone, and 32-bit WASI C emission."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import toolchain as tc


def combinators_program():
    return r"""import channel;
import os;
import std;
import tasks;

struct Packet {
    tag: i32,
    bytes: u8[],
}

async fn delayed_val(ms: i64, v: i64) -> i64 {
    let _ = await delay_ms(ms);
    return v;
}

async fn delayed_void(ms: i64) {
    let _ = await delay_ms(ms);
}

async fn delayed_bytes(ms: i64, text: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(text);
    let _ = await delay_ms(ms);
    return out;
}

async fn delayed_bytes_owned(ms: i64, tag: i64) -> u8[>..] {
    let _ = await delay_ms(ms);
    var out: u8[>..] = [];
    out.append("msg-");
    out.append(str(tag));
    return out;
}

async fn nested_producer(ch: channel::Channel<i64>) -> i64 {
    // Nested non-blocking task_join inside an async fn sharing a capacity=1 channel
    // with a sibling consumer in an outer task_join.
    let ok1, ok2 = await task_join(channel::send_async(ch, 10), channel::send_async(ch, 20));
    let _ = await delay_ms(5);
    let ok3 = await channel::send_async(ch, 30);
    channel::close(ch);
    return if ok1 && ok2 && ok3 { 3 } else { -1 };
}

async fn nested_consumer(ch: channel::Channel<i64>) -> i64 {
    var sum: i64 = 0;
    loop {
        let v, ok = await channel::recv_async(ch);
        if !ok { break; }
        sum += v;
    }
    return sum;
}

async fn num_sender(ch: channel::Channel<i64>) -> i64 {
    for i in 1..6 {
        let _ = await delay_ms(3);
        let ok = await channel::send_async(ch, i * 10);
        if !ok { return -1; }
    }
    channel::close(ch);
    return 5;
}

async fn pkt_sender(ch: channel::Channel<Packet>) -> i64 {
    let _ = await delay_ms(2);
    let ok1 = await channel::send_async(ch, Packet { tag: 1, bytes: "one" });
    let _ = await delay_ms(5);
    let ok2 = await channel::send_async(ch, Packet { tag: 2, bytes: "two" });
    channel::close(ch);
    return if ok1 && ok2 { 2 } else { -1 };
}

async fn mux_consumer(num_ch: channel::Channel<i64>, pkt_ch: channel::Channel<Packet>) -> i64, i64 {
    var num_sum: i64 = 0;
    var pkt_sum: i64 = 0;
    var num_open = true;
    var pkt_open = true;
    while num_open || pkt_open {
        if num_open && pkt_open {
            match await tasks::select2(channel::recv_any_async(num_ch), channel::recv_any_async(pkt_ch)) {
                First r => {
                    match r.value {
                        Value v => { num_sum += v.item; },
                        Empty => {},
                        Closed => { num_open = false; },
                    }
                },
                Second r => {
                    match r.value {
                        Value v => { pkt_sum += v.item.tag; },
                        Empty => {},
                        Closed => { pkt_open = false; },
                    }
                },
            }
        } else if num_open {
            match await channel::recv_any_async(num_ch) {
                Value v => { num_sum += v.item; },
                Empty => {},
                Closed => { num_open = false; },
            }
        } else {
            match await channel::recv_any_async(pkt_ch) {
                Value v => { pkt_sum += v.item.tag; },
                Empty => {},
                Closed => { pkt_open = false; },
            }
        }
    }
    return num_sum, pkt_sum;
}

fn main() {
    // 1. Real deadlines: fast task cancels 5000ms timer promptly; slow task times out in ~20ms.
    let t0 = clock_ns();
    let v_fast, ok_fast = tasks::timeout(delayed_val(5, 42), 5000).join();
    let fast_ms = (clock_ns() - t0) / 1000000;

    let t1 = clock_ns();
    let v_slow, ok_slow = tasks::timeout(delayed_val(5000, 99), 20).join();
    let slow_ms = (clock_ns() - t1) / 1000000;
    print("timeout ", v_fast, " ", ok_fast, " ", fast_ms < 2000, " ",
          v_slow, " ", ok_slow, " ", slow_ms < 2000);

    // 2. timeout_void & timeout_bytes.
    let tv_ok = tasks::timeout_void(delayed_void(5), 5000).join();
    let tv_to = tasks::timeout_void(delayed_void(5000), 20).join();
    let tb1, tb1_ok = tasks::timeout_bytes(delayed_bytes_owned(5, 7), 5000).join();
    let tb2, tb2_ok = tasks::timeout_bytes(delayed_bytes_owned(5000, 8), 20).join();
    print("timeout_misc ", tv_ok, " ", !tv_to, " ", tb1_ok && tb1 == "msg-7", " ", !tb2_ok && tb2.len == 0);

    // 3. timeout_any on an empty Channel<Packet> cancels recv cleanly without corrupting later items.
    let pkt_ch = channel::open<Packet>(2);
    var to_any_ok = false;
    match tasks::timeout_any(channel::recv_any_async(pkt_ch), 20).join() {
        TimedOut => { to_any_ok = true; },
        Done _ => {},
    }
    assert(channel::try_send(pkt_ch, Packet { tag: 55, bytes: "after" }) == 1);
    var after_ok = false;
    match tasks::timeout_any(channel::recv_any_async(pkt_ch), 5000).join() {
        Done d => {
            match d.value {
                Value v => { after_ok = v.item.tag == 55 && v.item.bytes == "after"; },
                _ => {},
            }
        },
        TimedOut => {},
    }
    channel::release(pkt_ch);
    print("timeout_chan ", to_any_ok, " ", after_ok);

    // 4. Nested non-blocking task_join inside async fn over a capacity=1 channel.
    let cap1 = channel::open<i64>(1);
    let sent, total = task_join(nested_producer(cap1), nested_consumer(cap1)).join();
    channel::release(cap1);
    print("nested_cap1 ", sent, " ", total);

    // 5. Multi-channel select2 multiplexing inside task_join with two concurrent producers.
    let nch = channel::open<i64>(2);
    let pch = channel::open<Packet>(1);
    let s_n, s_p, sum_n, sum_p = task_join(
        num_sender(nch),
        pkt_sender(pch),
        mux_consumer(nch, pch),
    ).join();
    channel::release(nch);
    channel::release(pch);
    print("mux_channels ", s_n, " ", s_p, " ", sum_n, " ", sum_p);

    // 6. select3 racing two slow tasks against a fast timer.
    let t2 = clock_ns();
    var s3_ok = false;
    match tasks::select3(delayed_val(5000, 1), delayed_val(5000, 2), delayed_val(10, 333)).join() {
        Third th => { s3_ok = th.value == 333; },
        _ => {},
    }
    let s3_ms = (clock_ns() - t2) / 1000000;
    print("select3 ", s3_ok, " ", s3_ms < 2000);
}
"""


COMBINATORS_EXPECTED = [
    "timeout 42 true true 0 false true",
    "timeout_misc true true true true",
    "timeout_chan true true",
    "nested_cap1 3 60",
    "mux_channels 5 2 150 3",
    "select3 true true",
]


def net_combinators_program():
    return r"""import net;
import os;
import std;
import tasks;

async fn server_echo_one(listener: i64) -> i64 {
    let conn = await net::accept_async(listener, 5000);
    if conn <= 0 { return -1; }
    defer { net::close(conn); }
    var buf: u8[>..] = [];
    let n = await net::read_async(conn, buf, 64, 5000);
    if n <= 0 { return -2; }
    let w = await net::write_async(conn, buf[..], 5000);
    let _ = net::shutdown_write(conn);
    return w;
}

async fn client_ping(port: i32) -> u8[>..] {
    var out: u8[>..] = [];
    let conn = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if conn <= 0 { return out; }
    defer { net::close(conn); }
    let _ = await net::write_async(conn, "PING_COMB", 5000);
    let _ = net::shutdown_write(conn);
    loop {
        let n = await net::read_async(conn, out, 64, 5000);
        if n <= 0 { break; }
    }
    return out;
}

fn main() {
    let listener = net::listen_tcp("127.0.0.1", 0);
    assert(listener > 0);
    defer { net::close(listener); }
    let port = net::local_port(listener);
    assert(port > 0);

    // Racing a 5000ms accept_async against a 20ms deadline via tasks::timeout cancels promptly
    // and leaves the listener healthy for a real loopback roundtrip via task_join!
    let t0 = clock_ns();
    let acc, acc_ok = tasks::timeout(net::accept_async(listener, 5000), 20).join();
    let elapsed_ms = (clock_ns() - t0) / 1000000;
    print("net_timeout ", acc, " ", !acc_ok, " ", elapsed_ms < 2000);

    let srv_bytes, cli_reply = task_join(server_echo_one(listener), client_ping(port)).join();
    print("net_join ", srv_bytes, " ", cli_reply == "PING_COMB");
}
"""


NET_COMBINATORS_EXPECTED = [
    "net_timeout 0 true true",
    "net_join 9 true",
]


def run(argv, cwd):
    return subprocess.run([str(a) for a in argv], cwd=cwd, stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, errors="replace", timeout=120)


def check_tasks_combinators(exe, cc, base, jit=True):
    """Raises RuntimeError on a failure."""
    base = Path(base).resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="tasks-comb-", dir=base) as tmp:
        root = Path(tmp)

        def run_suite(name, code, expected, check_wasi=False):
            source = root / f"{name}.k"
            tc.write_text(source, code)

            def verify(label, argv):
                r = run(argv, root)
                lines = [line.strip() for line in r.stdout.splitlines() if line.strip()]
                if r.returncode != 0 or lines != expected:
                    raise RuntimeError(
                        f"{name} ({label}): exit {r.returncode}, got {lines!r}, "
                        f"wanted {expected!r}\nstdout:\n{r.stdout}\nstderr:\n{r.stderr}"
                    )

            if jit:
                verify("k run", [exe, "run", source])
            if cc:
                app = root / (name + tc.EXE_SUFFIX)
                r = run([exe, "build", "-o", app, source], root)
                if r.returncode != 0:
                    raise RuntimeError(f"{name} k build:\n{r.stdout}{r.stderr}")
                verify("built", [app])

                app_st = root / (f"{name}_standalone" + tc.EXE_SUFFIX)
                r = run([exe, "build", "--standalone", "-o", app_st, source], root)
                if r.returncode != 0:
                    raise RuntimeError(f"{name} k build --standalone:\n{r.stdout}{r.stderr}")
                verify("standalone", [app_st])

            if check_wasi:
                wasi_c = root / f"{name}_wasi.c"
                r = run([exe, "--target", "wasm32-wasip1", "-o", wasi_c, source], root)
                if r.returncode != 0:
                    raise RuntimeError(f"{name} --target wasm32-wasip1:\n{r.stdout}{r.stderr}")

        run_suite("tasks_comb", combinators_program(), COMBINATORS_EXPECTED, check_wasi=True)
        if os.name != "nt":
            run_suite("tasks_net_comb", net_combinators_program(), NET_COMBINATORS_EXPECTED)


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    exe = Path(sys.argv[1]).resolve()
    check_tasks_combinators(exe, True, Path("build/gen/manual"), jit=True)
    print("tasks_combinators ok")
