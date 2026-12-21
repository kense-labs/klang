"""Cancellable async file I/O (stdlib/os.k) and async TCP sockets (stdlib/net.k):
roundtrip, empty/missing files, atomic writes without temp leaks, cancel-before-start,
multi-chunk loopback TCP exchange inside task_scope, timeouts, backpressure, and
cancellation of accept_async, read_async, and write_async across JIT, native, and --standalone."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import toolchain as tc


def file_program():
    return r"""import os;
import std;

async fn concurrent_write(path: const u8[:], data: const u8[:]) -> bool {
    return await write_file_async(path, data);
}

async fn concurrent_read_matches(path: const u8[:], expected: const u8[:]) -> bool {
    var buf: u8[>..] = [];
    if !await read_file_async(path, buf) { return false; }
    return buf == expected;
}

fn main() {
    let a = args();
    let dir = a[1];

    var empty_path: u8[>..] = [];
    empty_path.append(dir); empty_path.append("/empty.bin");
    var small_path: u8[>..] = [];
    small_path.append(dir); small_path.append("/small.txt");
    var large_path: u8[>..] = [];
    large_path.append(dir); large_path.append("/large.bin");
    var atomic_path: u8[>..] = [];
    atomic_path.append(dir); atomic_path.append("/atomic.txt");
    var missing_path: u8[>..] = [];
    missing_path.append(dir); missing_path.append("/does_not_exist.txt");
    var never1: u8[>..] = [];
    never1.append(dir); never1.append("/never1.txt");
    var never2: u8[>..] = [];
    never2.append(dir); never2.append("/never2.txt");
    var conc_path: u8[>..] = [];
    conc_path.append(dir); conc_path.append("/concurrent.txt");

    // Linear handle discard without ever polling.
    let r_disc = file_read_task_open(missing_path[..]);
    file_read_task_discard(r_disc);
    let w_disc = file_write_task_open(never1[..], "NO", false);
    file_write_task_discard(w_disc);
    let wa_disc = file_write_task_open(never2[..], "NO", true);
    file_write_task_discard(wa_disc);

    // Empty file roundtrip (0-byte existing file must return true).
    let ok_ew = write_file_async(empty_path[..], "").join();
    var empty_out: u8[>..] = [];
    let ok_er = read_file_async(empty_path[..], empty_out).join();
    print("empty ", ok_ew, " ", ok_er, " ", empty_out.len);

    // Normal UTF-8 file roundtrip + missing file leaves out untouched.
    let ok_sw = write_file_async(small_path[..], "hello async file\n").join();
    var small_out: u8[>..] = [];
    let ok_sr = read_file_async(small_path[..], small_out).join();
    let ok_miss = read_file_async(missing_path[..], small_out).join();
    print("small ", ok_sw, " ", ok_sr, " ", small_out == "hello async file\n", " ", !ok_miss);

    // Multi-chunk (> 3 * 64 KiB) binary file roundtrip.
    var payload: u8[>..] = [];
    for i in 0..200000 {
        payload.push(((i * 31 + 7) & 255) as u8);
    }
    let ok_lw = write_file_async(large_path[..], payload[..]).join();
    var large_out: u8[>..] = [];
    let ok_lr = read_file_async(large_path[..], large_out).join();
    var match_large = large_out.len == payload.len;
    if match_large {
        for i in 0..payload.len {
            if large_out[i] != payload[i] {
                match_large = false;
                break;
            }
        }
    }
    print("large ", ok_lw, " ", ok_lr, " ", large_out.len, " ", match_large);

    // Atomic async write replaces existing content cleanly.
    let ok_a1 = write_file_atomic_async(atomic_path[..], "old-version").join();
    let ok_a2 = write_file_atomic_async(atomic_path[..], "new-atomic-version").join();
    var atomic_out: u8[>..] = [];
    let ok_ar = read_file_async(atomic_path[..], atomic_out).join();
    print("atomic ", ok_a1, " ", ok_a2, " ", ok_ar, " ", atomic_out == "new-atomic-version");

    // Cancel before first poll must never create files.
    task_scope(write_file_async(never1[..], "NO"), write_file_atomic_async(never2[..], "NO")) { scope =>
        scope.cancel(0);
        scope.cancel(1);
    }
    print("unstarted ", !file_exists(never1[..]), " ", !file_exists(never2[..]));

    // Concurrent file read, direct read_file_async into caller buffer, write, and timer inside one task_scope.
    var conc_read_out: u8[>..] = [];
    var c_w = false;
    var c_r1 = false;
    var c_r2 = false;
    var c_t: i32 = -1;
    task_scope(
        concurrent_write(conc_path[..], "concurrent-payload"),
        read_file_async(small_path[..], conc_read_out),
        concurrent_read_matches(small_path[..], "hello async file\n"),
        delay_ms(15),
    ) { scope =>
        c_w = scope.join(0);
        c_r1 = scope.join(1);
        c_r2 = scope.join(2);
        c_t = scope.join(3);
    }
    var conc_verify: u8[>..] = [];
    let ok_cv = read_file_async(conc_path[..], conc_verify).join();
    print("concurrent ", c_w, " ", c_r1 && c_r2, " ", c_t, " ",
          conc_read_out == "hello async file\n", " ",
          ok_cv && conc_verify == "concurrent-payload");
}
"""


FILE_EXPECTED = [
    "empty true true 0",
    "small true true true true",
    "large true true 200000 true",
    "atomic true true true true",
    "unstarted true true",
    "concurrent true true 0 true true",
]


def net_program():
    return r"""import net;
import os;
import std;

async fn server_exchange(listener: i64, expected_len: i64) -> i64 {
    let conn = await net::accept_async(listener, 5000);
    if conn <= 0 { return -10; }
    defer { net::close(conn); }
    var received: u8[>..] = [];
    while true {
        let n = await net::read_async(conn, received, 32768, 5000);
        if n == 0 { break; }
        if n < 0 { return -20; }
    }
    if received.len != expected_len { return -30; }
    var bad = false;
    for i in 0..expected_len {
        if received[i] != (((i * 17 + 3) & 255) as u8) {
            bad = true;
            break;
        }
    }
    if bad { return -40; }
    let w = await net::write_async(conn, "ECHO_OK", 5000);
    if w != 7 { return -50; }
    let _ = net::shutdown_write(conn);
    return received.len;
}

async fn client_exchange(port: i32, payload: const u8[:]) -> i64 {
    let conn = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if conn <= 0 { return -11; }
    defer { net::close(conn); }
    let wrote = await net::write_async(conn, payload, 5000);
    if wrote != payload.len { return -21; }
    let _ = net::shutdown_write(conn);
    var reply: u8[>..] = [];
    while true {
        let n = await net::read_async(conn, reply, 1024, 5000);
        if n == 0 { break; }
        if n < 0 { return -31; }
    }
    if reply != "ECHO_OK" { return -41; }
    return wrote;
}

fn main() {
    let listener = net::listen_tcp("127.0.0.1", 0);
    if listener <= 0 { abort("listen_tcp failed"); }
    defer { net::close(listener); }
    let port = net::local_port(listener);
    if port <= 0 { abort("local_port failed"); }

    // Linear task handle discards without polling.
    let ad = net::accept_task_open(listener, 5000);
    net::accept_task_discard(ad);
    let cd = net::connect_tcp_task_open("127.0.0.1", port, 5000);
    net::connect_tcp_task_discard(cd);
    let pd = net::poll_task_open(listener, 1, 5000);
    net::poll_task_discard(pd);

    // Cancel-before-start on accept_async and connect_tcp_async.
    task_scope(net::accept_async(listener, 5000), net::connect_tcp_async("127.0.0.1", port, 5000)) { scope =>
        scope.cancel(0);
        scope.cancel(1);
    }
    print("unstarted true");

    // Cooperative large (262144-byte) single-process loopback exchange via task_scope.
    var payload: u8[>..] = [];
    for i in 0..262144 {
        payload.push(((i * 17 + 3) & 255) as u8);
    }
    var srv_res: i64 = 0;
    var cli_res: i64 = 0;
    task_scope(server_exchange(listener, payload.len), client_exchange(port, payload[..])) { scope =>
        srv_res = scope.join(0);
        cli_res = scope.join(1);
    }
    print("exchange ", srv_res, " ", cli_res);

    // Accept timeout returns 0 promptly.
    let to_acc = net::accept_async(listener, 25).join();
    print("accept_timeout ", to_acc);

    // Instant cancellation of pending accept_async raced against 30ms timer.
    let t0 = clock_ns();
    task_scope(delay_ms(30), net::accept_async(listener, 30000)) { scope =>
        let _ = scope.join(0);
        scope.cancel(1);
    }
    let dt_acc_ms = (clock_ns() - t0) / 1000000;
    print("accept_cancel ", dt_acc_ms >= 20 && dt_acc_ms < 1500);

    if net::nonblocking_io(listener) {
        let retired = net::listen_tcp("127.0.0.1", 0);
        assert(retired > 0);
        task_scope(net::accept_async(retired, -1)) { scope =>
            scope.step();
            net::close(retired);
            assert(scope.join(0) == -1);
        }
        let replacement = net::listen_tcp("127.0.0.1", 0);
        assert(replacement > 0 && retired != replacement);
        net::close(retired);
        assert(net::local_port(replacement) > 0);
        net::close(replacement);
    }

    // Listener must still accept cleanly after cancelled accept_async.
    var srv: i64 = -1;
    var cli: i64 = -1;
    task_scope(net::accept_async(listener, 5000), net::connect_tcp_async("127.0.0.1", port, 5000)) { scope =>
        srv = scope.join(0);
        cli = scope.join(1);
    }
    if srv <= 0 || cli <= 0 { abort("reconnect after accept cancel failed"); }
    defer {
        net::close(srv);
        net::close(cli);
    }

    // Read timeout returns -2 on an idle connection.
    var idle_buf: u8[>..] = [];
    let to_rd = net::read_async(srv, idle_buf, 64, 25).join();
    print("read_timeout ", to_rd, " ", idle_buf.len);

    // Instant cancellation of pending read_async raced against 30ms timer.
    let t1 = clock_ns();
    task_scope(delay_ms(30), net::read_async(srv, idle_buf, 1024, 30000)) { scope =>
        let _ = scope.join(0);
        scope.cancel(1);
    }
    let dt_rd_ms = (clock_ns() - t1) / 1000000;
    print("read_cancel ", dt_rd_ms >= 20 && dt_rd_ms < 1500, " ", idle_buf.len);

    // Connection must stay healthy after cancelled read_async.
    var after_buf: u8[>..] = [];
    var wrote_after: i64 = 0;
    var read_after: i64 = 0;
    task_scope(net::write_async(cli, "AFTER_CANCEL", 5000), net::read_async(srv, after_buf, 64, 5000)) { scope =>
        wrote_after = scope.join(0);
        read_after = scope.join(1);
    }
    print("after_cancel ", wrote_after, " ", read_after, " ", after_buf == "AFTER_CANCEL");

    // Async connection handles still support the synchronous APIs and socket timeouts.
    assert(net::set_timeout(srv, 25, -1));
    var sync_buf: u8[>..] = [];
    let sync_start = clock_ns();
    let sync_idle = net::read(srv, sync_buf, 8);
    let sync_wait_ms = (clock_ns() - sync_start) / 1000000;
    assert(net::set_timeout(srv, 5000, -1));
    let sync_written = net::write(cli, "SYNC");
    let sync_read = net::read(srv, sync_buf, 8);
    print("sync_on_async_handle ", sync_idle < 0 && sync_wait_ms >= 10 && sync_wait_ms < 1500,
          " ", sync_written == 4 && sync_read == 4 && sync_buf == "SYNC");

    // The receiver stops reading. Filling the send buffer must return would-block
    // even though there is no other task that can drain this connection.
    var filled: i64 = 0;
    var blocked = false;
    while filled < 67108864 {
        let n = net::write_some(cli, payload[..]);
        assert(n >= 0);
        if n == 0 { blocked = true; break; }
        filled += n;
    }
    print("write_backpressure ", blocked && filled > 0);

    var burst: u8[>..] = [];
    burst.resize(4194304, 41);
    let tw = clock_ns();
    let write_timeout = net::write_async(cli, burst[..], 40).join();
    let dt_wr_ms = (clock_ns() - tw) / 1000000;
    print("write_timeout ", (write_timeout == -2 || (write_timeout > 0 && write_timeout < burst.len)),
          " ", dt_wr_ms >= 20 && dt_wr_ms < 1500);

    let tc = clock_ns();
    task_scope(delay_ms(30), net::write_async(cli, burst[..], 30000)) { scope =>
        let _ = scope.join(0);
        scope.cancel(1);
    }
    let dt_wc_ms = (clock_ns() - tc) / 1000000;
    print("write_cancel ", dt_wc_ms >= 20 && dt_wc_ms < 1500);
}
"""


NET_EXPECTED = [
    "unstarted true",
    "exchange 262144 262144",
    "accept_timeout 0",
    "accept_cancel true",
    "read_timeout -2 0",
    "read_cancel true 0",
    "after_cancel 12 12 true",
    "sync_on_async_handle true true",
    "write_backpressure true",
    "write_timeout true true",
    "write_cancel true",
]


def run(argv, cwd):
    return subprocess.run([str(a) for a in argv], cwd=cwd, stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, errors="replace", timeout=120)


def check_async_io(exe, cc, base, jit=True):
    """Raises RuntimeError on a failure."""
    base = Path(base).resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="async-io-", dir=base) as tmp:
        root = Path(tmp)

        def run_suite(name, code, expected, extra_args_fn):
            source = root / f"{name}.k"
            tc.write_text(source, code)

            def verify(label, argv, workdir):
                r = run(argv, root)
                lines = [line.strip() for line in r.stdout.splitlines() if line.strip()]
                if r.returncode != 0 or lines != expected:
                    raise RuntimeError(
                        f"{name} ({label}): exit {r.returncode}, got {lines!r}, "
                        f"wanted {expected!r}\nstdout:\n{r.stdout}\nstderr:\n{r.stderr}"
                    )
                if workdir is not None:
                    leftovers = list(workdir.glob("*.tmp"))
                    if leftovers:
                        raise RuntimeError(f"{name} ({label}): leftover temp files: {leftovers}")

            if jit:
                w = root / f"{name}_jit_dir"
                w.mkdir(exist_ok=True)
                args = extra_args_fn(w)
                verify("k run", [exe, "run", source, *(("--", *args) if args else ())], w)
            if cc:
                app = root / (f"{name}" + tc.EXE_SUFFIX)
                r = run([exe, "build", "-o", app, source], root)
                if r.returncode != 0:
                    raise RuntimeError(f"{name} k build:\n{r.stdout}{r.stderr}")
                w = root / f"{name}_built_dir"
                w.mkdir(exist_ok=True)
                verify("built", [app, *extra_args_fn(w)], w)

                app_st = root / (f"{name}_standalone" + tc.EXE_SUFFIX)
                r = run([exe, "build", "--standalone", "-o", app_st, source], root)
                if r.returncode != 0:
                    raise RuntimeError(f"{name} k build --standalone:\n{r.stdout}{r.stderr}")
                w = root / f"{name}_standalone_dir"
                w.mkdir(exist_ok=True)
                verify("standalone", [app_st, *extra_args_fn(w)], w)

        run_suite("async_file", file_program(), FILE_EXPECTED, lambda w: [w])
        run_suite("async_net", net_program(), NET_EXPECTED, lambda w: [])


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
    exe = Path(sys.argv[1]).resolve()
    check_async_io(exe, True, Path("build/gen/manual"), jit=True)
    print("async_io ok")
