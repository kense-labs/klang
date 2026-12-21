#!/usr/bin/env python3
"""Unified first-principles coverage orchestrator, gap radar, and CI ratchet gate.

Collects and summarizes source-based coverage across all K repository subsystems:
  S1/S2: src/ (core compiler, LSP, DAP, driver, formatter, packages, cache)
  S3:    src/runtime/ (JIT + native release/debug k_runtime.o + standalone tests)
  S4:    extensions/cordis/ (standalone and integrated)
  S5:    stdlib/*.k (mapped via `k build --coverage` #line + llvm-cov)
  S6:    packages/{gfx,physics}/ (owned .k + C wrappers; excludes SDL/Box3D/Nuklear)
  S7:    vscode/src/*.js (all 5 owned files forced into denominator)
  S8:    docs/zh/k_spec.md spec citation coverage + scripts/*.py
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
LLVM_SUBSYSTEMS = (
    "S1:compiler_core", "S2:tools_lsp_dap", "S3:runtime", "S4:cordis",
    "S5:stdlib_k", "S6:packages",
)
K_LINE_DIRECTIVE = re.compile(r'^#line\s+(\d+)(?:\s+"([^"]+)")?')


def find_llvm_tool(name: str) -> list[str]:
    if sys.platform == "darwin":
        r = subprocess.run(["xcrun", "--find", name], capture_output=True, text=True)
        if r.returncode == 0 and r.stdout.strip():
            return ["xcrun", name]
    found = shutil.which(name)
    if found:
        return [found]
    raise RuntimeError(f"Could not find LLVM tool '{name}' on PATH")


def run_cmd(cmd: list[str], *, cwd: Path = REPO, env: dict[str, str] | None = None,
            check: bool = True, capture: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=cwd, env=env, check=check, capture_output=capture,
                          text=True, encoding="utf-8", errors="replace")


def audit_unreachable_ratio() -> tuple[int, int, float]:
    """Count K_UNREACHABLE / LCOV_EXCL markers vs total owned C/C++ LOC."""
    total_lines = 0
    exempt_lines = 0
    pat = re.compile(r"\b(?:K_UNREACHABLE|LCOV_EXCL_(?:BR_)?(?:LINE|START|STOP))\b")
    roots = [REPO / "src", REPO / "extensions" / "cordis" / "src",
             REPO / "extensions" / "cordis" / "compiler",
             REPO / "packages" / "gfx" / "src", REPO / "packages" / "physics" / "src"]
    for root in roots:
        if not root.exists():
            continue
        for p in root.rglob("*"):
            if not p.is_file() or p.suffix not in {".h", ".c", ".cpp"}:
                continue
            if p.name in {"runtime_inline.h", "ui_nuklear.c"}:
                continue
            text = p.read_text(encoding="utf-8", errors="ignore").splitlines()
            total_lines += len(text)
            exempt_lines += sum(1 for line in text if pat.search(line))
    ratio = (exempt_lines / total_lines * 100.0) if total_lines else 0.0
    return exempt_lines, total_lines, ratio


def _is_cov_bin(p: Path) -> bool:
    return (
        p.is_file()
        and p.suffix.lower() not in {".pdb", ".ilk", ".lib", ".exp", ".obj", ".o", ".d", ".json"}
        and os.access(p, os.X_OK)
    )


def _strip_repo_prefix(path: str, prefix: str) -> str | None:
    norm = path.replace("\\\\", "/").replace("\\", "/")
    return norm[len(prefix):] if norm.lower().startswith(prefix.lower()) else None


def collect_cov_objects(build_dir: Path) -> list[Path]:
    """Find all instrumented binaries/shared libraries/runtime objects in build_dir."""
    objs: list[Path] = []
    base_names = [
        "k", "k_lsp_test", "k_core_unit_test", "k_runtime_unit_test", "k_packages_unit_test",
        "extensions/cordis/k-cordis", "extensions/cordis/k-cordis-source",
        "extensions/cordis/k_cordis_lsp_test",
        "extensions/cordis/k_cordis_static_test", "extensions/cordis/k_cordis_native_test",
        "extensions/cordis/k_cordis_unit_test", "extensions/cordis/k_cordis_host_test",
        "extensions/cordis/k_cordis_graph_test",
    ]
    candidates = [build_dir / f"{name}{ext}" for name in base_names for ext in ("", ".exe")]
    for p in candidates:
        if p.is_file():
            objs.append(p)
    ext_dir = build_dir / "extensions" / "cordis"
    if ext_dir.is_dir():
        for pat in ("libk_cordis_*.so", "libk_cordis_*.dylib", "k_cordis_*.dll"):
            for p in sorted(ext_dir.glob(pat)):
                objs.append(p)
    for rt_root in (
        build_dir / "k_home" / "build" / "runtime",
        build_dir / "k_cordis_home" / "build" / "runtime",
        build_dir / "gen" / "runtime",
    ):
        if rt_root.is_dir():
            for p in sorted(rt_root.rglob("k_runtime.o")):
                objs.append(p)
            for p in sorted(rt_root.rglob("k_runtime.obj")):
                objs.append(p)
    k_bins = build_dir / "k-bins"
    if k_bins.is_dir():
        for p in sorted(k_bins.iterdir()):
            if _is_cov_bin(p):
                objs.append(p)
    # Deduplicate preserving order
    seen: set[Path] = set()
    unique: list[Path] = []
    for o in objs:
        r = o.resolve()
        if r not in seen:
            seen.add(r)
            unique.append(o)
    return unique


def classify_file(rel: str) -> str | None:
    if rel.startswith("src/runtime/"):
        return "S3:runtime"
    if rel.startswith("src/k/") and rel.endswith(".k"):
        if Path(rel).name.startswith("lsp_"):
            return "S2:tools_lsp_dap"
        if rel == "src/k/selfhost.k" or rel.startswith("src/k/compiler/"):
            return "S1:compiler_core"
        return "S2:tools_lsp_dap"
    if rel.startswith("src/"):
        if rel in {"src/runtime_inline.h", "src/gfx_blob.h", "src/fault_inject.h"}:
            return None
        if rel in {"src/k_host.c", "src/k_host.h",
                   "src/dap.h", "src/lsp.h", "src/lsp_rpc.h", "src/lsp_analysis.h",
                   "src/lsp_workspace.h", "src/lsp_features.h", "src/format.h",
                   "src/build.h", "src/build_cache.h", "src/artifact_cache.h",
                   "src/buildfile.h", "src/packages.h", "src/toolchain.h",
                   "src/process.cpp", "src/shared_library.cpp", "src/shared_library.h",
                   "src/progress.cpp", "src/compiler_extension.h", "src/builtin.h",
                   "src/builtins.h", "src/json.h", "src/cli_project.h", "src/cli_test.h",
                   "src/cli_update.h", "src/cli_doctor.h"}:
            return "S2:tools_lsp_dap"
        return "S1:compiler_core"
    if rel.startswith("extensions/cordis/src/") or rel.startswith("extensions/cordis/compiler/"):
        if Path(rel).stem == "cordis_lsp_test":
            return None
        return "S4:cordis"
    if rel.startswith("extensions/cordis/pkg/") and rel.endswith(".k"):
        return "S4:cordis"
    if rel.startswith("stdlib/") and rel.endswith(".k"):
        return "S5:stdlib_k"
    if (rel.startswith("packages/gfx/src/") or rel.startswith("packages/physics/src/")
            or (rel.startswith("packages/") and rel.endswith(".k"))):
        if rel.endswith("ui_nuklear.c"):
            return None
        return "S6:packages"
    return None


def generated_k_lines(c_path: Path, repo_prefix: str) -> dict[int, tuple[str, int]]:
    """Map generated C locations back to executable positions in owned K sources."""
    if not c_path.is_file():
        return {}
    mapping: dict[int, tuple[str, int]] = {}
    rel: str | None = None
    k_line = 0
    with c_path.open(encoding="utf-8") as source:
        for c_line, text in enumerate(source, 1):
            marker = K_LINE_DIRECTIVE.match(text)
            if marker:
                k_line = int(marker[1])
                if marker[2] is not None:
                    original = marker[2].replace("\\\\", "/").replace("\\", "/")
                    path = Path(original)
                    candidate = _strip_repo_prefix(original, repo_prefix)
                    if candidate is None and not path.is_absolute() and ".." not in path.parts:
                        candidate = path.as_posix()
                    rel = candidate if candidate and candidate.endswith(".k") and classify_file(candidate) else None
            elif rel is not None:
                if k_line > 0:
                    mapping[c_line] = (rel, k_line)
                k_line += 1
    return mapping


def merge_and_export_llvm(build_dir: Path, objects: list[Path], lcov_out: Path | None = None) -> dict:
    """Merge profraws and union per-object LCOV records across all instrumented objects.

    Exporting per object and taking the per-(file, line/fn/branch) maximum avoids
    llvm-cov's order-dependent deferred-stub shadowing (e.g., constexpr functions
    only ODR-used in unit tests) and eliminates duplicate-TU line inflation."""
    prof_dir = build_dir / "prof"
    profraws = sorted(prof_dir.glob("*.profraw"))
    if not profraws:
        raise RuntimeError(f"No .profraw files found in {prof_dir}")
    profdata = build_dir / "merged.profdata"
    llvm_profdata = find_llvm_tool("llvm-profdata")
    llvm_cov = find_llvm_tool("llvm-cov")
    prof_list = build_dir / "profraw_files.txt"
    prof_list.write_text("\n".join(str(p) for p in profraws) + "\n", encoding="utf-8")
    run_cmd([*llvm_profdata, "merge", "-sparse", "-f", str(prof_list), "-o", str(profdata)])

    if not objects:
        raise RuntimeError(f"No instrumented objects found in {build_dir}")

    repo_prefix = str(REPO.resolve()).replace("\\", "/") + "/"
    # file_rel -> {"lines": {ln: hits}, "funcs": {name: hits}, "branches": {(ln, blk, br): hits}}
    merged: dict[str, dict] = {}
    ignore_re = "(third_party/|test/|/Applications/|/Library/|/opt/|/usr/|ui_nuklear\\.c)"

    # Sort product binaries before *_test harnesses, and unlinked k_runtime.o last,
    # so product binaries and dedicated unit-test drivers define the exact codegen'd
    # executable line table without Clang's deferred-stub LCOV artifact (where an
    # uninstantiated static/inline function emits DA:<line>,0 across comments and
    # inactive #elif/_MSC_VER blocks).
    def object_tier(p: Path) -> int:
        if p.name in {"k", "k.exe"}:
            return 0
        if p.stem.endswith("_test"):
            return 1
        return 2

    ordered = sorted(objects, key=lambda p: (object_tier(p), str(p)))

    def export_one(obj: Path) -> tuple[Path, str]:
        cmd = [
            *llvm_cov, "export", "-format=lcov", str(obj),
            f"-instr-profile={profdata}",
            f"-ignore-filename-regex={ignore_re}",
        ]
        res = run_cmd(cmd, capture=True, check=False)
        return obj, (res.stdout if res.returncode == 0 else "")

    with ThreadPoolExecutor(max_workers=min(8, max(1, len(ordered)))) as pool:
        exported = list(pool.map(export_one, ordered))

    k_line_maps: dict[str, dict[int, tuple[str, int]]] = {}
    for obj, stdout in exported:
        if not stdout:
            continue
        harness = object_tier(obj) > 0
        # Parse one SF..end_of_record block at a time so we know which functions
        # actually compiled/executed in a test harness.
        cur_rel: str | None = None
        cur_k_map: dict[int, tuple[str, int]] = {}
        blk_lines: list[tuple[int, int]] = []
        blk_fn_starts: list[tuple[int, str]] = []
        blk_fnda: dict[str, int] = {}
        blk_brda: list[tuple[tuple[int, str, str], int]] = []

        def flush_block():
            if cur_rel is None:
                return
            already_owned = cur_rel in merged
            rec = merged.setdefault(cur_rel, {"lines": {}, "funcs": {}, "branches": {}})
            # For a test harness touching a file already owned by a product binary,
            # compute line ranges of functions that executed (>0) in this harness
            # so deferred uncompiled functions don't inject fake comment/#ifdef DA:*,0 lines.
            executed_ranges: list[tuple[int, int]] = []
            if harness and already_owned and blk_fn_starts:
                starts = sorted(blk_fn_starts)
                for idx_f, (sln, fname) in enumerate(starts):
                    if blk_fnda.get(fname, 0) > 0:
                        eln = starts[idx_f + 1][0] - 1 if idx_f + 1 < len(starts) else 10**9
                        executed_ranges.append((sln, eln))

            def in_exec_fn(ln: int) -> bool:
                for s, e in executed_ranges:
                    if s <= ln <= e:
                        return True
                return False

            for name, hits in blk_fnda.items():
                if harness and already_owned and hits == 0:
                    continue
                if name not in rec["funcs"] or hits > rec["funcs"][name]:
                    rec["funcs"][name] = hits
            for ln, hits in blk_lines:
                if harness and already_owned and hits == 0 and not in_exec_fn(ln):
                    continue
                d = rec["lines"]
                if ln not in d or hits > d[ln]:
                    d[ln] = hits
            for key, hits in blk_brda:
                if harness and already_owned and hits == 0 and not in_exec_fn(key[0]):
                    continue
                b = rec["branches"]
                if key not in b or hits > b[key]:
                    b[key] = hits

        for line in stdout.splitlines():
            if line.startswith("SF:"):
                flush_block()
                cur_rel = None
                cur_k_map = {}
                blk_lines.clear(); blk_fn_starts.clear(); blk_fnda.clear(); blk_brda.clear()
                filename = line[3:].replace("\\", "/")
                rel = _strip_repo_prefix(filename, repo_prefix)
                if rel is not None and classify_file(rel):
                    cur_rel = rel
                elif filename.endswith(".c") and ("/build/prog/" in filename or filename.endswith("/stage1/k_selfhost.c")):
                    if filename not in k_line_maps:
                        k_line_maps[filename] = generated_k_lines(Path(filename), repo_prefix)
                    cur_k_map = k_line_maps[filename]
            elif line == "end_of_record":
                flush_block()
                cur_rel = None
                cur_k_map = {}
                blk_lines.clear(); blk_fn_starts.clear(); blk_fnda.clear(); blk_brda.clear()
            elif cur_k_map and line.startswith("DA:"):
                ln, hits, *_ = line[3:].split(",")
                location = cur_k_map.get(int(ln))
                if location:
                    k_rel, k_line = location
                    lines = merged.setdefault(k_rel, {"lines": {}, "funcs": {}, "branches": {}})["lines"]
                    lines[k_line] = max(lines.get(k_line, 0), int(hits))
            elif cur_rel is None:
                continue
            harness = object_tier(obj) > 0
            # Parse one SF..end_of_record block at a time so we know which functions
            # actually compiled/executed in a test harness.
            cur_rel: str | None = None
            blk_lines: list[tuple[int, int]] = []
            blk_fn_starts: list[tuple[int, str]] = []
            blk_fnda: dict[str, int] = {}
            blk_brda: list[tuple[tuple[int, str, str], int]] = []

            def flush_block():
                if cur_rel is None:
                    return
                already_owned = cur_rel in merged
                rec = merged.setdefault(cur_rel, {"lines": {}, "funcs": {}, "branches": {}})
                # For a test harness touching a file already owned by a product binary,
                # compute line ranges of functions that executed (>0) in this harness
                # so deferred uncompiled functions don't inject fake comment/#ifdef DA:*,0 lines.
                executed_ranges: list[tuple[int, int]] = []
                if harness and already_owned and blk_fn_starts:
                    starts = sorted(blk_fn_starts)
                    for idx_f, (sln, fname) in enumerate(starts):
                        if blk_fnda.get(fname, 0) > 0:
                            eln = starts[idx_f + 1][0] - 1 if idx_f + 1 < len(starts) else 10**9
                            executed_ranges.append((sln, eln))

                def in_exec_fn(ln: int) -> bool:
                    for s, e in executed_ranges:
                        if s <= ln <= e:
                            return True
                    return False

                for name, hits in blk_fnda.items():
                    if harness and already_owned and hits == 0:
                        continue
                    if name not in rec["funcs"] or hits > rec["funcs"][name]:
                        rec["funcs"][name] = hits
                for ln, hits in blk_lines:
                    if harness and already_owned and hits == 0 and not in_exec_fn(ln):
                        continue
                    d = rec["lines"]
                    if ln not in d or hits > d[ln]:
                        d[ln] = hits
                for key, hits in blk_brda:
                    if harness and already_owned and hits == 0 and not in_exec_fn(key[0]):
                        continue
                    b = rec["branches"]
                    if key not in b or hits > b[key]:
                        b[key] = hits

            for line in stdout.splitlines():
                if line.startswith("SF:"):
                    flush_block()
                    cur_rel = None
                    blk_lines.clear(); blk_fn_starts.clear(); blk_fnda.clear(); blk_brda.clear()
                    rel = _strip_repo_prefix(line[3:], repo_prefix)
                    if rel is not None and classify_file(rel):
                        cur_rel = rel
                elif line == "end_of_record":
                    flush_block()
                    cur_rel = None
                    blk_lines.clear(); blk_fn_starts.clear(); blk_fnda.clear(); blk_brda.clear()
                elif cur_rel is None:
                    continue
                elif line.startswith("DA:"):
                    parts = line[3:].split(",")
                    blk_lines.append((int(parts[0]), int(parts[1])))
                elif line.startswith("FN:"):
                    ln_s, _, name = line[3:].partition(",")
                    if name:
                        blk_fn_starts.append((int(ln_s), name))
                        blk_fnda.setdefault(name, 0)
                elif line.startswith("FNDA:"):
                    hits_s, _, name = line[5:].partition(",")
                    hits = int(hits_s)
                    if name not in blk_fnda or hits > blk_fnda[name]:
                        blk_fnda[name] = hits
                elif line.startswith("BRDA:"):
                    parts = line[5:].split(",")
                    if len(parts) >= 4:
                        key = (int(parts[0]), parts[1], parts[2])
                        hits = 0 if parts[3] == "-" else int(parts[3])
                        blk_brda.append((key, hits))
            flush_block()

    if lcov_out is not None:
        write_lcov(merged, lcov_out)

    return merged


def write_lcov(merged: dict[str, dict], lcov_out: Path) -> None:
    """Write merged LCOV data with the original source locations."""
    out_lines: list[str] = []
    for rel, rec in sorted(merged.items()):
        out_lines.append(f"SF:{rel}")
        for name, hits in sorted(rec["funcs"].items()):
            out_lines.append(f"FNDA:{hits},{name}")
        for ln, hits in sorted(rec["lines"].items()):
            out_lines.append(f"DA:{ln},{hits}")
        for (ln, blk, br), hits in sorted(rec["branches"].items()):
            out_lines.append(f"BRDA:{ln},{blk},{br},{hits}")
        out_lines.append("end_of_record")
    lcov_out.parent.mkdir(parents=True, exist_ok=True)
    lcov_out.write_text("\n".join(out_lines) + "\n", encoding="utf-8")


def merge_lcov_files(paths: list[Path]) -> dict[str, dict]:
    """Union multiple LCOV files (e.g. from macOS, Linux, Windows, WASI CI lanes).

    Takes the per-(file, line/function/branch) maximum hit count so platform-specific
    `#ifdef` branches covered on their respective OSes combine cleanly."""
    repo_prefix = str(REPO.resolve()).replace("\\", "/") + "/"
    merged: dict[str, dict] = {}
    for p in paths:
        if not p.is_file():
            raise RuntimeError(f"LCOV file not found: {p}")
        has_owned_line = False
        cur_rel: str | None = None
        for line in p.read_text(encoding="utf-8", errors="ignore").splitlines():
            if line.startswith("SF:"):
                stripped = _strip_repo_prefix(line[3:], repo_prefix)
                fname = stripped if stripped is not None else line[3:].replace("\\", "/")
                cur_rel = fname if classify_file(fname) else None
                if cur_rel is not None:
                    merged.setdefault(cur_rel, {"lines": {}, "funcs": {}, "branches": {}})
            elif line == "end_of_record":
                cur_rel = None
            elif cur_rel is None:
                continue
            elif line.startswith("DA:"):
                parts = line[3:].split(",")
                ln, hits = int(parts[0]), int(parts[1])
                has_owned_line = True
                d = merged[cur_rel]["lines"]
                if ln not in d or hits > d[ln]:
                    d[ln] = hits
            elif line.startswith("FNDA:"):
                hits_s, _, name = line[5:].partition(",")
                hits = int(hits_s)
                f = merged[cur_rel]["funcs"]
                if name not in f or hits > f[name]:
                    f[name] = hits
            elif line.startswith("BRDA:"):
                parts = line[5:].split(",")
                if len(parts) >= 4:
                    key = (int(parts[0]), parts[1], parts[2])
                    hits = 0 if parts[3] == "-" else int(parts[3])
                    b = merged[cur_rel]["branches"]
                    if key not in b or hits > b[key]:
                        b[key] = hits
        if not has_owned_line:
            raise RuntimeError(f"LCOV file has no owned executable lines: {p}")
    return merged


def format_line_ranges(missed_lines: list[int], cap: int = 12) -> list[str]:
    if not missed_lines:
        return []
    sorted_lines = sorted(missed_lines)
    ranges: list[str] = []
    start = prev = sorted_lines[0]
    for ln in sorted_lines[1:]:
        if ln == prev + 1:
            prev = ln
        else:
            ranges.append(f"{start}" if start == prev else f"{start}-{prev}")
            start = prev = ln
    ranges.append(f"{start}" if start == prev else f"{start}-{prev}")
    return ranges[:cap]


def run_spec_audit() -> dict:
    env = dict(os.environ, PYTHONUTF8="1")
    res = run_cmd([sys.executable, str(REPO / "bench" / "coverage_audit.py")], env=env, capture=True)
    m = re.search(r"covered by citation:\s*(\d+)\s*/\s*(\d+)\s*\(([\d.]+)%\)", res.stdout)
    covered, total, pct = (int(m.group(1)), int(m.group(2)), float(m.group(3))) if m else (0, 0, 0.0)
    bad = re.search(r"sections that do not exist \((\d+)\)", res.stdout)
    broken = int(bad.group(1)) if bad else 0
    return {"covered": covered, "total": total, "percent": pct, "broken_citations": broken}


def run_vscode_coverage(compiler: Path) -> dict | None:
    if not shutil.which("node"):
        return None
    env = dict(os.environ, K_TEST_COMPILER=str(compiler.resolve()))
    res = run_cmd(
        ["node", "--test", "--experimental-test-coverage",
         "--test-coverage-include=src/*.js", "test/*.test.js"],
        cwd=REPO / "vscode", env=env, capture=True, check=False,
    )
    # Parse table lines from Node coverage output and verify all vscode/src/*.js exist
    owned = sorted((REPO / "vscode" / "src").glob("*.js"))
    per_file: dict[str, dict] = {}
    for line in res.stdout.splitlines():
        m = re.match(r"^[ℹi ]\s+([A-Za-z0-9_.-]+\.js)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)", line)
        if m:
            per_file[m.group(1)] = {
                "line_pct": float(m.group(2)),
                "branch_pct": float(m.group(3)),
                "func_pct": float(m.group(4)),
            }
    missing_from_report = [p.name for p in owned if p.name not in per_file]
    return {
        "returncode": res.returncode,
        "owned_files": [p.name for p in owned],
        "reported": per_file,
        "unloaded_zero_files": missing_from_report,
    }


def summarize_llvm(merged_lcov: dict) -> tuple[dict[str, dict], list[dict]]:
    subsystems: dict[str, dict] = {}
    files_list: list[dict] = []
    merged_files: dict[str, dict] = {}

    for rel, rec in sorted(merged_lcov.items()):
        sub = classify_file(rel)
        if not sub:
            continue
        lines_map = rec["lines"]
        funcs_map = rec["funcs"]
        br_map = rec["branches"]
        ltot = len(lines_map)
        lcov = sum(1 for h in lines_map.values() if h > 0)
        ftot = len(funcs_map)
        fcov = sum(1 for h in funcs_map.values() if h > 0)
        btot = len(br_map)
        bcov = sum(1 for h in br_map.values() if h > 0)
        missed_list = sorted(ln for ln, h in lines_map.items() if h == 0)
        merged_files[rel] = {
            "file": rel,
            "subsystem": sub,
            "lines": {"count": ltot, "covered": lcov, "percent": pct(lcov, ltot)},
            "functions": {"count": ftot, "covered": fcov, "percent": pct(fcov, ftot)},
            "branches": {"count": btot, "covered": bcov, "percent": pct(bcov, btot)},
            "missed_line_nums": missed_list,
        }

    for rel, info in sorted(merged_files.items()):
        sub = info["subsystem"]
        agg = subsystems.setdefault(sub, {
            "files": 0,
            "lines_cov": 0, "lines_tot": 0,
            "funcs_cov": 0, "funcs_tot": 0,
            "branches_cov": 0, "branches_tot": 0,
        })
        agg["files"] += 1
        agg["lines_cov"] += info["lines"]["covered"]
        agg["lines_tot"] += info["lines"]["count"]
        agg["funcs_cov"] += info["functions"]["covered"]
        agg["funcs_tot"] += info["functions"]["count"]
        agg["branches_cov"] += info["branches"]["covered"]
        agg["branches_tot"] += info["branches"]["count"]
        missed = info["lines"]["count"] - info["lines"]["covered"]
        files_list.append({**info, "missed_lines": missed})

    files_list.sort(key=lambda x: (-x["missed_lines"], x["file"]))
    return subsystems, files_list


def pct(cov: int, tot: int) -> float:
    return (cov / tot * 100.0) if tot else 100.0


def main() -> int:
    ap = argparse.ArgumentParser(description="K language unified coverage reporter and gap radar.")
    ap.add_argument("--build-dir", type=Path, help="Coverage build directory")
    ap.add_argument("--merge-lcov", type=Path, nargs="+",
                    help="Merge one or more LCOV files across OSes instead of reading --build-dir")
    ap.add_argument("--top-gaps", type=int, default=25, help="Show top N files by missed lines")
    ap.add_argument("--missed-ranges", type=int, default=0,
                    help="Also print exact missed line ranges for the top N gap files")
    ap.add_argument("--subsystem", default="all", help="Filter file list by subsystem prefix")
    ap.add_argument("--vscode", action="store_true", help="Also run VS Code extension coverage")
    ap.add_argument("--json-out", type=Path, help="Write machine-readable JSON summary")
    ap.add_argument("--lcov-out", type=Path, help="Write merged LCOV report across all objects")
    ap.add_argument("--enforce-min", type=float, default=0.0,
                    help="Fail if overall LLVM line coverage is below this percentage")
    ap.add_argument("--enforce-per-subsystem", type=float, default=0.0,
                    help="Require LLVM coverage for all six subsystems at this percentage or higher")
    ap.add_argument("--ratchet", type=Path,
                    help="Baseline summary.json; fail if any subsystem drops by more than 0.05 percentage points")
    args = ap.parse_args()

    if not args.build_dir and not args.merge_lcov:
        ap.error("specify either --build-dir or --merge-lcov")

    if args.merge_lcov:
        try:
            exported = merge_lcov_files(args.merge_lcov)
        except RuntimeError as e:
            print(f"ERROR: {e}", file=sys.stderr)
            return 1
        header_label = f"{len(args.merge_lcov)} merged LCOV inputs"
        build_dir = args.build_dir.resolve() if args.build_dir else None
    else:
        build_dir = args.build_dir.resolve()
        objects = collect_cov_objects(build_dir)
        exported = merge_and_export_llvm(build_dir, objects, None)
        header_label = f"{len(objects)} instrumented objects"

    subsystems, files_list = summarize_llvm(exported)
    if not any(a["lines_tot"] for a in subsystems.values()):
        print("ERROR: coverage report has no owned executable lines", file=sys.stderr)
        return 1
    if args.lcov_out is not None:
        write_lcov(exported, args.lcov_out)

    print(f"=== Unified Coverage Report ({header_label}) ===")
    print(f"{'Subsystem':20s} {'Files':>5s}  {'Lines':>17s}  {'Line %':>7s}  {'Func %':>7s}  {'Branch %':>8s}")
    print("-" * 74)
    tot_lc = tot_lt = tot_fc = tot_ft = tot_bc = tot_bt = 0
    for sub in sorted(subsystems):
        a = subsystems[sub]
        tot_lc += a["lines_cov"]; tot_lt += a["lines_tot"]
        tot_fc += a["funcs_cov"]; tot_ft += a["funcs_tot"]
        tot_bc += a["branches_cov"]; tot_bt += a["branches_tot"]
        print(f"{sub:20s} {a['files']:5d}  {a['lines_cov']:8d}/{a['lines_tot']:<8d}  "
              f"{pct(a['lines_cov'], a['lines_tot']):6.2f}%  "
              f"{pct(a['funcs_cov'], a['funcs_tot']):6.2f}%  "
              f"{pct(a['branches_cov'], a['branches_tot']):7.2f}%")
    print("-" * 74)
    overall_line = pct(tot_lc, tot_lt)
    print(f"{'TOTAL (LLVM)':20s} {len(files_list):5d}  {tot_lc:8d}/{tot_lt:<8d}  "
          f"{overall_line:6.2f}%  {pct(tot_fc, tot_ft):6.2f}%  {pct(tot_bc, tot_bt):7.2f}%")

    exempt, owned_loc, exempt_ratio = audit_unreachable_ratio()
    print(f"\nExemption audit: {exempt} / {owned_loc} lines ({exempt_ratio:.3f}%, cap < 0.500%)")

    spec = run_spec_audit()
    print(f"Spec citations : {spec['covered']} / {spec['total']} ({spec['percent']:.1f}%), "
          f"broken citations: {spec['broken_citations']}")

    vscode_res = None
    if args.vscode and build_dir is not None and (build_dir / "k").is_file():
        vscode_res = run_vscode_coverage(build_dir / "k")
        if vscode_res:
            print(f"VS Code JS     : reported {len(vscode_res['reported'])}/{len(vscode_res['owned_files'])} files; "
                  f"unloaded (0%): {vscode_res['unloaded_zero_files']}")
            for name, stats in sorted(vscode_res["reported"].items()):
                print(f"  vscode/src/{name:16s} line={stats['line_pct']:6.2f}%  branch={stats['branch_pct']:6.2f}%  func={stats['func_pct']:6.2f}%")

    filtered = [f for f in files_list if args.subsystem == "all" or f["subsystem"].startswith(args.subsystem)]
    if args.top_gaps > 0:
        print(f"\n=== Top {min(args.top_gaps, len(filtered))} Uncovered Files ({args.subsystem}) ===")
        print(f"{'File':46s} {'Sub':16s} {'Missed':>6s} {'Lines':>11s} {'Line %':>7s} {'Br %':>7s}")
        for idx, f in enumerate(filtered[:args.top_gaps]):
            lp = f["lines"]["percent"]
            bp = f["branches"]["percent"] if f["branches"]["count"] else 100.0
            print(f"{f['file']:46s} {f['subsystem']:16s} {f['missed_lines']:6d} "
                  f"{f['lines']['covered']:5d}/{f['lines']['count']:<5d} {lp:6.2f}% {bp:6.2f}%")
            if idx < args.missed_ranges and f["missed_lines"] > 0:
                ranges = format_line_ranges(f.get("missed_line_nums", []))
                if ranges:
                    print(f"    missed: {', '.join(ranges)}")

    summary = {
        "overall_line_percent": round(overall_line, 2),
        "overall_func_percent": round(pct(tot_fc, tot_ft), 2),
        "overall_branch_percent": round(pct(tot_bc, tot_bt), 2),
        "subsystems": subsystems,
        "exemption_audit": {"exempt": exempt, "total_loc": owned_loc, "percent": round(exempt_ratio, 4)},
        "spec_audit": spec,
        "vscode": vscode_res,
        "top_gaps": [
            {"file": f["file"], "subsystem": f["subsystem"],
             "missed_lines": f["missed_lines"], "line_percent": round(f["lines"]["percent"], 2)}
            for f in filtered[:50]
        ],
    }
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    failed = False
    if exempt_ratio >= 0.5:
        print(f"ERROR: exemption ratio {exempt_ratio:.3f}% exceeds 0.5% cap", file=sys.stderr)
        failed = True
    if args.enforce_min > 0 and overall_line < args.enforce_min:
        print(f"ERROR: overall line coverage {overall_line:.2f}% < {args.enforce_min:.2f}%", file=sys.stderr)
        failed = True
    if args.enforce_per_subsystem > 0:
        for sub in LLVM_SUBSYSTEMS:
            a = subsystems.get(sub)
            if not a or not a["lines_tot"]:
                print(f"ERROR: subsystem {sub} has no executable line coverage data", file=sys.stderr)
                failed = True
                continue
            sp = pct(a["lines_cov"], a["lines_tot"])
            if sp < args.enforce_per_subsystem:
                print(f"ERROR: subsystem {sub} line coverage {sp:.2f}% < {args.enforce_per_subsystem:.2f}%",
                      file=sys.stderr)
                failed = True
    if args.ratchet:
        base = json.loads(args.ratchet.read_text(encoding="utf-8"))
        base_subs = base.get("subsystems", {})
        for sub, binfo in sorted(base_subs.items()):
            bp = pct(binfo.get("lines_cov", 0), binfo.get("lines_tot", 0))
            if sub not in subsystems:
                print(f"ERROR: ratchet subsystem {sub} missing from current report", file=sys.stderr)
                failed = True
                continue
            cur = pct(subsystems[sub]["lines_cov"], subsystems[sub]["lines_tot"])
            if cur + 0.05 < bp:
                print(f"ERROR: ratchet regression in {sub}: {cur:.2f}% < baseline {bp:.2f}% (-{bp - cur:.2f}pp)",
                      file=sys.stderr)
                failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
