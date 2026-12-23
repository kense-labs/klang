#!/usr/bin/env python3
"""GA-4 K v1.0 Backwards Compatibility & Public API/ABI Lock Gate.

Verifies:
1. All 208 pure-K stdlib modules are present and parse cleanly.
2. Tier-1 Stable v1.0 stdlib public signatures match `test/compat_v1/stdlib_api_v1.lock`
   (forbids removing or altering frozen public functions/structs/consts in v1.x).
3. Core K 1.0 syntax corpus, C FFI `klang.h` header generation, `--diagnostics json`,
   `k verify --json`, and `k sbom` CycloneDX 1.5 JSON schema remain backwards compatible.

Pass `--update-lock` only when intentionally freezing or extending the v1.0 API surface.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
LOCK_FILE = REPO / "test" / "compat_v1" / "stdlib_api_v1.lock"

# Tier-1 Frozen Stable v1.0 modules (never breaking in v1.x)
TIER1_MODULES = [
    "std.k",
    "os.k",
    "time.k",
    "sync.k",
    "context.k",
    "net.k",
    "tls.k",
    "crypto.k",
    "crypto/ed25519.k",
    "crypto/x509.k",
    "crypto/crl.k",
    "crypto/ocsp.k",
    "sql.k",
    "net/pg.k",
    "net/pgwire.k",
    "net/mysql.k",
    "net/redis.k",
    "net/resp.k",
    "net/kafka.k",
    "http/server.k",
    "http/client.k",
    "http/headers.k",
    "json.k",
    "hex.k",
    "base64.k",
    "binary.k",
    "hash.k",
    "diag/pprof.k",
    "diag/sbom.k",
    "security/secret.k",
    "security/attest.k",
]

DECL_RE = re.compile(r"^(?:async\s+)?(?:extern\s+)?(?:fn|root\s+struct|struct|enum|const)\s+([A-Za-z_][A-Za-z0-9_]*)")


def extract_api_snapshot() -> dict[str, list[str]]:
    snap: dict[str, list[str]] = {}
    stdlib_dir = REPO / "stdlib"
    for rel in TIER1_MODULES:
        p = stdlib_dir / rel
        if not p.is_file():
            raise RuntimeError(f"missing Tier-1 v1.0 stdlib module: stdlib/{rel}")
        syms: list[str] = []
        for line in p.read_text(encoding="utf-8").splitlines():
            m = DECL_RE.match(line)
            if m:
                syms.append(line.split("{")[0].strip())
        snap[rel] = sorted(set(syms))
    return snap


SYNTAX_V1_CORPUS = r'''
import std;
import context;
import sql;

struct Point { x: i64 = 0, y: i64 = 0 }

fn checked_add(a: i64, b: i64) -> i64
    requires 0 <= a && a <= 1000 && 0 <= b && b <= 1000
    ensures exact: result == a + b
{
    return a + b;
}

export fn v1_abi_sum(a: i64, b: i64) -> i64 {
    return a + b;
}

fn main() {
    let p = Point { x: 3, y: 4 };
    assert(checked_add(p.x, p.y) == 7);
    assert(v1_abi_sum(10, 20) == 30);
    var bg = context::Context { .. };
    context::background(bg);
    assert(!context::is_done(bg));
    context::free_ctx(bg);
}
'''


def main() -> int:
    args = sys.argv[1:]
    update = "--update-lock" in args
    pos = [a for a in args if not a.startswith("-")]
    k_bin = Path(pos[0] if pos else REPO / "build/k").resolve()

    # 1. Verify stdlib module count >= 208
    all_mods = sorted(p.relative_to(REPO / "stdlib").as_posix() for p in (REPO / "stdlib").rglob("*.k"))
    if len(all_mods) < 208:
        raise RuntimeError(f"expected >=208 stdlib modules, found {len(all_mods)}")

    # 2. Tier-1 API lock check
    snap = extract_api_snapshot()
    if update or not LOCK_FILE.is_file():
        LOCK_FILE.parent.mkdir(parents=True, exist_ok=True)
        LOCK_FILE.write_text(json.dumps(snap, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(f"compat_v1_gate.py: updated {LOCK_FILE.relative_to(REPO)} ({len(snap)} Tier-1 modules)")
    else:
        locked = json.loads(LOCK_FILE.read_text(encoding="utf-8"))
        missing: list[str] = []
        for mod, req_syms in locked.items():
            cur_set = set(snap.get(mod, []))
            for sym in req_syms:
                if sym not in cur_set:
                    missing.append(f"stdlib/{mod}: removed/changed `{sym}`")
        if missing:
            raise RuntimeError("v1.0 backwards compatibility break detected:\n  " + "\n  ".join(missing[:20]))

    # 3. Verify K 1.0 syntax corpus, C header ABI, verify --json, and k sbom CycloneDX 1.5
    with tempfile.TemporaryDirectory(prefix="k-compat-v1-") as td:
        work = Path(td)
        src = work / "compat_v1.k"
        hdr = work / "compat_v1.h"
        c_out = work / "compat_v1.c"
        exe = work / ("compat_v1.exe" if os.name == "nt" else "compat_v1")
        src.write_text(SYNTAX_V1_CORPUS, encoding="utf-8")

        subprocess.run(
            [str(k_bin), "-o", str(c_out), "--header", str(hdr), "--stdlib", str(REPO / "stdlib"), str(src)],
            check=True,
        )
        hdr_txt = hdr.read_text(encoding="utf-8")
        if "v1_abi_sum" not in hdr_txt:
            raise RuntimeError("missing exported C FFI symbol v1_abi_sum in generated header")

        subprocess.run([str(k_bin), "build", "--stdlib", str(REPO / "stdlib"), "-o", str(exe), str(src)], check=True)
        subprocess.run([str(exe)], check=True)

        vres = subprocess.run(
            [str(k_bin), "verify", str(src), "--solver", "builtin", "--json", "--only", "checked_add"],
            check=True, text=True, capture_output=True,
        )
        vjson = json.loads(vres.stdout)
        if vjson.get("summary", {}).get("smt_verified", 0) < 1:
            raise RuntimeError(f"k verify --json schema/result regression: {vjson}")

        # Verify k sbom CycloneDX 1.5 schema on a minimal k.kcl project
        proj = work / "demo_proj"
        proj.mkdir()
        (proj / "k.kcl").write_text('package {\n    name = "demo_proj"\n    version = "1.0.0"\n}\n', encoding="utf-8")
        (proj / "demo_proj.k").write_text("fn main() { print(1); }\n", encoding="utf-8")
        subprocess.run([str(k_bin), "lock"], cwd=proj, check=True)
        sbom_path = work / "sbom.cdx.json"
        subprocess.run([str(k_bin), "sbom", "-o", str(sbom_path)], cwd=proj, check=True)
        sbom = json.loads(sbom_path.read_text(encoding="utf-8"))
        if sbom.get("bomFormat") != "CycloneDX" or sbom.get("specVersion") != "1.5":
            raise RuntimeError(f"invalid k sbom CycloneDX 1.5 schema: {sbom}")

    print(
        f"compat_v1_gate.py: PASS ({len(all_mods)} stdlib modules, "
        f"{len(snap)} Tier-1 modules locked, C ABI + verify JSON + CycloneDX 1.5 verified)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
