#!/usr/bin/env python3
"""Verify the standalone k-cordis CLI resolves manifests and overrides without core `k`."""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 4:
        sys.stderr.write("usage: cordis_cli.py <k-cordis> <provider-a> <provider-b>\n")
        return 2
    cli, lib_a, lib_b = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    with tempfile.TemporaryDirectory(prefix="k-cordis-cli-") as tmp:
        root = Path(tmp)
        dst_a = root / lib_a.name
        dst_b = root / lib_b.name
        shutil.copyfile(lib_a, dst_a)
        shutil.copyfile(lib_b, dst_b)
        manifest = root / "cordis.json"
        manifest.write_text(
            json.dumps(
                {
                    "version": 1,
                    "diagnostics": "a",
                    "providers": {
                        "a": dst_a.name,
                        "b": dst_b.name,
                    },
                },
                indent=2,
            ),
            encoding="utf-8",
        )

        # 1. Default provider resolution
        r1 = subprocess.run(
            [str(cli), "resolve", "diagnostics", "--manifest", str(manifest)],
            capture_output=True,
            text=True,
        )
        assert r1.returncode == 0, f"default resolve failed: {r1.stdout}\n{r1.stderr}"
        g1 = json.loads(r1.stdout)
        assert g1["graph"]["nodes"][0]["provider"] == "a", g1
        assert g1["identity"].startswith("sha256:"), g1

        # 2. Explicit --provider override
        r2 = subprocess.run(
            [str(cli), "resolve", "diagnostics", "--manifest", str(manifest), "--provider", "b"],
            capture_output=True,
            text=True,
        )
        assert r2.returncode == 0, f"override resolve failed: {r2.stdout}\n{r2.stderr}"
        g2 = json.loads(r2.stdout)
        assert g2["graph"]["nodes"][0]["provider"] == "b", g2
        assert g2["identity"] != g1["identity"], (g1, g2)

        # 3. Unknown service produces structured JSON error
        r3 = subprocess.run(
            [str(cli), "resolve", "nonexistent", "--manifest", str(manifest)],
            capture_output=True,
            text=True,
        )
        assert r3.returncode != 0, "expected unknown service to fail"
        err = json.loads(r3.stdout)
        assert "error" in err and err["error"].get("code"), err
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
