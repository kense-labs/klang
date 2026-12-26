#!/usr/bin/env python3
"""GA-2b External Security Audit Handoff Bundle Generator.

Collects security brief, soundness record, LTS policy, API/verification locks,
SBOM (when k binary is available), and soak reports into a SHA-256-indexed
directory for reproducible third-party audit handoff.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

STATIC_ARTIFACTS = [
    "docs/security_audit_brief.md",
    "docs/SOUNDNESS_RECORD.md",
    "docs/LTS.md",
    "verification/ga-v1.0/README.md",
    "verification/ga-v1.0/SOAK_168H_HANDOFF.md",
    "test/compat_v1/stdlib_api_v1.lock",
    "test/stdlib_verify.lock",
]


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _cmd_out(cmd: list[str]) -> str:
    try:
        r = subprocess.run(cmd, cwd=REPO, capture_output=True, text=True, check=True)
        return r.stdout.strip()
    except Exception:
        return ""


def build_bundle(out_dir: Path, k_bin: Path | None) -> Path:
    art_dir = out_dir / "artifacts"
    art_dir.mkdir(parents=True, exist_ok=True)
    copied: list[str] = []
    for rel in STATIC_ARTIFACTS:
        src = REPO / rel
        if src.is_file():
            dst = art_dir / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            copied.append(f"artifacts/{rel}")
    for soak in sorted((REPO / "verification" / "ga-v1.0").glob("soak_*.json")):
        rel = f"verification/ga-v1.0/{soak.name}"
        dst = art_dir / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(soak, dst)
        copied.append(f"artifacts/{rel}")

    k_version = ""
    sbom_generated = False
    if k_bin and k_bin.is_file():
        k_version = _cmd_out([str(k_bin), "version"])
        sbom_path = art_dir / "klang.cdx.json"
        r = subprocess.run(
            [str(k_bin), "sbom", "-o", str(sbom_path)],
            cwd=REPO,
            capture_output=True,
            text=True,
        )
        if r.returncode == 0 and sbom_path.is_file():
            copied.append("artifacts/klang.cdx.json")
            sbom_generated = True

    info = {
        "generated_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "git_commit": _cmd_out(["git", "rev-parse", "HEAD"]),
        "k_version": k_version,
        "sbom_generated": sbom_generated,
        "artifact_count": len(copied),
    }
    info_path = out_dir / "BUNDLE_INFO.json"
    info_path.write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")

    manifest_entries = sorted(["BUNDLE_INFO.json"] + copied)
    lines = [f"{_sha256(out_dir / rel)}  {rel}" for rel in manifest_entries]
    manifest_path = out_dir / "MANIFEST.sha256"
    manifest_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return manifest_path


def main() -> int:
    ap = argparse.ArgumentParser(description="Build GA-2b external security audit handoff bundle")
    ap.add_argument("--out", required=True, help="Output directory for the audit bundle")
    ap.add_argument("--k-bin", default=str(REPO / "build" / "k"), help="Path to k compiler binary")
    args = ap.parse_args()
    out_dir = Path(args.out).resolve()
    k_bin = Path(args.k_bin).resolve() if args.k_bin else None
    manifest = build_bundle(out_dir, k_bin)
    entries = manifest.read_text(encoding="utf-8").strip().splitlines()
    print(f"GA-2b audit bundle ready: {out_dir} ({len(entries)} checksummed files)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
