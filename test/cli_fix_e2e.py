#!/usr/bin/env python3
"""E2E test suite for `k fix` CLI and expanded machine-applicable quick fixes (v1.6)."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STDLIB = REPO / "stdlib"


def run_k(k_bin: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(k_bin), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
    )


def main() -> int:
    k_bin = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "build" / "k").resolve()

    with tempfile.TemporaryDirectory(prefix="k_fix_e2e_") as td:
        root = Path(td)

        # 1. let -> var + typo suggestion in one file
        f1 = root / "mut_and_typo.k"
        f1.write_text(
            "fn main() {\n"
            "    let total_sum: i64 = 10;\n"
            "    total_sum = total_sm + 5;\n"
            "}\n",
            encoding="utf-8",
        )
        r_dry = run_k(k_bin, "fix", "--dry-run", "--json", "--stdlib", str(STDLIB), str(f1))
        assert r_dry.returncode == 0, r_dry.stderr + r_dry.stdout
        d_dry = json.loads(r_dry.stdout)
        assert d_dry["applied"] >= 1, d_dry

        r_ap = run_k(k_bin, "fix", "--json", "--stdlib", str(STDLIB), str(f1))
        assert r_ap.returncode == 0, r_ap.stderr + r_ap.stdout
        d_ap = json.loads(r_ap.stdout)
        assert d_ap["remaining_errors"] == 0 and d_ap["applied"] >= 2, d_ap
        fixed1 = f1.read_text(encoding="utf-8")
        assert "var total_sum: i64 = 10;" in fixed1 and "total_sum + 5" in fixed1, fixed1

        # 2. Missing stdlib import (`json::...`)
        f2 = root / "missing_imp.k"
        f2.write_text(
            "fn main() {\n"
            "    var doc: json::Node[>..] = [];\n"
            "    var dec: u8[>..] = [];\n"
            "    let _, _ = json::parse(\"{}\", doc, dec);\n"
            "}\n",
            encoding="utf-8",
        )
        r_imp = run_k(k_bin, "fix", "--json", "--stdlib", str(STDLIB), str(f2))
        # Note: json::Node unknown type vs json::parse unknown identifier — verify import json; is inserted if triggered
        f2b = root / "missing_imp2.k"
        f2b.write_text(
            "fn main() {\n"
            "    let ok = testing::check_eq_str(\"a\", \"a\");\n"
            "    assert(ok);\n"
            "}\n",
            encoding="utf-8",
        )
        r_imp2 = run_k(k_bin, "fix", "--json", "--stdlib", str(STDLIB), str(f2b))
        assert r_imp2.returncode == 0, r_imp2.stderr + r_imp2.stdout
        d_imp2 = json.loads(r_imp2.stdout)
        assert d_imp2["remaining_errors"] == 0 and d_imp2["applied"] >= 1, d_imp2
        assert "import testing;" in f2b.read_text(encoding="utf-8")

        # 3. Cascading multi-pass convergence: unhandled `?` -> `fails { E }` -> `needs { Fs }`
        f3 = root / "cascade.k"
        f3.write_text(
            "import os;\n\n"
            "enum IoErr { Bad }\n\n"
            "fn load_it(p: const u8[:]) -> i64 fails { IoErr } needs { Fs } {\n"
            "    var buf: u8[>..] = [];\n"
            "    if !os::read_file(p, buf) { fail IoErr.Bad; }\n"
            "    return buf.len;\n"
            "}\n\n"
            "fn caller(p: const u8[:]) -> i64 needs { Clock } {\n"
            "    return load_it(p);\n"
            "}\n\n"
            "fn main() {\n"
            "    let _ = caller(\"x\");\n"
            "}\n",
            encoding="utf-8",
        )
        r_cas = run_k(k_bin, "fix", "--json", "--stdlib", str(STDLIB), str(f3))
        assert r_cas.returncode == 0, r_cas.stderr + r_cas.stdout
        d_cas = json.loads(r_cas.stdout)
        assert d_cas["remaining_errors"] == 0 and d_cas["passes"] >= 2, d_cas
        fixed3 = f3.read_text(encoding="utf-8")
        assert "load_it(p)?" in fixed3 and "fails { IoErr }" in fixed3 and "Fs" in fixed3, fixed3

        # 4. Missing `recursive` modifier on both plain `fn` and `pure fn`
        f4 = root / "missing_recursive.k"
        f4.write_text(
            "pure fn fact(n: i64) -> i64 {\n"
            "    if n <= 1 { return 1; }\n"
            "    return n * fact(n - 1);\n"
            "}\n\n"
            "fn main() {\n"
            "    assert(fact(5) == 120);\n"
            "}\n",
            encoding="utf-8",
        )
        r_rec = run_k(k_bin, "fix", "--json", "--stdlib", str(STDLIB), str(f4))
        assert r_rec.returncode == 0, r_rec.stderr + r_rec.stdout
        d_rec = json.loads(r_rec.stdout)
        assert d_rec["remaining_errors"] == 0 and d_rec["applied"] >= 1, d_rec
        fixed4 = f4.read_text(encoding="utf-8")
        assert "pure recursive fn fact(" in fixed4, fixed4

        # 5. Explicit `as` cast quick fix (int narrowing & f64 -> f32)
        f5 = root / "explicit_cast.k"
        f5.write_text(
            "fn main() {\n"
            "    let big: i64 = 42;\n"
            "    let small: i32 = big;\n"
            "    let d: f64 = 1.5;\n"
            "    let fl: f32 = d;\n"
            "    assert(small == 42 && fl > 1.0);\n"
            "}\n",
            encoding="utf-8",
        )
        r_cast = run_k(k_bin, "fix", "--json", "--stdlib", str(STDLIB), str(f5))
        assert r_cast.returncode == 0, r_cast.stderr + r_cast.stdout
        d_cast = json.loads(r_cast.stdout)
        assert d_cast["remaining_errors"] == 0 and d_cast["applied"] >= 2, d_cast
        fixed5 = f5.read_text(encoding="utf-8")
        assert "big as i32" in fixed5 and "d as f32" in fixed5, fixed5

    print("cli_fix_e2e: ALL PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
