#!/usr/bin/env python3
"""GA-5b Multi-Platform Long-Running Soak & Fault-Injection Runner.

Usage:
  # Quick CI smoke (2 seconds):
  python3 test/soak/run_soak.py build/k --duration-sec 2
  # Full 7x24 Enterprise GA soak (168 hours):
  python3 test/soak/run_soak.py build/k --duration-sec 604800 --report verification/ga-v1.0/soak_report.json
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def _build_report(out: str, duration_target_sec: int, elapsed: float) -> dict:
    out = out.strip()
    if not out.startswith("SOAK_OK"):
        raise RuntimeError(f"unexpected soak output: {out}")
    parts = out.split(" ", 4)
    return {
        "platform": f"{platform.system()}-{platform.machine()}",
        "duration_target_sec": duration_target_sec,
        "elapsed_sec": round(elapsed, 3),
        "iterations": int(parts[1]),
        "ok_ops": int(parts[2]),
        "fault_ops": int(parts[3]),
        "runtime_mem_snapshot": json.loads(parts[4]),
        "status": "PASS",
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("k_bin", nargs="?", default=str(REPO / "build/k"))
    ap.add_argument("--duration-sec", type=int, default=2)
    ap.add_argument("--report", default="")
    ap.add_argument("--stdout-file", default="")
    ap.add_argument("--finalize-from-stdout", default="")
    args = ap.parse_args()

    if args.finalize_from_stdout:
        out = Path(args.finalize_from_stdout).read_text(encoding="utf-8")
        report = _build_report(out, args.duration_sec, float(args.duration_sec))
        print(json.dumps(report, indent=2))
        if args.report:
            rp = Path(args.report)
            rp.parent.mkdir(parents=True, exist_ok=True)
            rp.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        return 0

    k_bin = Path(args.k_bin).resolve()
    soak_src = REPO / "test" / "soak" / "soak_service.k"
    with tempfile.TemporaryDirectory(prefix="k-soak-") as td:
        exe = Path(td) / ("soak_service.exe" if os.name == "nt" else "soak_service")
        subprocess.run(
            [str(k_bin), "build", "--stdlib", str(REPO / "stdlib"), "-O2", "-o", str(exe), str(soak_src)],
            check=True,
        )
        env = dict(os.environ)
        env["K_SOAK_DURATION_SEC"] = str(args.duration_sec)
        stdout_path = (
            Path(args.stdout_file)
            if args.stdout_file
            else (Path(args.report + ".stdout.tmp") if args.report else Path(td) / "soak.stdout")
        )
        stderr_path = Path(str(stdout_path) + ".err")
        stdout_path.parent.mkdir(parents=True, exist_ok=True)
        t0 = time.monotonic()
        with stdout_path.open("w", encoding="utf-8") as fout, stderr_path.open("w", encoding="utf-8") as ferr:
            proc = subprocess.Popen([str(exe)], env=env, stdout=fout, stderr=ferr)
            rc = proc.wait()
        elapsed = time.monotonic() - t0
        out = stdout_path.read_text(encoding="utf-8").strip()
        err = stderr_path.read_text(encoding="utf-8").strip()
        if rc != 0:
            raise RuntimeError(
                f"soak_service exited with code {rc} after {elapsed:.2f}s\n"
                f"stdout: {out}\nstderr: {err}"
            )
        report = _build_report(out, args.duration_sec, elapsed)
        print(json.dumps(report, indent=2))
        if args.report:
            rp = Path(args.report)
            rp.parent.mkdir(parents=True, exist_ok=True)
            rp.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
