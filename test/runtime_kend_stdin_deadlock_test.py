#!/usr/bin/env python3
"""E2E regression test: k_end() must not deadlock when a thread blocks on stdin.

On macOS/BSD, fflush(NULL) walks all stdio streams and calls flockfile(stdin),
permanently deadlocking at 0% CPU if a background thread (e.g. `k lsp`'s stdin
reader) is blocked in fgetc/fgets on stdin while the main thread calls exit()
or abort().
"""

from __future__ import annotations

import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STDLIB = REPO / "stdlib"


def run_case(k_bin: Path, root: Path, name: str, end_stmt: str, expect_rc: int, expect_out: str) -> None:
    src = root / f"{name}.k"
    exe = root / (f"{name}.exe" if sys.platform == "win32" else name)
    src.write_text(
        "import os;\n\n"
        "thread_fn stdin_blocker() {\n"
        "    var line: u8[>..] = [];\n"
        "    let _ = read_line(line);\n"
        "}\n\n"
        "fn main() {\n"
        "    let _ = thread_spawn(stdin_blocker);\n"
        "    sleep_ms(80);\n"
        '    print("flushed_ok");\n'
        f"    {end_stmt}\n"
        "}\n",
        encoding="utf-8",
    )
    b = subprocess.run(
        [str(k_bin), "build", "--standalone", "--stdlib", str(STDLIB), "-o", str(exe), str(src)],
        capture_output=True,
        text=True,
    )
    assert b.returncode == 0, f"build failed for {name}:\n{b.stdout}\n{b.stderr}"

    check_exit([str(exe)], name, expect_rc, expect_out, 5.0)
    check_exit([str(k_bin), "--jit", "--stdlib", str(STDLIB), str(src)],
               name + "_jit", expect_rc, expect_out, 30.0)


def check_exit(cmd: list[str], name: str, expect_rc: int, expect_out: str, timeout: float) -> None:
    # Keep stdin open (unclosed pipe) so stdin_blocker stays blocked in fgetc/fgets.
    t0 = time.monotonic()
    p = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    try:
        rc = p.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
        raise AssertionError(f"{name}: DEADLOCKED (>{timeout}s) in k_end() while worker blocked on stdin!")
    finally:
        if p.stdin:
            p.stdin.close()
    dt = time.monotonic() - t0
    out = p.stdout.read().decode("utf-8", "replace") if p.stdout else ""
    err = p.stderr.read().decode("utf-8", "replace") if p.stderr else ""
    assert rc == expect_rc, f"{name}: expected rc={expect_rc}, got {rc} (out={out!r}, err={err!r})"
    assert expect_out in out, f"{name}: stdout was not flushed! out={out!r} err={err!r}"
    print(f"  PASS {name}: exited rc={rc} in {dt:.2f}s (stdout flushed, no stdin deadlock)")


def main() -> int:
    k_bin = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "build" / "k").resolve()
    with tempfile.TemporaryDirectory(prefix="k_kend_deadlock_") as td:
        root = Path(td)
        run_case(k_bin, root, "kend_exit", "exit(7);", 7, "flushed_ok")
        run_case(k_bin, root, "kend_abort", 'abort("boom");', 1, "flushed_ok")
    print("runtime_kend_stdin_deadlock_test ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
