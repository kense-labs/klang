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


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("k_bin", nargs="?", default=str(REPO / "build/k"))
    ap.add_argument("--duration-sec", type=int, default=2)
    ap.add_argument("--report", default="")
    args = ap.parse_args()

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
        t0 = time.monotonic()
        res = subprocess.run([str(exe)], env=env, text=True, capture_output=True)
        elapsed = time.monotonic() - t0
        if res.returncode != 0:
            raise RuntimeError(
                f"soak_service exited with code {res.returncode} after {elapsed:.2f}s\n"
                f"stdout: {res.stdout}\nstderr: {res.stderr}"
            )
        out = res.stdout.strip()
        if not out.startswith("SOAK_OK"):
            raise RuntimeError(f"unexpected soak output: {out}\nstderr: {res.stderr}")
        parts = out.split(" ", 4)
        report = {
            "platform": f"{platform.system()}-{platform.machine()}",
            "duration_target_sec": args.duration_sec,
            "elapsed_sec": round(elapsed, 3),
            "iterations": int(parts[1]),
            "ok_ops": int(parts[2]),
            "fault_ops": int(parts[3]),
            "runtime_mem_snapshot": json.loads(parts[4]),
            "status": "PASS",
        }
        print(json.dumps(report, indent=2))
        if args.report:
            rp = Path(args.report)
            rp.parent.mkdir(parents=True, exist_ok=True)
            rp.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
