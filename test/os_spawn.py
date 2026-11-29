"""stdlib/os.k child process spawning: exit status, stdout/stderr redirection,
quoted/special arguments, const-literal argv (no mutation), malformed argv
rejection, timeout termination, and handle lifecycle across JIT and native."""
import subprocess
import sys
import tempfile
from pathlib import Path

import toolchain as tc


def program():
    return r"""import os;
import std;

fn push_arg(out: u8[>..]&, s: const u8[:]) {
    out.append(s);
    out.push(0);
}

fn build_py_argv(py: const u8[:], code: const u8[:], extra: const u8[:]) -> u8[>..] {
    var argv: u8[>..] = [];
    push_arg(argv, py);
    push_arg(argv, "-c");
    push_arg(argv, code);
    if extra.len > 0 {
        push_arg(argv, extra);
        push_arg(argv, "");
        push_arg(argv, "tail");
    }
    argv.push(0);
    return argv;
}

fn run_case(py: const u8[:], code: const u8[:], extra: const u8[:],
            out_path: const u8[:], err_path: const u8[:], timeout_ms: i64) -> i32 {
    let argv = build_py_argv(py, code, extra);
    let id = spawn(argv[..], out_path, err_path, timeout_ms);
    if id < 0 { return -99; }
    let st1 = wait(id as u64);
    let st2 = wait(id as u64);
    if st1 != st2 { abort("repeated wait disagreed"); }
    child_close(id as u64);
    child_close(id as u64);
    if wait(id as u64) != -1 { abort("closed child id stayed valid"); }
    return st1;
}

async fn async_pipeline(py: const u8[:], out_file: const u8[:]) -> i32 {
    let _ = await delay_ms(15);
    let argv = build_py_argv(py, "import sys; sys.stdout.write('ASYNC_OK'); sys.exit(9)", "");
    return await spawn_async(argv[..], out_file, "", 15000);
}

fn main() {
    let a = args();
    let py = a[1];
    let out_file = a[2];
    let err_file = a[3];
    let marker_file = a[4];

    // Malformed / empty / missing-NUL argv and missing executable (const literals).
    print("bad ", spawn("", "", "", 0), " ", spawn("\0", "", "", 0), " ",
          spawn("no_nul", "", "", 0), " ",
          spawn("k_missing_executable_for_test_991827\0\0", "", "", 0));

    // Zero exit and non-zero exit.
    let s0 = run_case(py, "import sys; sys.exit(0)", "", "", "", 0);
    let s7 = run_case(py, "import sys; sys.exit(7)", "", "", "", 0);
    print("exit ", s0, " ", s7);

    // Redirection + spaces, quotes, backslashes and empty middle argument.
    let special = "hello \"world\" \\path\\";
    let script = "import sys; sys.stdout.write('|'.join(sys.argv[1:])); sys.stderr.write('ERR_OK')";
    let sr = run_case(py, script, special, out_file, err_file, 15000);
    var obuf: u8[>..] = [];
    var ebuf: u8[>..] = [];
    let ok_o = read_file(out_file, obuf);
    let ok_e = read_file(err_file, ebuf);
    print("redir ", sr, " ", ok_o, " ", obuf == "hello \"world\" \\path\\||tail", " ",
          ok_e, " ", ebuf == "ERR_OK");

    // Timeout kills a sleeping child promptly with signal-style status (> 128).
    let st = run_case(py, "import time; time.sleep(30)", "", "", "", 150);
    print("timeout ", st > 128);

    // Cancellable async timers (0ms fast path, real condvar wait, instant cancel, discard).
    let t_disc = timer_open(5000);
    timer_discard(t_disc);
    let z = delay_ms(0).join();
    let t0 = clock_ns();
    var r_timer: i32 = -1;
    task_scope(delay_ms(30), delay_ms(5000)) { scope =>
        r_timer = scope.join(0);
        scope.cancel(1);
    }
    let dt_timer_ms = (clock_ns() - t0) / 1000000;
    print("async_timer ", z, " ", r_timer, " ", dt_timer_ms >= 20 && dt_timer_ms < 1500);

    // Cancellable async subprocess: completion + redirection, missing exe, cancel-before-start, race cancel.
    let a_out = async_pipeline(py, out_file).join();
    var abuf: u8[>..] = [];
    let ok_a = read_file(out_file, abuf);
    let a_miss = spawn_async("k_missing_executable_for_test_991827\0\0", "", "", 0).join();
    print("async_spawn ", a_out, " ", ok_a, " ", abuf == "ASYNC_OK", " ", a_miss);

    // Cancel before first poll must never spawn the child.
    let marker_argv = build_py_argv(py, "print('NO')", "");
    let st_disc = spawn_task_open(marker_argv[..], marker_file, "", 0);
    spawn_task_discard(st_disc);
    task_scope(spawn_async(marker_argv[..], marker_file, "", 0)) { scope =>
        scope.cancel(0);
    }
    print("async_unstarted ", !file_exists(marker_file));

    // Race a 40ms timer against a 30s sleeping child: cancellation must kill & reap promptly.
    let sleep_argv = build_py_argv(py, "import time; time.sleep(30)", "");
    let t1 = clock_ns();
    task_scope(delay_ms(40), spawn_async(sleep_argv[..], "", "", 0)) { scope =>
        let _ = scope.join(0);
        scope.cancel(1);
    }
    let dt_race_ms = (clock_ns() - t1) / 1000000;
    print("async_race ", dt_race_ms >= 25 && dt_race_ms < 2000);
}
"""


EXPECTED = [
    "bad -1 -1 -1 -1",
    "exit 0 7",
    "redir 0 true true true true",
    "timeout true",
    "async_timer 0 0 true",
    "async_spawn 9 true true -1",
    "async_unstarted true",
    "async_race true",
]


def run(argv, cwd):
    return subprocess.run([str(a) for a in argv], cwd=cwd, stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, errors="replace", timeout=120)


def check_os_spawn(exe, cc, base, jit=True):
    """Raises RuntimeError on a failure."""
    base = Path(base).resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="os-spawn-", dir=base) as tmp:
        root = Path(tmp)
        source = root / "spawn_test.k"
        tc.write_text(source, program())
        out_file = root / "child.out"
        err_file = root / "child.err"
        marker_file = root / "never.out"

        def verify(label, argv):
            out_file.unlink(missing_ok=True)
            err_file.unlink(missing_ok=True)
            marker_file.unlink(missing_ok=True)
            r = run(argv, root)
            lines = [line.strip() for line in r.stdout.splitlines() if line.strip()]
            if r.returncode != 0 or lines != EXPECTED:
                raise RuntimeError(f"{label}: exit {r.returncode}, got {lines!r}, "
                                   f"wanted {EXPECTED!r}\nstdout:\n{r.stdout}\nstderr:\n{r.stderr}")

        if jit:
            verify("k run", [exe, "run", source, "--", sys.executable, out_file, err_file, marker_file])
        if cc:
            app = root / ("spawn_test" + tc.EXE_SUFFIX)
            r = run([exe, "build", "-o", app, source], root)
            if r.returncode != 0:
                raise RuntimeError(f"k build:\n{r.stdout}{r.stderr}")
            verify("built", [app, sys.executable, out_file, err_file, marker_file])
            # Also exercise standalone build (compiles runtime_tasks.h + runtime_os.h together,
            # verifying compile-time k_foreign_task_ready ABI parity checks).
            app_st = root / ("spawn_standalone" + tc.EXE_SUFFIX)
            r = run([exe, "build", "--standalone", "-o", app_st, source], root)
            if r.returncode != 0:
                raise RuntimeError(f"k build --standalone:\n{r.stdout}{r.stderr}")
            verify("standalone", [app_st, sys.executable, out_file, err_file, marker_file])


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
    exe = Path(sys.argv[1]).resolve()
    check_os_spawn(exe, True, Path("build/gen/manual"), jit=True)
    print("os_spawn ok")
