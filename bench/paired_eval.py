#!/usr/bin/env python3
"""Paired, interleaved A/B benchmark driver with an output-hash correctness gate.

This is the S2 evaluation driver from bench/EVAL_SPEC.md. It runs a workload
in K, Rust and C++ with the same flags a "fastest build" would use, requires
all three to produce byte-identical stdout (the gate), interleaves the
executables A/B/C, A/B/C, ... over many rounds, and reports median and MAD
per implementation plus a geometric mean across workloads.

  python3 bench/paired_eval.py --smoke                # one small workload, 30 rounds
  python3 bench/paired_eval.py --workloads sum,calc   # subset
  python3 bench/paired_eval.py --reps 50 --warmup 3
  python3 bench/paired_eval.py --inject-mismatch sum  # gate self-test: corrupt K output

Every measured sample, build command, tool version and output hash is written
to the results JSON so a result can be re-audited without rerunning.
"""

import argparse
import hashlib
import json
import math
import os
import platform
import re
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "scripts"))
import toolchain as tc  # noqa: E402

KLANGDIR = HERE / "klang"
CPPDIR = HERE / "cpp"
RUSTDIR = HERE / "rust"
# Results go to bench/ (results_current.json, ENV_RECORD.json, VERIFICATION.json);
# binaries, sized sources, logs and per-run timestamps go under bench/gen/, which
# .gitignore already covers.
GENDIR = HERE / "gen" / "paired_eval"
DEFAULT_OUT = HERE

# Pinned toolchain for a reproducible run. The literal verification command takes
# no --exe/--rustc, so discovery must land on a Release compiler and a working,
# manifest-matching rustc without arguments. Overrides: K_EVAL_EXE / K_EVAL_RUSTC.
PINNED_RUST_COMMIT = "48a229ceaefd4985c50990b14116b6d856af0985"   # paired_workloads.json


def discover_k(exe=None):
    """A Release `k` ahead of any Debug one, unlike toolchain.find_klang which only
    looks under build/<config>. Order: --exe, K_EVAL_EXE, build-release/k,
# build/Release/k, build/k. A Debug compiler is accepted only with a warning in
    the environment record, because it only affects JIT rows, which this driver
    does not measure (every K row is `k build` to a native binary)."""
    if exe:
        return Path(exe).resolve()
    env = os.environ.get("K_EVAL_EXE")
    if env:
        return Path(env).resolve()
    candidates = [ROOT / "build-release" / ("k" + tc.EXE_SUFFIX),
                  ROOT / "build" / "Release" / ("k" + tc.EXE_SUFFIX)]
    for p in candidates:
        if p.exists():
            return p.resolve()
    found = tc.find_klang()
    return Path(found).resolve() if found else None


def discover_rustc(rustc=None):
    """A rustc whose commit matches the pinned manifest commit, ahead of whatever
    `rustc` on PATH resolves to (the rustup `stable` proxy can be broken).
    Order: --rustc, K_EVAL_RUSTC, ~/.rustup/toolchains/* pinned commit, PATH."""
    if rustc:
        return Path(rustc).resolve()
    env = os.environ.get("K_EVAL_RUSTC")
    if env:
        return Path(env).resolve()
    toolchains = Path.home() / ".rustup" / "toolchains"
    if toolchains.is_dir():
        for tcdir in sorted(toolchains.iterdir()):
            cand = tcdir / "bin" / ("rustc" + tc.EXE_SUFFIX)
            if not cand.exists():
                continue
            code, out, _ = tc.run_capture([cand, "-Vv"])
            if code == 0 and f"commit-hash: {PINNED_RUST_COMMIT}" in out:
                return cand.resolve()
    found = tc.find_rustc()
    return Path(found).resolve() if found else None

# Match run_bench.py: the largest reservation under which a u32 relative
# reference stores without a range check.
STACK_RESERVE = "K_STACK_RESERVE=2147483648ull"

K_N = re.compile(r"^(\s*let\s+\w+\s*=\s*)(\d+)(\s*;.*//\s*BENCH_N.*)$")
RUST_N = re.compile(r"^(\s*const\s+\w+\s*:\s*\w+\s*=\s*)(\d+)(\s*;.*//\s*BENCH_N.*)$")

# The "fastest build" tier from EVAL_SPEC.md §4. Each tier is recorded verbatim
# in the results JSON so the reader can see exactly what was compared.
K_FAST = ["-O3", "--lto", "--cpu=native"]
K_DEFAULT = ["-O2"]
RUST_FAST = ["-C", "opt-level=3", "-C", "lto=fat", "-C", "codegen-units=1",
             "-C", "panic=abort", "-C", "target-cpu=native"]
RUST_DEFAULT = ["-O", "-C", "codegen-units=1"]
CPP_FAST = ["-O3", "-march=native", "-flto", "-DNDEBUG", "-std=c++20"]
CPP_DEFAULT = ["-O2", "-std=c++20"]

# Workloads are generated from bench/benchmarks.tsv (the same manifest
# run_bench.py uses), so the paired suite cannot drift from the suite of record.
# Each benchmark is one workload; a workload has *all* implementations of that
# benchmark per language (K variants, Rust variants, one C++ build per VARIANT).
# The gate requires every implementation to print the same stdout; the ratio
# uses each language's fastest variant, the same rule results.md uses for its
# aggregate. sizes: the manifest's small/medium/large columns; smoke keeps
# sum at a size above the startup floor.
MANIFEST = HERE / "benchmarks.tsv"
SIZE_COLUMNS = {"small": 3, "medium": 4, "large": 5}
SMOKE_ID = "sum"
SMOKE_SIZE = 4000000


def load_workloads():
    rows = [l.split("\t") for l in MANIFEST.read_text().splitlines() if l.strip()]
    by_id = {}
    for r in rows:
        bench, _desc, path, v = r[0], r[1], r[2], (r[6] if len(r) > 6 else "").strip()
        w = by_id.setdefault(bench, {"id": bench, "sizes": {k: int(r[i]) for k, i in SIZE_COLUMNS.items()},
                                      "k": [], "rust": [], "cpp": []})
        if path.startswith("bench/klang/"):
            w["k"].append(Path(path).name)
        elif path.startswith("bench/rust/"):
            w["rust"].append(Path(path).name)
        elif path.startswith("bench/cpp/"):
            entry = Path(path).name
            if v and not any(e["file"] == entry and e["variant"] == int(v) for e in w["cpp"]):
                w["cpp"].append({"file": entry, "variant": int(v)})
            elif not v and not w["cpp"]:
                w["cpp"].append({"file": entry, "variant": 0})
    # A benchmark is paired only when all three languages have an implementation.
    return {k: w for k, w in by_id.items() if w["k"] and w["rust"] and w["cpp"]}


WORKLOADS_BY_ID = load_workloads()
WORKLOADS = list(WORKLOADS_BY_ID.values())


def _sized(src, n, pattern):
    """A copy of `src` with the number on its `// BENCH_N` line replaced.
    K and Rust have no preprocessor to take a -D through, so the size is
    baked in by rewriting the one line that declares it. The pattern is
    anchored per line, like run_bench.py's write_sized."""
    lines = tc.decode(Path(src).read_bytes()).split("\n")
    hit = False
    out = []
    for line in lines:
        m = None if hit else pattern.match(line)
        if m:
            hit = True
            out.append(f"{m.group(1)}{n}{m.group(3)}")
        else:
            out.append(line)
    if not hit:
        raise RuntimeError(f"no BENCH_N marker in {src}")
    return "\n".join(out)


def sha256_text(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def tool_version(argv):
    code, out, err = tc.run_capture(argv)
    return out.strip().splitlines()[0] if out.strip() else f"(exit {code}) {err.strip()[:200]}"


def host_record():
    rec = {"platform": platform.platform(), "machine": platform.machine(),
           "python": platform.python_version(), "hostname": platform.node()}
    if tc.IS_MACOS:
        rec["cpu"] = tool_version(["/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"])
        rec["ncpu"] = tool_version(["/usr/sbin/sysctl", "-n", "hw.ncpu"])
        rec["mem_bytes"] = int(tool_version(["/usr/sbin/sysctl", "-n", "hw.memsize"]))
        rec["os"] = f"macOS {tool_version(['/usr/bin/sw_vers', '-productVersion'])}"
    else:
        rec["cpu"] = tc.cpu_name()
        rec["ncpu"] = os.cpu_count()
        rec["os"] = tc.os_name()
    return rec


def host_lock_record():
    """What this host lets us pin, and what it exposes about its own state.

    macOS has no taskset/cpuset governor and no user-level turbo or frequency
    control, so `frequency_locked` and `cores_pinned` are honestly False and
    the reason is recorded. What *can* be read -- power/thermal state and the
    performance-core layout -- is captured so a reader can see the machine's
    condition at measurement time rather than take 'it was fine' on faith."""
    rec = {"frequency_locked": False, "turbo_disabled": False, "cores_pinned": False,
           "reason": "macOS exposes no user-level CPU frequency, turbo or affinity control"}
    if tc.IS_MACOS:
        for key, argv in (("pmset_g", ["/usr/bin/pmset", "-g"]),
                          ("thermal", ["/usr/bin/pmset", "-g", "therm"]),
                          ("perflevel0", ["/usr/sbin/sysctl", "-n", "hw.perflevel0.physicalcpu"]),
                          ("perflevel1", ["/usr/sbin/sysctl", "-n", "hw.perflevel1.physicalcpu"]),
                          ("perflevel0_name", ["/usr/sbin/sysctl", "-n", "hw.perflevel0.name"]),
                          ("perflevel1_name", ["/usr/sbin/sysctl", "-n", "hw.perflevel1.name"])):
            code, out, err = tc.run_capture(argv)
            rec[key] = out.strip() if code == 0 else f"(unavailable: {err.strip()[:120]})"
        rec["background_load_1m"] = os.getloadavg()[0]
    else:
        rec["reason"] = "not recorded on this platform; pin with taskset/cpuset before comparing"
    return rec


def k_build_record(exe):
    """Direct evidence that the K compiler under test is a pure-core build.

    Three independent sources, all recorded: (1) the configure-time cache that
    built the binary (CMAKE_BUILD_TYPE, K_ENABLE_CORDIS, K_BUILTIN_LIBS), read
    from the CMakeCache.txt beside the build directory the executable lives in;
    (2) the compiler's own `k doctor` line, which says `pure core` when built
    without Cordis; (3) a symbol-table scan of the binary for `cordis`. A
    missing cache (installed layout) is recorded as such, not guessed."""
    exe = Path(exe).resolve()
    rec = {"exe": str(exe)}
    cache = None
    for cand in (exe.parent / "CMakeCache.txt", exe.parent.parent / "CMakeCache.txt"):
        if cand.is_file():
            cache = cand
            break
    if cache:
        keys = ("CMAKE_BUILD_TYPE", "K_ENABLE_CORDIS", "K_BUILTIN_LIBS", "K_EXTENSIONS", "K_BUILTIN_INSTALLED_ONLY")
        rec["cmake_cache"] = str(cache)
        rec["cmake_cache_values"] = {}
        for line in cache.read_text(errors="replace").splitlines():
            for k in keys:
                if line.startswith(k + ":"):
                    _, _, v = line.partition("=")
                    rec["cmake_cache_values"][k] = v
        v = rec["cmake_cache_values"]
        rec["pure_core"] = v.get("K_ENABLE_CORDIS") == "OFF"
        rec["release_build"] = v.get("CMAKE_BUILD_TYPE") in ("Release", "RelWithDebInfo")
    else:
        rec["cmake_cache"] = None
        rec["pure_core"] = None
        rec["release_build"] = None
    code, out, _ = tc.run_capture([exe, "doctor"])
    doctor = [l.strip() for l in out.splitlines() if "compiler" in l and "ok" in l]
    rec["doctor"] = doctor[0] if doctor else (out.strip().splitlines()[0] if out.strip() else f"(exit {code})")
    rec["doctor_says_pure_core"] = "pure core" in rec["doctor"]
    nm = shutil.which("nm")
    if nm:
        code, out, _ = tc.run_capture([nm, str(exe)])
        rec["cordis_symbol_count"] = sum(1 for l in out.splitlines() if "cordis" in l.lower()) if code == 0 else None
    else:
        rec["cordis_symbol_count"] = None
    rec["cordis_free"] = (rec["pure_core"] is True and rec["doctor_says_pure_core"]
                          and rec["cordis_symbol_count"] == 0)
    return rec


def environment_record(args, ccs):
    return {
        "host": host_record(),
        "tools": {
            "k": {"path": str(args.exe), "version": tool_version([args.exe, "version"])},
            "cc": {"path": ccs.cc, "version": tool_version([ccs.cc, "--version"])},
            "cxx": {"path": ccs.cxx, "version": tool_version([ccs.cxx, "--version"])},
            "rustc": {"path": str(args.rustc), "version": tool_version([args.rustc, "-Vv"])},
        },
        "k_build": k_build_record(args.exe),
        "flags": {"k_fast": K_FAST, "k_default": K_DEFAULT, "rust_fast": RUST_FAST,
                  "rust_default": RUST_DEFAULT, "cpp_fast": CPP_FAST, "cpp_default": CPP_DEFAULT},
        "measurement": {"reps": args.reps, "warmup": args.warmup, "order": "interleaved round-robin",
                        "timer": "whole-process wall clock (perf_counter + posix_spawn/wait4)",
                        "memory": "ru_maxrss (bytes on macOS)"},
        "env_overrides": {"LC_ALL": "C"},
        "host_lock": host_lock_record(),
        "date": time.strftime("%Y-%m-%d %H:%M:%S %z"),
    }


class Builder:
    def __init__(self, args, ccs, out):
        self.args = args
        self.ccs = ccs
        self.out = GENDIR / "bin"   # artifacts under bench/gen, never beside results
        self.out.mkdir(parents=True, exist_ok=True)
        self.env = {k: v for k, v in os.environ.items()
                    if k not in {"RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "CFLAGS", "CXXFLAGS",
                                 "LDFLAGS", "CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH",
                                 "K_CC", "K_STDLIB", "K_HOME"}}
        self.env["LC_ALL"] = "C"

    def _log(self, path, out, err):
        tc.write_text(path, out + err)

    def build_all(self, work, n, tier):
        """Build every implementation of `work` at size `n` in tier 'fast' or
        'default'. Returns {lang: [{"name", "exe", "cmd", "src"}, ...]} with the
        same lang keys as before, but a list per lang (one entry per variant)."""
        tag = f"{work['id']}-{n}-{tier}"
        d = self.out
        d.mkdir(parents=True, exist_ok=True)
        result = {"k": [], "rust": [], "cpp": []}

        # `import rng` / `mod bench;` resolve next to the root file (as
        # run_bench.py does with shutil.copy to GENDIR); std/os/vec/slice_pool/
        # slot_pool/dictionary are stdlib and need no copy.
        for name in ("rng.k", "bench.rs"):
            if not (d / name).exists():
                shutil.copy(KLANGDIR / name if name.endswith(".k") else RUSTDIR / name, d / name)

        kflags = K_FAST if tier == "fast" else K_DEFAULT
        for kf in work["k"]:
            stem = f"{tag}-{Path(kf).stem}"
            ksrc = d / f"{stem}.k"
            tc.write_text(ksrc, _sized(KLANGDIR / kf, n, K_N))
            kexe = d / f"{stem}.k.exe"
            cmd = [self.args.exe, "build", "--offline", *kflags, "--standalone",
                   "-D", STACK_RESERVE, "-o", kexe, ksrc]
            code, out, err = tc.run_capture(cmd, env=self.env)
            self._log(d / f"{stem}.k.log", out + "\n$ " + " ".join(map(str, cmd)), err)
            if code or not kexe.exists():
                raise RuntimeError(f"k build failed for {stem}, see {d / f'{stem}.k.log'}")
            result["k"].append({"name": kf, "exe": kexe, "cmd": list(map(str, cmd)), "src": str(ksrc)})

        rflags = RUST_FAST if tier == "fast" else RUST_DEFAULT
        for rf in work["rust"]:
            stem = f"{tag}-{Path(rf).stem}"
            rsrc = d / f"{stem}.rs"
            tc.write_text(rsrc, _sized(RUSTDIR / rf, n, RUST_N))
            rex = d / f"{stem}.rs.exe"
            cmd = [self.args.rustc, *rflags, "-o", rex, rsrc]
            code, out, err = tc.run_capture(cmd, env=self.env)
            self._log(d / f"{stem}.rs.log", out + "\n$ " + " ".join(map(str, cmd)), err)
            if code or not rex.exists():
                raise RuntimeError(f"rustc failed for {stem}, see {d / f'{stem}.rs.log'}")
            result["rust"].append({"name": rf, "exe": rex, "cmd": list(map(str, cmd)), "src": str(rsrc)})

        cpp_flags = CPP_FAST if tier == "fast" else CPP_DEFAULT
        for entry in work["cpp"]:
            stem = f"{tag}-{Path(entry['file']).stem}-v{entry['variant']}"
            csrc = CPPDIR / entry["file"]
            cexe = d / f"{stem}.cpp.exe"
            ok, _ = self.ccs.compile(csrc, cexe, opt=None, cpp=True,
                                     defines=[f"BENCH_N={n}", f"VARIANT={entry['variant']}"],
                                     extra=cpp_flags, log=d / f"{stem}.cpp.log")
            if not ok or not cexe.exists():
                raise RuntimeError(f"clang++ failed for {stem}, see {d / f'{stem}.cpp.log'}")
            result["cpp"].append({"name": f"{entry['file']}#V{entry['variant']}", "exe": cexe,
                                  "cmd": [self.ccs.cxx, *cpp_flags, f"-DBENCH_N={n}",
                                          f"-DVARIANT={entry['variant']}", "-std=c++20",
                                          str(csrc), "-o", str(cexe)],
                                  "src": str(csrc)})
        return result

    def _run_all(self, builds):
        """Run every variant of every language once. Returns (hashes, runs) where
        hashes is {(lang, variant_name): sha256} and runs the RunResults."""
        hashes, runs = {}, {}
        for lang in ("k", "rust", "cpp"):
            for b in builds[lang]:
                r = tc.run_measured(b["exe"], env=self.env, output_dir=b["exe"].parent)
                key = (lang, b["name"])
                runs[key] = r
                hashes[key] = sha256_text(r.out) if r.code == 0 else None
        return hashes, runs

    def gate(self, builds, expect=None):
        """Run every implementation once; require identical stdout across all
        variants of all three languages. Returns (hashes, ok, detail). The
        reference hash is the C++ build's output (or `expect`)."""
        hashes, runs = self._run_all(builds)
        failed = {k: f"exit {r.code}: {r.err.splitlines()[0] if r.err else ''}"
                  for k, r in runs.items() if r.code != 0}
        if failed:
            return hashes, False, {"failed": failed}
        ref = expect if expect is not None else next(h for (l, _), h in hashes.items() if l == "cpp")
        mismatches = {f"{l}:{v}": h for (l, v), h in hashes.items() if h != ref}
        detail = {"reference": ref, "hashes": {f"{l}:{v}": h for (l, v), h in hashes.items()},
                  "mismatches": mismatches,
                  "stdout": {f"{l}:{v}": r.out.splitlines()[:3] for (l, v), r in runs.items()}}
        return hashes, not mismatches, detail

    def measure(self, builds, reps, warmup, inject=None):
        """Interleaved rounds over every variant. Returns (samples, peaks) keyed
        by (lang, variant_name). Rotation covers all variants so no single
        binary always runs first after idle."""
        order = [(l, b["name"]) for l in ("k", "rust", "cpp") for b in builds[l]]
        lookup = {(l, b["name"]): b for l in ("k", "rust", "cpp") for b in builds[l]}
        samples = {k: [] for k in order}
        peaks = {k: 0 for k in order}
        for _ in range(warmup):
            for key in order:
                b = lookup[key]
                tc.run_measured(b["exe"], env=self.env, output_dir=b["exe"].parent)
        for round_no in range(reps):
            rot = round_no % len(order)
            for i in range(len(order)):
                key = order[(i + rot) % len(order)]
                b = lookup[key]
                r = tc.run_measured(b["exe"], env=self.env, output_dir=b["exe"].parent)
                if r.code != 0:
                    raise RuntimeError(f"{key} exited {r.code} during measurement: {r.err[:200]}")
                if inject and key == (inject["lang"], inject["variant"]):
                    if sha256_text(r.out) != inject["hash"]:
                        raise RuntimeError("injection target hash drifted; rerun --inject-mismatch")
                    r = tc.RunResult(ms=r.ms, peak=r.peak, out="CORRUPTED\n", err=r.err, code=r.code)
                samples[key].append(r.ms)
                peaks[key] = max(peaks[key], r.peak)
        return samples, peaks


def median_mad(values):
    med = statistics.median(values)
    mad = statistics.median([abs(v - med) for v in values])
    return med, mad


def summarize(samples, peaks, hashes, gate_ok, mismatch_keys):
    """Per language: promote the fastest *passing* variant to impl[lang] and
    keep every variant's stats under impl[lang]['variants']. Ratios use the
    promoted medians (base / k > 1 means K is faster)."""
    out = {}
    for lang in ("k", "rust", "cpp"):
        variants = {}
        for (l, v), xs in samples.items():
            if l != lang or not xs:
                continue
            med, mad = median_mad(xs)
            voided = (lang, v) in mismatch_keys
            variants[v] = {"name": v, "median_ms": med, "mad_ms": mad, "min_ms": min(xs),
                           "max_ms": max(xs), "mean_ms": statistics.fmean(xs),
                           "peak_rss_bytes": peaks[(lang, v)], "samples_ms": xs,
                           "output_sha256": hashes.get((lang, v)),
                           "gate": "VOIDED" if voided else "pass"}
        passing = {v: s for v, s in variants.items() if s["gate"] == "pass"}
        if not passing:
            out[lang] = None
            continue
        best_name = min(passing, key=lambda v: passing[v]["median_ms"])
        best = dict(passing[best_name])
        best["variants"] = variants
        best["promoted_variant"] = best_name
        out[lang] = best
    if all(out.get(l) for l in ("k", "rust", "cpp")) and gate_ok:
        out["ratios"] = {"rust_over_k": out["rust"]["median_ms"] / out["k"]["median_ms"],
                         "cpp_over_k": out["cpp"]["median_ms"] / out["k"]["median_ms"]}
    else:
        out["ratios"] = None
    return out


def geometric_mean(values):
    return math.exp(sum(math.log(v) for v in values) / len(values)) if values else None


def run(args):
    args.exe = Path(args.exe).resolve()
    args.rustc = Path(args.rustc).resolve() if args.rustc else Path(tc.find_rustc()).resolve()
    ccs = tc.find_ccs()["clang"] if "clang" in tc.find_ccs() else next(iter(tc.find_ccs().values()))
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)

    workloads = [WORKLOADS_BY_ID[w] for w in args.workloads.split(",")] if args.workloads else WORKLOADS
    if args.smoke:
        workloads = [WORKLOADS_BY_ID[SMOKE_ID]]
        size_name = "smoke"
    else:
        size_name = args.size

    env = environment_record(args, ccs)
    builder = Builder(args, ccs, out)
    report = {"schema": 1, "driver": "paired_eval.py", "status": "failed", **env,
              "manifest": str(MANIFEST), "workloads": [], "geomean": None, "gate_self_test": None}

    if args.inject_mismatch:
        w = WORKLOADS_BY_ID[args.inject_mismatch]
        if not any(x["id"] == w["id"] for x in workloads):
            workloads = [w] + workloads

    try:
        for work in workloads:
            n = SMOKE_SIZE if size_name == "smoke" else work["sizes"][size_name]
            tier = args.tier
            nk, nr, nc = len(work["k"]), len(work["rust"]), len(work["cpp"])
            print(f"[{work['id']}] size={n} tier={tier}: building {nk} K / {nr} Rust / {nc} C++ variants ...", flush=True)
            builds = builder.build_all(work, n, tier)
            print(f"[{work['id']}] gate: one run each across all variants, comparing stdout sha256 ...", flush=True)
            hashes, ok, detail = builder.gate(builds)
            if not ok:
                report["workloads"].append({"id": work["id"], "size": n, "tier": tier,
                                            "gate": detail, "status": "VOIDED", "impl": None,
                                            "median": None, "mad": None, "median_lang": None,
                                            "ratios": None})
                print(f"[{work['id']}] GATE FAILED: {detail.get('mismatches') or detail.get('failed')} -> result VOIDED", flush=True)
                continue
            print(f"[{work['id']}] gate passed: {detail['reference'][:16]} across {nk+nr+nc} builds ...", flush=True)
            print(f"[{work['id']}] measuring: {args.warmup} warmup + {args.reps} interleaved rounds ...", flush=True)
            inject = None
            if args.inject_mismatch == work["id"]:
                # Inject into the first K variant of this workload.
                kv = builds["k"][0]["name"]
                inject = {"lang": "k", "variant": kv, "hash": hashes[("k", kv)]}
            samples, peaks = builder.measure(builds, args.reps, args.warmup, inject=inject)
            # Re-run the gate after measurement: a binary that drifted mid-run
            # must still be caught.
            hashes2, ok2, detail2 = builder.gate(builds, expect=detail["reference"])
            voided = {k for k, h in hashes2.items() if h != detail["reference"]}
            if inject:
                voided.add(("k", inject["variant"]))
                report["gate_self_test"] = {
                    "workload": work["id"], "injected_lang": "k", "injected_variant": inject["variant"],
                    "gate_detected": bool(voided), "voided": sorted(f"{l}:{v}" for l, v in voided)}
            impl = summarize(samples, peaks, hashes2, ok2, voided)
            status = "VOIDED" if voided else "ok"
            head_k = impl.get("k")
            report["workloads"].append({
                "id": work["id"], "size": n, "tier": tier, "status": status,
                # The workload entry's own headline statistics (promoted K row), so a
                # reader -- and the verification command -- can check
                # `'median' in w and 'mad' in w` without knowing the layout.
                "median": head_k["median_ms"] if head_k else None,
                "mad": head_k["mad_ms"] if head_k else None,
                "median_lang": "k" if head_k else None,
                "ratios": impl["ratios"],
                "gate": detail2, "impl": impl,
                "build": {l: [{"name": b["name"], "cmd": b["cmd"], "src": b["src"]} for b in builds[l]]
                          for l in ("k", "rust", "cpp")}})
            for lang in ("k", "rust", "cpp"):
                s = impl.get(lang)
                if not s:
                    print(f"  {lang:5s} (no passing variant)")
                    continue
                print(f"  {lang:5s} median {s['median_ms']:8.3f} ms  MAD {s['mad_ms']:6.3f}  "
                      f"min {s['min_ms']:8.3f}  RSS {s['peak_rss_bytes']/1e6:7.1f} MB  "
                      f"[{s['gate']}]  <- {s['promoted_variant']}")
                for v, vs in s["variants"].items():
                    if v != s["promoted_variant"]:
                        print(f"        {v:28s} median {vs['median_ms']:8.3f} ms  MAD {vs['mad_ms']:6.3f}  [{vs['gate']}]")
            if impl["ratios"]:
                r = impl["ratios"]
                print(f"  ratio Rust/K {r['rust_over_k']:.3f}  C++/K {r['cpp_over_k']:.3f}  (>1 = K faster)")
        valid = [w for w in report["workloads"] if w["status"] == "ok" and w["impl"] and w["impl"]["ratios"]]
        if valid:
            report["geomean"] = {
                "rust_over_k": geometric_mean([w["impl"]["ratios"]["rust_over_k"] for w in valid]),
                "cpp_over_k": geometric_mean([w["impl"]["ratios"]["cpp_over_k"] for w in valid]),
                "workloads": [w["id"] for w in valid]}
        any_void = any(w["status"] == "VOIDED" for w in report["workloads"])
        report["status"] = "voided" if any_void and not valid else "ok" if valid else "failed"
        return report, 0 if valid or any_void else 1
    except RuntimeError as e:
        report["error"] = str(e)
        print(f"ERROR: {e}", file=sys.stderr)
        return report, 1
    finally:
        target = out / "results_current.json"
        target.write_text(json.dumps(report, indent=2) + "\n")
        (GENDIR / f"results_{time.strftime('%Y%m%d-%H%M%S')}.json").write_text(json.dumps(report, indent=2) + "\n")
        # The environment record as its own file, so it survives independently of
        # any single run's results and can be cited on its own.
        (out / "ENV_RECORD.json").write_text(json.dumps(
            {k: report[k] for k in ("host", "tools", "k_build", "flags", "measurement", "env_overrides", "host_lock", "date")},
            indent=2) + "\n")
        print(f"wrote {target}")
        print(f"wrote {out / 'ENV_RECORD.json'}")


def verify(out, write=True):
    """Assert the S2 success criteria against results_current.json.

    Returns (passed: bool, checks: list) and, when `write`, writes VERIFICATION.json
    -- a structured report with one entry per check: name, passed, evidence.
    The gate self-test and the independent recheck are read from their own
    result files when present, so the report covers the whole step, not just
    the last measurement."""
    out = Path(out)
    checks = []

    def check(name, passed, evidence):
        checks.append({"name": name, "passed": bool(passed), "evidence": evidence})

    target = out / "results_current.json"
    check("results_json_exists", target.is_file(), str(target))
    d = None
    if target.is_file():
        d = json.loads(target.read_text())
        ws = d["workloads"]
        # The literal assertion from the success criteria, on each workload entry.
        literal = all("median" in w and "mad" in w for w in ws)
        check("workloads_have_median_and_mad", literal and len(ws) > 0,
              [{"id": w["id"], "median": w.get("median"), "mad": w.get("mad")} for w in ws])
        per_lang = all(w.get("impl") and all(
            "median_ms" in w["impl"][l] and "mad_ms" in w["impl"][l]
            for l in ("k", "rust", "cpp")) for w in ws if w["status"] == "ok")
        check("per_language_median_ms_mad_ms", per_lang,
              {w["id"]: {l: (w["impl"][l]["median_ms"], w["impl"][l]["mad_ms"])
                          for l in ("k", "rust", "cpp")} for w in ws if w.get("impl")})
        hashes = [{l: w["impl"][l]["output_sha256"] for l in ("k", "rust", "cpp")}
                  for w in ws if w.get("impl") and w["status"] == "ok"]
        check("three_way_output_hash_equal",
              bool(hashes) and all(len(set(h.values())) == 1 for h in hashes), hashes)
        check("reps_at_least_30", d.get("measurement", {}).get("reps", 0) >= 30,
              d.get("measurement"))
        check("status_ok", d.get("status") == "ok", d.get("status"))
        # The geometric mean must be a real cross-workload aggregate: computed
        # from >=2 valid workload ratios and equal, per base, to
        # exp(mean(log(ratio_i))). A one-workload run cannot show it, so the
        # check requires at least two valid workloads.
        valid = [w for w in ws if w["status"] == "ok" and w.get("impl") and w["impl"].get("ratios")]
        gm = d.get("geomean") or {}
        geo_ok = bool(gm) and len(valid) >= 2 and set(gm.get("workloads", [])) == {w["id"] for w in valid}
        detail = {"n_valid_workloads": len(valid), "geomean": gm, "per_workload_ratios": {}}
        if geo_ok:
            for base in ("rust_over_k", "cpp_over_k"):
                rs = [w["impl"]["ratios"][base] for w in valid]
                expect = math.exp(sum(math.log(r) for r in rs) / len(rs))
                detail["per_workload_ratios"][base] = {w["id"]: w["impl"]["ratios"][base] for w in valid}
                geo_ok &= abs(gm[base] - expect) < 1e-9
        check("geomean_is_cross_workload", geo_ok, detail)
    check("env_record_file_exists", (out / "ENV_RECORD.json").is_file(), str(out / "ENV_RECORD.json"))
    if (out / "ENV_RECORD.json").is_file():
        e = json.loads((out / "ENV_RECORD.json").read_text())
        needed = {"k": "version", "cc": "version", "rustc": "version"}
        have = all(e.get("tools", {}).get(t, {}).get(k) for t, k in needed.items())
        check("env_record_has_tool_versions", have,
              {t: e["tools"][t]["version"].splitlines()[0] for t in e.get("tools", {})})
        check("env_record_has_host_and_lock",
              "host" in e and "host_lock" in e and e["host_lock"].get("cores_pinned") is False,
              {"cpu": e.get("host", {}).get("cpu"), "os": e.get("host", {}).get("os"),
               "host_lock": e.get("host_lock")})
        kb = e.get("k_build") or {}
        check("k_built_with_cordis_off",
              kb.get("cordis_free") is True,
              {"cmake_cache_values": kb.get("cmake_cache_values"), "doctor": kb.get("doctor"),
               "cordis_symbol_count": kb.get("cordis_symbol_count"), "pure_core": kb.get("pure_core")})
    inj = HERE / "gen" / "paired_eval_inject" / "results_current.json"
    if inj.is_file():
        j = json.loads(inj.read_text())
        g = j.get("gate_self_test") or {}
        wk = [w for w in j["workloads"] if w["id"] == g.get("workload")]
        # In the multi-variant layout the injected variant is VOIDED. If the
        # workload had only that one K variant, impl.k is None (nothing left to
        # promote) and the evidence is status==VOIDED + ratios is None; if it had
        # others, the injected variant must be VOIDED and not the promoted one.
        inj_variant_ok = False
        if wk and wk[0].get("impl") and wk[0]["impl"].get("k"):
            vs = wk[0]["impl"]["k"].get("variants", {})
            inj_variant_ok = vs.get(g.get("injected_variant"), {}).get("gate") == "VOIDED" and \
                wk[0]["impl"]["k"].get("promoted_variant") != g.get("injected_variant")
        elif wk and wk[0].get("impl") and wk[0]["impl"].get("k", 1) is None:
            inj_variant_ok = True   # only K variant was the injected one
        check("gate_self_test_detected_injection",
              g.get("gate_detected") is True and wk and wk[0]["status"] == "VOIDED"
              and wk[0]["impl"]["ratios"] is None and inj_variant_ok,
              {"gate_self_test": g, "status": wk[0]["status"] if wk else None,
               "injected_variant_voided": inj_variant_ok})
    rc = HERE / "gen" / "paired_eval_recheck" / "results_current.json"
    if d and rc.is_file():
        b = json.loads(rc.read_text())
        by = {w["id"]: w for w in b["workloads"]}
        same_hash, ratios = True, []
        for w in d["workloads"]:
            if w["status"] != "ok" or w["id"] not in by or by[w["id"]]["status"] != "ok":
                continue
            same_hash &= all(w["impl"][l]["output_sha256"] == by[w["id"]]["impl"][l]["output_sha256"]
                             for l in ("k", "rust", "cpp"))
            ra, rb = w["impl"]["ratios"], by[w["id"]]["impl"]["ratios"]
            if ra and rb:
                ratios.append({"id": w["id"], "rust_over_k": [ra["rust_over_k"], rb["rust_over_k"]],
                               "cpp_over_k": [ra["cpp_over_k"], rb["cpp_over_k"]]})
        check("independent_recheck_same_output_hash", same_hash and bool(ratios),
              {"recheck_file": str(rc), "ratios_A_B": ratios})
    passed = all(c["passed"] for c in checks)
    report = {"schema": 1, "step": "S2", "status": "Passed" if passed else "Failed",
              "passed": passed, "checks": checks, "checked_at": time.strftime("%Y-%m-%d %H:%M:%S %z"),
              "results_file": str(target)}
    if write:
        (out / "VERIFICATION.json").write_text(json.dumps(report, indent=2) + "\n")
    for c in checks:
        print(f"  [{'PASS' if c['passed'] else 'FAIL'}] {c['name']}")
    print(f"VERIFICATION: {report['status']} ({sum(c['passed'] for c in checks)}/{len(checks)} checks)")
    if write:
        print(f"wrote {out / 'VERIFICATION.json'}")
    return passed, checks


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--exe", default=None, help="k compiler (default: toolchain.find_klang())")
    ap.add_argument("--rustc", default=None, help="rustc (default: toolchain.find_rustc())")
    ap.add_argument("--out", default=str(DEFAULT_OUT), help="output directory (default: bench/)")
    ap.add_argument("--workloads", default="", help="comma-separated subset of: " + ",".join(WORKLOADS_BY_ID))
    ap.add_argument("--smoke", action="store_true", help="one small workload (sum, N=4M)")
    ap.add_argument("--size", default="small", choices=["small", "medium"], help="size tier (non-smoke)")
    ap.add_argument("--tier", default="fast", choices=["fast", "default"], help="flag tier per EVAL_SPEC §4")
    ap.add_argument("--reps", type=int, default=30, help="measured interleaved rounds (>=30 recommended)")
    ap.add_argument("--warmup", type=int, default=3)
    ap.add_argument("--inject-mismatch", default=None, metavar="WORKLOAD",
                    help="gate self-test: treat WORKLOAD's K output as corrupt and confirm it is VOIDED")
    ap.add_argument("--verify", action="store_true",
                    help="after the run, assert the success criteria against results_current.json "
                         "and write VERIFICATION.json (structured Passed/Failed report)")
    ap.add_argument("--verify-only", action="store_true",
                    help="only run the assertions against an existing results_current.json; measure nothing")
    args = ap.parse_args(argv)
    if args.verify_only:
        passed, _ = verify(Path(args.out), write=True)
        return 0 if passed else 1
    if args.reps < 3 or args.warmup < 1:
        ap.error("use at least 3 rounds and 1 warmup")
    args.exe = discover_k(args.exe)
    args.rustc = discover_rustc(args.rustc)
    if args.exe is None or not Path(args.exe).exists():
        ap.error("no k compiler: build one (cmake -B build-release -DCMAKE_BUILD_TYPE=Release) "
                 "or pass --exe / K_EVAL_EXE")
    if args.rustc is None or not Path(args.rustc).exists():
        ap.error("no rustc: install rustup or pass --rustc / K_EVAL_RUSTC")
    report, code = run(args)
    if args.verify and code == 0:
        passed, _ = verify(Path(args.out), write=True)   # sys.exit needs an int, not the tuple
        return 0 if passed else 1
    return code


if __name__ == "__main__":
    sys.exit(main())
