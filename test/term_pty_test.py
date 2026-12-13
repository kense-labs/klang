"""End-to-end PTY & execution-mode test for stdlib/term.k and stdlib/time.k.

Verifies `k run` (TinyCC JIT), `k build` (AOT), and `k --standalone` + host CC:
- Real PTY nested enable_raw/disable_raw, raw_generation, raw_size, size, pixels
- SIGWINCH self-pipe immediate wakeup during read_raw
- SIGTERM async-signal-safe terminal & alt-screen restoration
- Multi-byte UTF-8 write / write_cursor
- time::local_date / time::local_datetime / time::utc_datetime
"""
import os
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

PROGRAM = r'''
import std;
import os;
import term;
import time;

fn main() {
    let av = args();
    let mode = if av.len > 1 { av[1] } else { "basic" };

    // Verify local_date / local_datetime / utc_datetime in every mode.
    let udt = time::utc_datetime();
    let ldt, lok = time::local_datetime();
    let ly, lm, ld, dok = time::local_date();
    assert(udt.year >= 2020 && lok && dok);
    assert(ly == ldt.year && lm == ldt.month && ld == ldt.day);

    if mode == "basic" {
        var plat: u8[>..] = [];
        assert(host_os(plat));
        let is_posix = plat[..] != "windows" && plat[..] != "wasi";
        assert(term::uses_vt_input() == is_posix);
        assert(term::disable_raw());
        // Multi-byte UTF-8 write (> 4096 bytes exercises Windows UTF-8 chunking too)
        var big: u8[>..] = [];
        for _ in 1100 { big.append("你好😀"); }
        assert(big.len > 4096);
        assert(term::write(big[..]));
        assert(term::write("\nBASIC_OK\n"));
        return;
    }

    if mode == "pty_lifecycle" {
        assert(term::uses_vt_input());
        assert(term::is_tty_io());
        let w, h, sok = term::size();
        let pw, ph, pok = term::pixels();
        assert(sok && w == 88 && h == 29);
        assert(pok && pw == 704 && ph == 464);

        let g0 = term::raw_generation();
        assert(term::enable_raw());
        assert(term::raw_generation() == g0 + 1);
        let rw1, rh1 = term::raw_size();
        assert(rw1 == 88 && rh1 == 29);

        // Nested enable_raw / disable_raw must reference-count cleanly.
        assert(term::enable_raw());
        assert(term::raw_generation() == g0 + 1);
        assert(term::disable_raw());
        assert(term::raw_generation() == g0 + 1);
        assert(term::disable_raw());
        assert(term::raw_generation() == g0 + 2);
        let rw2, rh2 = term::raw_size();
        assert(rw2 == -1 && rh2 == -1);

        // Re-enter raw mode for input + SIGWINCH wakeup test.
        assert(term::enable_raw());
        assert(term::write_cursor("READY\n", 0, 0));
        var buf: u8[64] = [0; 64];
        let n = term::read_raw(buf[..], 3000);
        assert(n == 4 && buf[0] == 'p' && buf[1] == 'i' && buf[2] == 'n' && buf[3] == 'g');

        // Timeout returns 0 cleanly.
        assert(term::read_raw(buf[..], 25) == 0);

        // Wait up to 5000ms for SIGWINCH; parent resizes PTY immediately.
        assert(term::write("WAIT_WINCH\n"));
        let t0 = clock_ns();
        let wn = term::read_raw(buf[..], 5000);
        let elapsed_ms = (clock_ns() - t0) / 1000000;
        assert(wn == 0 && elapsed_ms < 2000);
        let w2, h2, sok2 = term::size();
        assert(sok2 && w2 == 104 && h2 == 37);
        assert(term::disable_raw());
        assert(term::write("PTY_LIFECYCLE_OK\n"));
        return;
    }

    if mode == "pty_sigterm" {
        assert(term::is_tty_io());
        assert(term::enable_raw());
        term::set_alt_screen(true);
        assert(term::write("ARMED\n"));
        var buf: u8[32] = [0; 32];
        let _ = term::read_raw(buf[..], 5000);
        return;
    }
}
'''


def read_until(fd: int, needle: bytes, timeout: float = 5.0) -> bytes:
    buf = bytearray()
    deadline = time.monotonic() + timeout
    while needle not in buf:
        rem = deadline - time.monotonic()
        if rem <= 0:
            raise AssertionError(f"timed out waiting for {needle!r}; got {bytes(buf)!r}")
        r, _, _ = select.select([fd], [], [], rem)
        if not r:
            continue
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf.extend(chunk)
    return bytes(buf)


def drain_all(fd: int, timeout: float = 1.0) -> bytes:
    buf = bytearray()
    deadline = time.monotonic() + timeout
    while True:
        rem = deadline - time.monotonic()
        if rem <= 0:
            break
        r, _, _ = select.select([fd], [], [], min(rem, 0.1))
        if not r:
            break
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf.extend(chunk)
    return bytes(buf)


def run_pty_tests(cmd_prefix: list[str], env: dict[str, str]):
    import fcntl
    import pty
    import termios

    # 1. Full PTY lifecycle + SIGWINCH wakeup
    master, slave = pty.openpty()
    try:
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 29, 88, 704, 464))
        p = subprocess.Popen(
            [*cmd_prefix, "pty_lifecycle"],
            stdin=slave, stdout=slave, stderr=slave,
            env=env, close_fds=True,
        )
        out = read_until(master, b"READY", 10.0)
        os.write(master, b"ping")
        out += read_until(master, b"WAIT_WINCH", 10.0)
        fcntl.ioctl(master, termios.TIOCSWINSZ, struct.pack("HHHH", 37, 104, 832, 592))
        os.kill(p.pid, signal.SIGWINCH)
        out += read_until(master, b"PTY_LIFECYCLE_OK", 10.0)
        rc = p.wait(timeout=10)
        assert rc == 0, (cmd_prefix, rc, out)
        # Terminal must be restored to canonical/echo mode after disable_raw()
        tattr = termios.tcgetattr(slave)
        assert (tattr[3] & termios.ICANON) and (tattr[3] & termios.ECHO), tattr[3]
    finally:
        os.close(master)
        os.close(slave)

    # 2. SIGTERM emergency restore (termios + cursor show + leave alt-screen)
    master, slave = pty.openpty()
    try:
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
        p = subprocess.Popen(
            [*cmd_prefix, "pty_sigterm"],
            stdin=slave, stdout=slave, stderr=slave,
            env=env, close_fds=True,
        )
        out = read_until(master, b"ARMED", 10.0)
        # Verify child really entered raw mode before SIGTERM
        raw_attr = termios.tcgetattr(slave)
        assert not (raw_attr[3] & termios.ICANON), raw_attr[3]
        os.kill(p.pid, signal.SIGTERM)
        rc = p.wait(timeout=10)
        out += drain_all(master, 0.5)
        assert rc == -signal.SIGTERM, (cmd_prefix, rc, out)
        assert b"\x1b[?25h" in out and b"\x1b[?1049l" in out, out
        restored = termios.tcgetattr(slave)
        assert (restored[3] & termios.ICANON) and (restored[3] & termios.ECHO), restored[3]
    finally:
        os.close(master)
        os.close(slave)


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: term_pty_test.py <k_exe>")
    k_exe = str(Path(sys.argv[1]).resolve())
    repo = Path(__file__).resolve().parent.parent
    stdlib = str(repo / "stdlib")
    env = dict(os.environ, K_STDLIB=stdlib)

    with tempfile.TemporaryDirectory(prefix="k-term-pty-") as tmp:
        root = Path(tmp)
        src = root / "term_e2e.k"
        src.write_text(PROGRAM, encoding="utf-8")

        # Mode 1: k run (TinyCC JIT)
        r_jit = subprocess.run([k_exe, "run", "--stdlib", stdlib, str(src), "--", "basic"],
                               cwd=root, env=env, capture_output=True, timeout=30)
        assert r_jit.returncode == 0 and b"BASIC_OK" in r_jit.stdout, r_jit

        # Mode 2: k build (AOT)
        aot_bin = root / ("term_aot.exe" if os.name == "nt" else "term_aot")
        r_b = subprocess.run([k_exe, "build", "--offline", "--stdlib", stdlib, str(src), "-o", str(aot_bin)],
                             cwd=root, env=env, capture_output=True, timeout=60)
        assert r_b.returncode == 0, r_b
        r_aot = subprocess.run([str(aot_bin), "basic"], cwd=root, env=env, capture_output=True, timeout=30)
        assert r_aot.returncode == 0 and b"BASIC_OK" in r_aot.stdout, r_aot

        # Mode 3: k --standalone + host C compiler
        cc = shutil.which("clang") or shutil.which("cc") or shutil.which("gcc")
        st_bin = None
        if cc and os.name != "nt":
            st_c = root / "term_standalone.c"
            st_bin = root / "term_standalone"
            r_sc = subprocess.run([k_exe, "-o", str(st_c), "--standalone", "--stdlib", stdlib, str(src)],
                                  cwd=root, env=env, capture_output=True, timeout=60)
            assert r_sc.returncode == 0, r_sc
            r_cc = subprocess.run([cc, "-std=c11", "-O2", "-Wall", "-Wextra", "-Wno-unused-function",
                                   str(st_c), "-o", str(st_bin), "-lpthread", "-lm"],
                                  cwd=root, env=env, capture_output=True, timeout=60)
            assert r_cc.returncode == 0, r_cc
            r_st = subprocess.run([str(st_bin), "basic"], cwd=root, env=env, capture_output=True, timeout=30)
            assert r_st.returncode == 0 and b"BASIC_OK" in r_st.stdout, r_st

        # Real POSIX PTY tests across JIT, AOT, and standalone!
        if os.name == "posix":
            run_pty_tests([k_exe, "run", "--stdlib", stdlib, str(src), "--"], env)
            run_pty_tests([str(aot_bin)], env)
            if st_bin is not None:
                run_pty_tests([str(st_bin)], env)

    print("term_pty_test: ALL PASS")


if __name__ == "__main__":
    main()
