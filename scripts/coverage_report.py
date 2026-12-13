#!/usr/bin/env python3
"""Unified first-principles coverage orchestrator, gap radar, and CI ratchet gate.

Collects and summarizes source-based coverage across all K repository subsystems:
  S1/S2: src/ (core compiler, LSP, DAP, driver, formatter, packages, cache)
  S3:    src/runtime/ (JIT + native release/debug k_runtime.o + standalone tests)
  S4:    extensions/cordis/ (standalone, integrated, CPython, QuickJS/TS, ONNX)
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
        "extensions/cordis/k-cordis-ts", "extensions/cordis/k_cordis_lsp_test",
        "extensions/cordis/k_cordis_host_test",
        "extensions/cordis/k_cordis_static_test", "extensions/cordis/k_cordis_native_test",
        "extensions/cordis/k_cordis_unit_test", "extensions/cordis/k-inference-supervisor",
    ]
    candidates = [build_dir / f"{name}{ext}" for name in base_names for ext in ("", ".exe")]
    for p in candidates:
        if p.is_file():
            objs.append(p)
    ext_dir = build_dir / "extensions" / "cordis"
    if ext_dir.is_dir():
        for pat in ("libk_cordis_*.so", "libk_cordis_*.dylib", "k_cordis_*.dll"):
            for p in sorted(ext_dir.glob(pat)):
                if any(k in p.name for k in ("_test_", "_value_", "_fixture", "_app_", "_quickjs")):
                    continue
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
    if rel.startswith("src/k/"):
        return None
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
        if rel.endswith(("cordis_lsp_test.cpp", "cordis_lsp_test.k")):
            return None
        return "S4:cordis"
    if rel.startswith("stdlib/") and rel.endswith(".k"):
        return "S5:stdlib_k"
    if (rel.startswith("packages/gfx/src/") or rel.startswith("packages/physics/src/")
            or (rel.startswith("packages/") and rel.endswith(".k"))):
        if rel.endswith("ui_nuklear.c"):
            return None
        return "S6:packages"
    return None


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

    with ThreadPoolExecutor(max_workers=min(4, max(1, len(ordered)))) as pool:
        for obj, stdout in pool.map(export_one, ordered):
            if not stdout:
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
        write_lcov(merged, None, lcov_out)

    return merged


def write_lcov(merged: dict[str, dict], k_counts: dict[str, dict[int, int]] | None, lcov_out: Path) -> None:
    """Write merged LCOV data (including `.k` source counts when provided)."""
    combined: dict[str, dict] = {
        rel: {
            "lines": dict(rec["lines"]),
            "funcs": dict(rec["funcs"]),
            "branches": dict(rec["branches"]),
        }
        for rel, rec in merged.items()
    }
    if k_counts:
        for rel, line_map in k_counts.items():
            if not classify_file(rel) or not line_map:
                continue
            rec = combined.setdefault(rel, {"lines": {}, "funcs": {}, "branches": {}})
            for ln, hits in line_map.items():
                if ln not in rec["lines"] or hits > rec["lines"][ln]:
                    rec["lines"][ln] = hits
    out_lines: list[str] = []
    for rel, rec in sorted(combined.items()):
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


def collect_k_source_coverage(build_dir: Path) -> dict[str, dict[int, int]]:
    """Map Clang C-level line counts from `k build --coverage` binaries back to
    original `.k` files via `#line <n> "<file.k>"` directives in generated C."""
    profdata = build_dir / "merged.profdata"
    if not profdata.is_file():
        return {}
    bins: list[Path] = []
    k_bins = build_dir / "k-bins"
    if k_bins.is_dir():
        bins.extend(p for p in sorted(k_bins.iterdir()) if _is_cov_bin(p))
    ext_dir = build_dir / "extensions" / "cordis"
    if ext_dir.is_dir():
        for o in collect_cov_objects(build_dir):
            if ext_dir in o.parents:
                bins.append(o)
    if not bins:
        return {}
    llvm_cov = find_llvm_tool("llvm-cov")
    repo_prefix = str(REPO.resolve()).replace("\\", "/") + "/"
    line_re = re.compile(r'^#line\s+(\d+)\s+"([^"]+)"')
    k_counts: dict[str, dict[int, int]] = {}
    c_line_maps: dict[str, dict[int, tuple[str, int]]] = {}

    def get_c_to_k_map(c_path: str) -> dict[int, tuple[str, int]]:
        if c_path in c_line_maps:
            return c_line_maps[c_path]
        mapping: dict[int, tuple[str, int]] = {}
        p = Path(c_path)
        if p.is_file():
            cur_file: str | None = None
            cur_k_line = 0
            for idx, raw in enumerate(p.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
                m = line_re.match(raw)
                if m:
                    ln = int(m.group(1))
                    raw_fn = m.group(2)
                    rel = _strip_repo_prefix(raw_fn, repo_prefix)
                    if rel is None:
                        norm = raw_fn.replace("\\\\", "/").replace("\\", "/")
                        rel = norm if norm.endswith(".k") and classify_file(norm) else None
                    if rel is not None and rel.endswith(".k"):
                        cur_file = rel
                        cur_k_line = ln
                    else:
                        cur_file = None
                elif cur_file is not None:
                    mapping[idx] = (cur_file, cur_k_line)
        c_line_maps[c_path] = mapping
        return mapping

    def export_json(obj: Path) -> str:
        res = run_cmd([*llvm_cov, "export", "-skip-expansions", "-skip-functions",
                       str(obj), f"-instr-profile={profdata}"],
                      capture=True, check=False)
        return res.stdout if res.returncode == 0 else ""

    with ThreadPoolExecutor(max_workers=min(4, max(1, len(bins)))) as pool:
        for stdout in pool.map(export_json, bins):
            if not stdout.strip():
                continue
            data = json.loads(stdout)
            for d in data.get("data", []):
                for f in d.get("files", []):
                    c_path = f["filename"]
                    if not c_path.endswith(".c") or Path(c_path).name == "k_runtime.c":
                        continue
                    cmap = get_c_to_k_map(c_path)
                    if not cmap:
                        continue
                    segs = f.get("segments", [])
                    # First record every executable C line's execution status accurately:
                    # a `.k` line is covered iff at least one non-gap segment on it ran (>0),
                    # and uncovered if all executable segments mapped to it have count == 0.
                    for i, seg in enumerate(segs):
                        line, _col, count, has_count, _is_entry = seg[:5]
                        is_gap = seg[5] if len(seg) > 5 else False
                        if not has_count or is_gap:
                            continue
                        next_line = segs[i + 1][0] if i + 1 < len(segs) else line
                        end_excl = next_line if next_line > line else line + 1
                        for c_ln in range(line, end_excl):
                            hit = cmap.get(c_ln)
                            if hit is None:
                                continue
                            k_rel, k_ln = hit
                            sub = classify_file(k_rel)
                            if sub not in {"S4:cordis", "S5:stdlib_k", "S6:packages"}:
                                continue
                            file_map = k_counts.setdefault(k_rel, {})
                            if k_ln not in file_map:
                                file_map[k_ln] = count
                            elif count > file_map[k_ln]:
                                file_map[k_ln] = count
    return k_counts


def summarize_llvm(merged_lcov: dict, k_counts: dict[str, dict[int, int]] | None = None) -> tuple[dict[str, dict], list[dict]]:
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

    if k_counts:
        for rel, line_map in sorted(k_counts.items()):
            sub = classify_file(rel)
            if not sub or not line_map:
                continue
            tot = len(line_map)
            cov = sum(1 for c in line_map.values() if c > 0)
            missed_list = sorted(ln for ln, c in line_map.items() if c == 0)
            merged_files[rel] = {
                "file": rel,
                "subsystem": sub,
                "lines": {"count": tot, "covered": cov, "percent": pct(cov, tot)},
                "functions": {"count": 0, "covered": 0, "percent": 100.0},
                "branches": {"count": 0, "covered": 0, "percent": 100.0},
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
        k_counts: dict[str, dict[int, int]] = {}
        header_label = f"{len(args.merge_lcov)} merged LCOV inputs"
        build_dir = args.build_dir.resolve() if args.build_dir else None
    else:
        build_dir = args.build_dir.resolve()
        objects = collect_cov_objects(build_dir)
        exported = merge_and_export_llvm(build_dir, objects, None)
        k_counts = collect_k_source_coverage(build_dir)
        header_label = f"{len(objects)} instrumented objects"

    subsystems, files_list = summarize_llvm(exported, k_counts)
    if not any(a["lines_tot"] for a in subsystems.values()):
        print("ERROR: coverage report has no owned executable lines", file=sys.stderr)
        return 1
    if args.lcov_out is not None:
        write_lcov(exported, k_counts, args.lcov_out)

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
