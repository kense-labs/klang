#!/usr/bin/env python3
"""Measure installed K workflows and optimized Rust references on equivalent inputs."""
import argparse
from dataclasses import dataclass
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import shlex
import shutil
from statistics import median
import subprocess
import sys
import tarfile
import tempfile
import time

from paired import describe, order, ratio_summary, tc

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "bench" / "modules"
FAST_K = ["-O3", "--lto", "--cpu=native"]
FAST_RUST = ["-Copt-level=3", "-Clto=fat", "-Ccodegen-units=1",
             "-Cpanic=abort", "-Ctarget-cpu=native"]
RUST_LTO_MODES = ("fat", "thin", "off")
PYTHON = Path(sys.executable)


@dataclass(frozen=True)
class Command:
    argv: tuple
    env: dict
    status: int = 0
    check: object = None
    stdin: Path | None = None
    prepare: object = None

    def sample(self, out):
        if self.prepare is not None:
            self.prepare()
        result = tc.run_measured(self.argv[0], self.argv[1:], env=self.env, stdin_path=self.stdin, output_dir=out)
        if result.code != self.status:
            raise RuntimeError(f"{shlex.join(map(str, self.argv))}: exit {result.code}\n"
                               f"{result.out[-2400:]}\n{result.err[-2400:]}")
        if self.check is not None:
            self.check(result)
        return {"ms": result.ms, "peak_rss_bytes": result.peak,
                "stdout_sha256": hashlib.sha256(result.out.encode()).hexdigest(),
                "stderr_sha256": hashlib.sha256(result.err.encode()).hexdigest()}


def output(expected):
    def check(result):
        if result.out != str(expected):
            raise AssertionError(f"expected {expected!r}, got {result.out[:1000]!r}\n{result.err}")
    return check


def contains(token):
    def check(result):
        if token not in result.out + result.err:
            raise AssertionError(f"missing {token!r} from output\n{result.out[:1000]}\n{result.err[:1000]}")
    return check


def rust_flags(lto):
    return [f"-Clto={lto}" if flag.startswith("-Clto=") else flag for flag in FAST_RUST]


def packet_checksum(count, width):
    return sum((width + i % 13 - 1) * (i % 251) + ((i % 251) ^ 37) for i in range(count))


def invoke(argv, env, *, cwd=None, timeout=240):
    command = list(map(str, argv))
    proc = subprocess.run(command, env=env, cwd=cwd, capture_output=True, text=True,
                          encoding="utf-8", errors="replace", timeout=timeout)
    if proc.returncode:
        raise RuntimeError(f"{shlex.join(command)} exited {proc.returncode}\n{proc.stdout}\n{proc.stderr}")
    return proc.stdout.strip()


def wasi_memory_peak(wasmtime, module, expected, env):
    # Wasmtime traps immediately when any requested linear memory growth
    # exceeds the configured limit, so a successful run bounds the peak.
    page_bytes = 65_536

    def fits(pages):
        result = subprocess.run(
            [str(wasmtime), "run", "-W", f"max-memory-size={pages * page_bytes}",
             "-W", "trap-on-grow-failure=y", str(module)],
            env=env, capture_output=True, text=True, timeout=60,
        )
        if result.returncode == 0 and result.stdout.strip() == expected:
            return True
        if result.returncode and "forcing trap when growing memory to" in result.stderr:
            return False
        raise RuntimeError(f"unexpected WASI memory probe result for {module}: {result.stderr}{result.stdout}")

    lower, upper = 0, 64
    while not fits(upper):
        lower, upper = upper, min(upper * 2, 65_536)
        if lower == upper:
            raise RuntimeError(f"{module}: workload exceeded wasm32 memory limits")
    while upper - lower > 1:
        middle = (upper + lower) // 2
        if fits(middle):
            upper = middle
        else:
            lower = middle
    return upper * page_bytes


class Suite:
    def __init__(self, args):
        self.args = args
        self.out = args.out.resolve()
        self.out.mkdir(parents=True, exist_ok=False)
        self.emit = self.out / "artifacts"
        self.emit.mkdir()
        self.k = args.install.resolve() / ("k" + tc.EXE_SUFFIX)
        self.build = args.build.resolve()
        self.rustc = args.rustc.resolve()
        self.cargo = self.rustc.with_name("cargo" + tc.EXE_SUFFIX)
        self.rustfmt = self.rustc.with_name("rustfmt" + tc.EXE_SUFFIX)
        self.ra = self.rustc.with_name("rust-analyzer" + tc.EXE_SUFFIX)
        self.cc = Path(shutil.which("clang") or shutil.which("cc") or "/usr/bin/clang")
        self.env = dict(os.environ)
        for key in ("RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "K_CC", "K_INSTRUMENT_RUNTIME_DIR",
                    "LLVM_PROFILE_FILE", "K_TEST_FAULT_INJECT", "CL", "CFLAGS", "LDFLAGS"):
            self.env.pop(key, None)
        self.env.update(K_HOME=str(self.out / "k-home"), K_PROGRESS="plain", K_GFX_HEADLESS="1",
                        K_CC=str(self.cc), PATH=str(self.rustc.parent) + os.pathsep + self.env["PATH"],
                        LC_ALL="C", RUSTC=str(self.rustc), CARGO_NET_OFFLINE="true")
        cpu = platform.processor() or platform.machine()
        if sys.platform == "darwin":
            self.env.update(MACOSX_DEPLOYMENT_TARGET=platform.mac_ver()[0])
            cpu = invoke(["/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"], self.env)
        self.report = {
            "schema": 1, "utc": datetime.now(timezone.utc).isoformat(), "host": platform.platform(),
            "cpu": cpu,
            "tools": {name: invoke(command, self.env) for name, command in {
                "k": [self.k, "version"], "rustc": [self.rustc, "-Vv"],
                "cc": [self.cc, "--version"], "cargo": [self.cargo, "--version"],
            }.items()},
            "k_flags": FAST_K, "rust_flags": FAST_RUST, "warmups": args.warmup,
            "reps": args.reps, "rows": [], "failures": [],
        }
        self.only = set(args.only.split(",")) if args.only else None

    def selected(self, group):
        return not self.only or group in self.only

    def command(self, *argv, check=None, status=0, env=None, stdin=None, prepare=None):
        return Command(argv, self.env if env is None else env, status, check, stdin, prepare)

    def save(self):
        (self.out / "report.json").write_text(json.dumps(self.report, indent=2) + "\n", encoding="utf-8")

    def failure(self, case, error):
        print(f"ERROR {case}: {error}", file=sys.stderr, flush=True)
        self.report["failures"].append({"case": case, "error": str(error)})
        self.save()

    def case(self, name, module, scope, k, rust=None, *, reps=None, size=None):
        directory = self.out / name
        directory.mkdir()
        try:
            candidates = {}
            rejected = {}
            if rust:
                # Every candidate must pass the workload contract. Select on
                # separate warm trials before recording the paired samples.
                for label, cmd in rust.items():
                    try:
                        cmd.sample(directory)
                        candidates[label] = [cmd.sample(directory) for _ in range(3)]
                    except (AssertionError, OSError, RuntimeError) as error:
                        rejected[label] = str(error)
                if not candidates:
                    raise RuntimeError(f"all Rust references failed validation: {rejected}")
            best = min(candidates, key=lambda key: median(x["ms"] for x in candidates[key])) if candidates else None
            cmd_map = {"k": k}
            if best:
                cmd_map["rust"] = rust[best]
            rounds = []
            for i in range(self.args.warmup + (reps or self.args.reps)):
                preferred = order(self.args.first, i)
                names = [key for key in preferred if key in cmd_map]
                rounds.append({"order": names, **{key: cmd_map[key].sample(directory) for key in names}})
            runs = rounds[self.args.warmup:]
            row = {"case": name, "module": module, "scope": scope, "size": size, "rust": best,
                   "compile_or_run_argv": {key: list(map(str, value.argv)) for key, value in cmd_map.items()},
                   "warmup": rounds[:self.args.warmup], "samples": runs,
                   "k": describe([run["k"] for run in runs])}
            if best:
                row["rust_candidates"] = {key: describe(trace) for key, trace in candidates.items()}
                row["rejected_rust_candidates"] = rejected
                row["reference"] = describe([run["rust"] for run in runs])
                row.update(ratio_summary([[math.log(run["rust"]["ms"] / run["k"]["ms"]) for run in runs]]))
            self.report["rows"].append(row)
            print(f"{name}: K {row['k']['median_ms']:.3f} ms" +
                  (f", Rust {row['reference']['median_ms']:.3f} ms ({best})" if best else ""),
                  flush=True)
            self.save()
            return row
        except (AssertionError, OSError, RuntimeError, subprocess.TimeoutExpired) as error:
            self.failure(name, error)

    def k_build(self, source, binary, *flags):
        invoke([self.k, "build", "--offline", "--cc", self.cc, *flags, "-o", binary, source], self.env)

    def references(self, *, thin=True):
        use_native = self.selected("native")
        include = [ROOT / "tree-sitter/src"]
        sources = [FIXTURES / "abi.c", ROOT / "tree-sitter/src/parser.c", ROOT / "tree-sitter/src/scanner.c"]
        if use_native:
            include += [ROOT / "packages/gfx/src" / section for section in ("audio", "gfx", "ui")]
            include.append(ROOT / "packages/physics/src")
            sources.append(FIXTURES / "native_bridge.c")
        objects = []
        cpu_flag = "-mcpu=native" if platform.machine() in ("arm64", "aarch64") else "-march=native"
        for source in sources:
            obj = self.emit / (source.stem + ".o")
            invoke([self.cc, "-O3", cpu_flag, "-c", source, "-o", obj,
                    *[f"-I{path}" for path in include]], self.env)
            objects.append(obj)
        link = list(map(str, objects))
        for label in (("gfx", "physics") if use_native else ()):
            package = self.k.parent / "pkg" / label
            for item in shlex.split((package / "link-cc.rsp").read_text()):
                link.append(str(package / item) if not item.startswith("-") and (package / item).is_file() else item)
        if use_native and sys.platform == "linux":
            # The package archives follow rustc's own runtime libraries on
            # the link line. Resolve libc and GCC support references from
            # these archives after loading their objects.
            link.extend(("-lgcc", "-lc"))
        binaries = {}
        manifest = FIXTURES / "reference" / "Cargo.toml"
        features = ("--features", "native-packages") if use_native else ()
        for profile in ("fat", "thin") if thin else ("fat",):
            target = self.out / ("cargo-" + profile)
            env = {**self.env, "RUSTFLAGS": "-C target-cpu=native",
                   "CARGO_TARGET_DIR": str(target), "CARGO_PROFILE_RELEASE_LTO": profile}
            invoke([self.cargo, "rustc", "--offline", "--locked", "--manifest-path", manifest, "--release", *features,
                    "--", *[f"-Clink-arg={arg}" for arg in link]], env, timeout=600)
            binaries[profile] = target / "release" / ("klang-perf-reference" + tc.EXE_SUFFIX)
        return binaries

    def workload(self, refs, mode, n, check, alternatives=()):
        return {f"rust-{name}-{strategy}": self.command(path, strategy, n, check=check)
                for name, path in refs.items() for strategy in (mode, *alternatives)}

    def repo_workloads(self, refs):
        if self.selected("native"):
            native = self.emit / "native"
            self.k_build(FIXTURES / "native.k", native, *FAST_K)
            for mode, module, sizes in (
                ("audio", "音频", (256, 2048)), ("gpu", "图形", (32, 160)),
                ("physics", "物理", (120, 720)), ("ui", "UI", (120, 900)),
            ):
                for n in sizes:
                    try:
                        expected = invoke([native, mode, n], self.env)
                        assert expected.isdigit() and int(expected) > 0, expected
                        check = output(expected)
                        self.case(f"{mode}-{n}", module,
                                  "同一底层引擎与资源序列；音频另测 Rust 原生混音",
                                  self.command(native, mode, n, check=check),
                                  self.workload(refs, mode, n, check,
                                                ("audio-rust",) if mode == "audio" else ()), size=n)
                    except (AssertionError, RuntimeError, OSError, subprocess.TimeoutExpired) as error:
                        self.failure(f"{mode}-{n}", error)
        if self.selected("runtime"):
            runtime = self.emit / "runtime"
            self.k_build(FIXTURES / "runtime.k", runtime, *FAST_K)
            for mode, module, sizes in (
                ("channel", "异步任务与运行时", (25_000, 250_000)),
                ("channel-fast", "异步任务与运行时", (25_000, 250_000)),
                ("tcp", "宿主 OS I/O", (256, 4096)),
                ("ffi", "C ABI", (500_000, 8_000_000)),
            ):
                for n in sizes:
                    if mode.startswith("channel"):
                        expected = n * (n - 1) // 2
                    elif mode == "tcp":
                        expected = n * 4096 * 90
                    else:
                        expected = ffi_checksum(n)
                    check = output(expected)
                    self.case(f"{mode}-{n}", module,
                              "容量 64 的有序任务队列" if mode.startswith("channel") else "同一字节流和校验值"
                              if mode == "tcp" else "同一禁止内联的 C 函数和循环递推",
                              self.command(runtime, mode, n, check=check),
                              self.workload(refs, "channel" if mode.startswith("channel") else mode, n, check,
                                            ("channel-fast", "channel-spawn", "channel-fast-spawn")
                                            if mode.startswith("channel") else ()),
                              size=n)

    def serialization(self, refs):
        executable = self.emit / "serialization"
        self.k_build(FIXTURES / "serialization.k", executable, *FAST_K)
        for mode, rounds, width, multiplier in (
            ("fixed", 820_013, 1, 1),
            ("fixed", 290_117, 7, 1),
            ("fixed", 300_077, 15, 1),
            ("fixed", 300_017, 16, 1),
            ("fixed", 210_011, 17, 1),
            ("fixed", 4_231, 2_047, 1),
            ("fixed", 3_449, 2_048, 1),
            ("fixed", 867, 32_779, 1),
            ("varint", 300_017, 5, 1),
            ("varint", 43_207, 107, 1),
            ("varint", 17_217, 221, 100_003),
            ("varint", 6_913, 509, 16_777_267),
        ):
            check = output(rounds * width * (width + 1) // 2 * multiplier)
            refs_for_case = {
                f"Rust {lto} {strategy}": self.command(
                    ref, f"serialize-{mode}", rounds, width, multiplier, strategy, check=check
                )
                for lto, ref in refs.items() for strategy in ("fused", "reuse", "owned")
            }
            self.case(f"serialize-{mode}-{width}", "序列化",
                      "验证完整帧并核对所有值的累加结果，Rust 比较融合解码与自有结果",
                      self.command(executable, mode, rounds, width, multiplier, check=check),
                      refs_for_case, size=rounds * width)

    def runtime_holdouts(self, refs):
        runtime = self.emit / "runtime"
        if not runtime.is_file():
            self.k_build(FIXTURES / "runtime.k", runtime, *FAST_K)
        for count, width in ((47_171, 31), (12_113, 4099), (389, 270_019)):
            expected = sum((width + i % 113 - 1) * (i % 251) + ((i % 251) ^ 91) for i in range(count))
            check = output(expected)
            self.case(f"task-bytes-{count}-{width}", "异步任务与运行时",
                      f"异步任务返回自有变长字节串，起始长度 {width} 字节",
                      self.command(runtime, "task-bytes", count, width, check=check),
                      {f"Tokio {lto} {mode}": self.command(ref, mode, count, width, check=check)
                       for lto, ref in refs.items() for mode in ("task-bytes", "task-bytes-reuse")}, size=count)
        for count, capacity in ((32_009, 1), (149_867, 7), (1_024_123, 257)):
            check = output(count * (count - 1) // 2)
            self.case(f"channel-holdout-{count}-{capacity}", "异步任务与运行时",
                      f"默认 await、容量 {capacity}、与同线程 Tokio 对照",
                      self.command(runtime, "channel", count, capacity, check=check),
                      {f"Tokio {lto} {mode}": self.command(ref, mode, count, capacity, check=check)
                       for lto, ref in refs.items()
                       for mode in ("channel", "channel-fast", "channel-spawn", "channel-fast-spawn")}, size=count)
        for count, capacity, width in ((12_289, 1, 31), (21_007, 17, 509), (7_919, 79, 4099), (997, 11, 68_023)):
            check = output(packet_checksum(count, width))
            self.case(f"channel-packets-{count}-{capacity}-{width}", "异步任务与运行时",
                      f"容量 {capacity}，变长记录起始 {width} 字节，核对顺序、长度和每个字节",
                      self.command(runtime, "channel-packets", count, capacity, width, check=check),
                      {f"Tokio {lto} {mode}": self.command(ref, mode, count, capacity, width, check=check)
                       for lto, ref in refs.items() for mode in ("channel-packets", "channel-packets-spawn")},
                      size=count)
        for mode, blocks, write_size, read_size in (
            ("tcp", 389, 709, 2049), ("tcp", 1127, 8843, 3101), ("tcp4", 997, 3863, 7001),
        ):
            connections = 4 if mode == "tcp4" else 1
            size = blocks * write_size * connections
            args = (mode, blocks, write_size, read_size)
            check = output(size * 90)
            self.case(f"{mode}-holdout-{size}", "宿主 OS I/O",
                      f"{connections} 个连接，写 {write_size}、读 {read_size} 字节",
                      self.command(runtime, *args, check=check),
                      {f"Tokio {lto}": self.command(ref, *args, check=check)
                       for lto, ref in refs.items()}, size=size)

    def channel_threads(self, refs):
        from modules.tcp_latency import process_resources

        runtime = self.emit / "runtime"
        if not runtime.is_file():
            self.k_build(FIXTURES / "runtime.k", runtime, *FAST_K)

        def sample_threads(argv, expected):
            with subprocess.Popen(argv, env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                  text=True) as proc:
                threads = []
                try:
                    deadline = time.monotonic() + 30
                    while proc.poll() is None and time.monotonic() < deadline:
                        sample = process_resources(proc.pid)
                        if sample is not None:
                            threads.append(sample["threads"])
                        time.sleep(0.001)
                    if proc.poll() is None:
                        raise subprocess.TimeoutExpired(argv, 30)
                finally:
                    if proc.poll() is None:
                        proc.kill()
                stdout, stderr = proc.communicate()
                if proc.returncode != 0:
                    raise RuntimeError(f"{argv} exited {proc.returncode}: {stderr}")
                assert stdout.strip() == str(expected), (argv, stdout, stderr)
                return max(threads) if threads else None

        cases = [(mode, count, capacity, None)
                 for count, capacity in ((32_009, 1), (250_000, 64), (1_024_123, 257))
                 for mode in ("channel-thread", "channel-thread-stream")]
        cases.extend(("channel-thread-packets", count, capacity, width) for count, capacity, width in
                     ((17_023, 1, 3), (30_013, 7, 127), (13_109, 89, 4099)))
        for mode, count, capacity, width in cases:
            if width is None:
                parameters = (count, capacity)
                expected = count * (count - 1) // 2
                rust_mode = "channel-thread"
                scope = "跨线程整数通道，验证每条消息顺序并读到 EOF"
            else:
                parameters = (count, capacity, width)
                expected = packet_checksum(count, width)
                rust_mode = mode
                scope = "跨线程变长记录，验证顺序、长度、完整载荷和 EOF"
            check = output(expected)
            name = "-".join(map(str, (mode, *parameters)))
            row = self.case(name, "异步任务与运行时", scope,
                            self.command(runtime, mode, *parameters, check=check),
                            {f"Crossbeam {label}": self.command(ref, rust_mode, *parameters, check=check)
                             for label, ref in refs.items()}, size=count)
            if row is not None:
                row.update(capacity=capacity, initial_payload_bytes=width, k_mode=mode)
                row["peak_threads"] = {label: sample_threads(argv, expected)
                                       for label, argv in row["compile_or_run_argv"].items()}
                self.save()

    def channel_contention(self, refs):
        executable = self.emit / "channel-contention"
        self.k_build(FIXTURES / "channel_contention.k", executable, *FAST_K)
        for topology, workers, count, capacity in (
            ("shared", 1, 96_031, 64),
            ("shared", 2, 16_019, 1),
            ("shared", 2, 56_093, 17),
            ("shared", 4, 9_001, 3),
            ("shared", 4, 33_019, 61),
            ("shared", 8, 8_191, 1),
            ("shared", 8, 16_381, 127),
            ("isolated", 1, 64_009, 29),
            ("isolated", 2, 29_009, 3),
            ("isolated", 4, 19_097, 29),
            ("isolated", 8, 4_093, 1),
            ("isolated", 8, 14_033, 127),
        ):
            total = workers * count
            check = output(total * (total - 1) // 2)
            args = (workers, count, capacity)
            row = self.case(f"channel-contention-{topology}-{workers}-{capacity}", "异步任务与运行时",
                            "逐条核对无丢失或重复并读到 EOF，独立队列同时验证顺序",
                            self.command(executable, topology, *args, check=check),
                            {f"Crossbeam {lto}": self.command(
                                ref, f"channel-contention-{topology}", *args, check=check
                            ) for lto, ref in refs.items()}, size=total)
            if row is not None:
                row.update(topology=topology, producers=workers, consumers=workers,
                           capacity=capacity, messages_per_producer=count)
                self.save()

    def tcp_latency(self, refs):
        from modules.tcp_latency import measure, percentile

        server = self.emit / "runtime"
        if not server.is_file():
            self.k_build(FIXTURES / "runtime.k", server, *FAST_K)

        def summary(samples):
            rtts = [value for sample in samples for value in sample["rtt_ns"]]
            return {"median_ms": median(sample["elapsed_ms"] for sample in samples),
                    "p95_rtt_us": percentile(rtts, 0.95) / 1000,
                    "p99_rtt_us": percentile(rtts, 0.99) / 1000,
                    "throughput_mib_s": median(sample["throughput_mib_s"] for sample in samples),
                    "request_samples": len(rtts)}

        for connections, messages, width, slow in (
            (1, 191, 733, False), (16, 67, 733, False), (128, 41, 733, False),
            (1, 97, 8191, True), (16, 43, 8191, True), (128, 31, 8191, True),
            (4, 59, 3079, True),
        ):
            name = f"tcp-latency-{connections}-{'slow' if slow else 'fast'}"
            args = (connections, messages, width, slow)
            try:
                candidates = {}
                rejected = {}
                for label, ref in refs.items():
                    try:
                        candidates[label] = [measure([ref], self.env, *args) for _ in range(3)]
                    except (AssertionError, OSError, RuntimeError, EOFError) as error:
                        rejected[label] = str(error)
                if not candidates:
                    raise RuntimeError(f"all Tokio references failed validation: {rejected}")
                best = min(candidates, key=lambda label: median(s["elapsed_ms"] for s in candidates[label]))
                executables = {"k": server, "rust": refs[best]}
                rounds = []
                for i in range(self.args.warmup + self.args.reps):
                    names = order(self.args.first, i)
                    rounds.append({"order": names, **{lane: measure([executables[lane]], self.env, *args)
                                                       for lane in names}})
                samples = rounds[self.args.warmup:]
                row = {"case": name, "module": "宿主 OS I/O", "scope": "单进程异步回显，验证每次响应内容",
                       "size": connections * messages * width, "connections": connections,
                       "messages_per_connection": messages, "bytes_per_message": width, "slow": slow,
                       "rust": best, "warmup": rounds[:self.args.warmup], "samples": samples,
                       "compile_or_run_argv": {lane: [str(executable), "tcp-echo", *map(str, args[:3])]
                                               for lane, executable in executables.items()},
                       "rust_candidates": {label: summary(trials) for label, trials in candidates.items()},
                       "rejected_rust_candidates": rejected,
                       "k": summary([sample["k"] for sample in samples]),
                       "reference": summary([sample["rust"] for sample in samples])}
                row.update(ratio_summary([[math.log(sample["rust"]["elapsed_ms"] / sample["k"]["elapsed_ms"])
                                          for sample in samples]]))
                row["resources"] = {lane: {str(count): measure([executable], self.env, connections, count,
                                                               width, slow, resources=True)["peak_resources"]
                                            for count in (messages, 4 * messages)}
                                    for lane, executable in executables.items()}
                self.report["rows"].append(row)
                print(f"{name}: p99 K {row['k']['p99_rtt_us']:.1f} µs, Tokio {row['reference']['p99_rtt_us']:.1f} µs",
                      flush=True)
                self.save()
            except (AssertionError, OSError, RuntimeError, EOFError) as error:
                self.failure(name, error)

    def source_tools(self, refs):
        for n in (96, 768):
            root = self.emit / f"source-{n}"
            root.mkdir()
            k, rust, expected = generate_program(root, n)
            name = f"parse-{n}"
            check = output("")
            self.case(name, "编译器前端", "K 词法与解析，K --parse",
                      self.command(self.k, "--parse", "--offline", k, check=check), size=n)
            self.case(f"check-{n}", "语义分析", "相同函数布局、类型检查与借用",
                      self.command(self.k, "check", "--offline", k, check=check),
                      {"rustc metadata": self.command(self.rustc, "--edition=2024", "--emit=metadata", "-o",
                                                     root / "main.rmeta", rust, check=check)}, size=n)
            self.case(f"emit-c-{n}", "优化与 C 后端", "K 编译、优化、边界检查消除与 C 发射",
                      self.command(self.k, "--offline", "-O3", "-o", root / "main.c", k, check=check),
                      size=n)
            kbin, rbin = root / "k-app", root / "rust-app"
            self.k_build(k, kbin, *FAST_K)
            invoke([self.rustc, "--edition=2024", *FAST_RUST, "-o", rbin, rust], self.env)
            for side in (kbin, rbin):
                if invoke([side], self.env) != str(expected):
                    raise RuntimeError(f"incorrect executable {side}")
            cycle = (PYTHON, FIXTURES / "package_cycle.py")
            self.case(f"compile-link-{n}", "CLI 构建与优化后端", "空缓存编译、链接并执行同一逻辑",
                      self.command(*cycle, "k", root, self.k, self.cc, k, check=output(expected)),
                      {f"rustc LTO={lto}": self.command(*cycle, "rustc", root, self.rustc, rust,
                                                       *rust_flags(lto), check=output(expected))
                       for lto in RUST_LTO_MODES}, reps=3, size=n)
            self.case(f"aot-run-{n}", "优化后端", "相同已编译程序、计算校验值",
                      self.command(kbin, check=output(expected)),
                      {"rustc fat LTO": self.command(rbin, check=output(expected))}, size=n)
            self.case(f"jit-run-{n}", "TinyCC", "单次 K 解析、检查、编译并执行",
                      self.command(self.k, "run", "--offline", k, check=output(expected)), size=n)
            self.case(f"format-{n}", "格式化", "把对应函数语料格式化到标准输出",
                      self.command(self.k, "format", "-", stdin=k, check=contains("fn main")),
                      {"rustfmt": self.command(self.rustfmt, "--edition", "2024", "--emit", "stdout",
                                               stdin=rust, check=contains("fn main"))}, size=n)
            if refs:
                ref = refs["fat"]
                self.case(f"grammar-{n}", "编辑器语法", "同一 Tree-sitter 运行时，重复解析两份对应语料",
                          self.command(ref, "grammar-k", k, 20, check=output(20)),
                          {"Tree-sitter Rust 0.24.2": self.command(ref, "grammar-rust", rust, 20,
                                                                  check=output(20))}, size=n)
        bad = self.emit / "diagnostics"
        bad.mkdir()
        k_bad, r_bad = bad / "bad.k", bad / "bad.rs"
        k_bad.write_text("fn main() { print(unknown_perf_value); }\n")
        r_bad.write_text('fn main() { println!("{}", unknown_perf_value); }\n')
        err = contains("unknown_perf_value")
        self.case("diagnostic-invalid-name", "诊断", "相同未定义符号，编译器拒绝",
                  self.command(self.k, "check", "--offline", k_bad, status=1, check=err),
                  {"rustc metadata": self.command(self.rustc, "--emit=metadata", r_bad, status=1, check=err)})
        self.case("startup-version", "CLI", "前台命令启动与打印工具链版本",
                  self.command(self.k, "version", check=contains("runtime")),
                  {"rustc": self.command(self.rustc, "--version", check=contains("rustc"))})

    def native_direct(self):
        ksrc = self.emit / "direct.k"
        rust_src = self.emit / "direct.rs"
        ksrc.write_text('fn sum(n: i64) -> i64 { var r: i64 = 0; for i in n { r += i ^ 17; } r }\n'
                        'fn main() { print(sum(2000000)); }\n')
        rust_src.write_text('fn main() { let n = std::hint::black_box(2000000_i64); '
                            'println!("{}", (0..n).map(|i| i ^ 17).sum::<i64>()); }\n')
        aot = self.emit / "direct-rust"
        binary = self.emit / "direct-native"
        invoke([self.rustc, *FAST_RUST, "-o", aot, rust_src], self.env)
        expect = invoke([aot], self.env)
        invoke([self.k, "build", "--offline", "--backend=native", "-O3", "-o", binary, ksrc],
               {**self.env, "PATH": ""})
        self.case("direct-arm64-link", "Apple Silicon 直接后端", "从源码生成 Mach-O 实际构建",
                  self.command(self.k, "build", "--offline", "--backend=native", "-O3", "-o", binary,
                               ksrc, env={**self.env, "PATH": ""}),
                  {f"rustc LTO={lto}": self.command(self.rustc, *rust_flags(lto), "-o", aot, rust_src)
                   for lto in RUST_LTO_MODES}, reps=3)
        for lto in RUST_LTO_MODES:
            invoke([self.rustc, *rust_flags(lto), "-o", self.emit / f"direct-rust-{lto}", rust_src], self.env)
        self.case("direct-arm64-run", "Apple Silicon 直接后端", "相同整数归约与输出",
                  self.command(binary, check=output(expect)),
                  {f"rustc LTO={lto}": self.command(self.emit / f"direct-rust-{lto}", check=output(expect))
                   for lto in RUST_LTO_MODES})

    def wasi(self):
        wasm_cc = self.args.wasi_clang
        wasmtime = self.args.wasmtime
        sysroot = self.args.rust_wasi_sysroot
        if not all((wasm_cc, wasmtime, sysroot)):
            raise RuntimeError("WASI needs --wasi-clang, --wasmtime and --rust-wasi-sysroot")
        rust_lib = self.rustc.parent.parent / "lib"
        wasm_rust_env = {**self.env, "DYLD_LIBRARY_PATH": str(rust_lib)}
        self.report["tools"]["wasi_clang"] = invoke([wasm_cc, "--version"], self.env)
        self.report["tools"]["wasmtime"] = invoke([wasmtime, "--version"], self.env)
        for n in (1_000_000, 8_000_000):
            root = self.emit / f"wasi-{n}"
            root.mkdir()
            shutil.copyfile(ROOT / "bench/klang/rng.k", root / "rng.k")
            shutil.copyfile(ROOT / "bench/rust/bench.rs", root / "bench.rs")
            from run_bench import write_sized, K_N, RUST_N
            k, rust = root / "main.k", root / "main.rs"
            write_sized(ROOT / "bench/klang/sum.k", k, n, K_N)
            write_sized(ROOT / "bench/rust/sum.rs", rust, n, RUST_N)
            km, rm = root / "k.wasm", root / "rust.wasm"
            kc = [self.k, "build", "--offline", "--target", "wasm32-wasip1", "--cc", wasm_cc,
                  "-O3", "--stack-reserve", "32M", "-o", km, k]
            rc = [self.rustc, "--target", "wasm32-wasip1", "--sysroot", sysroot,
                  "-Copt-level=3", "-Clto=fat", "-Ccodegen-units=1", "-Cpanic=abort", "-o", rm, rust]
            invoke(kc, self.env)
            invoke(rc, wasm_rust_env)
            expected = invoke([wasmtime, "run", rm], self.env)
            check = output(expected)
            self.case(f"wasi-build-{n}", "WASI", "同一 wasm32-wasip1 命令模块的编译链接",
                      self.command(*kc), {"rustc wasm32-wasip1": self.command(*rc, env=wasm_rust_env)}, reps=3, size=n)
            self.case(f"wasi-run-{n}", "WASI", "同一 Wasmtime 进程及校验输出，K 每个数据栈预留 32 MiB",
                      self.command(wasmtime, "run", km, check=check),
                      {"Rust wasm32-wasip1": self.command(wasmtime, "run", rm, check=check)}, size=n)
            self.report.setdefault("wasi_linear_memory", {})[f"reduction-{n}"] = {
                "k_bytes": wasi_memory_peak(wasmtime, km, expected, self.env),
                "rust_bytes": wasi_memory_peak(wasmtime, rm, expected, self.env),
            }
            self.save()
            if n == 8_000_000:
                overflow = root / "k-default-reserve.wasm"
                invoke([self.k, "build", "--offline", "--target", "wasm32-wasip1", "--cc", wasm_cc,
                        "-O3", "-o", overflow, k], self.env)
                self.case("wasi-default-stack-limit", "WASI", "默认数据栈拒绝大归约并验证诊断",
                          self.command(wasmtime, "run", overflow, status=1,
                                       check=contains("data stack overflow")), size=n)
        root = self.emit / "wasi-copy"
        root.mkdir()
        ksrc = ROOT / "bench/klang/file_copy.k"
        rsrc = ROOT / "bench/rust/file_copy.rs"
        km, rm = root / "k.wasm", root / "rust.wasm"
        invoke([self.k, "build", "--offline", "--target", "wasm32-wasip1", "--cc", wasm_cc,
                "-O3", "--stack-reserve", "32M", "-o", km, ksrc], self.env)
        invoke([self.rustc, "--target", "wasm32-wasip1", "--sysroot", sysroot, "-Copt-level=3",
                "-Clto=fat", "-Ccodegen-units=1", "-Cpanic=abort", "-o", rm, rsrc], wasm_rust_env)
        for n in (1 << 20, 8 << 20):
            source, dest = root / "source", root / "dest"
            payload = hashlib.shake_256(b"module perf wasi copy").digest(n)
            source.write_bytes(payload)
            digest = hashlib.sha256(payload).digest()

            def validate(result, size=n, expected_hash=digest, path=dest):
                output(size)(result)
                with path.open("rb") as stream:
                    assert hashlib.file_digest(stream, "sha256").digest() == expected_hash

            def clear(path=dest):
                path.unlink(missing_ok=True)

            command = (wasmtime, "run", "--dir", f"{root}::/io")
            io_paths = ("/io/source", "/io/dest")
            self.case(f"wasi-copy-{n}", "WASI I/O", "同一预打开目录，读写并验证文件内容",
                      self.command(*command, km, *io_paths, check=validate, prepare=clear),
                      {"Rust wasm32-wasip1": self.command(*command, rm, *io_paths, check=validate, prepare=clear)},
                      size=n)
        streaming = root / "k-default-stack.wasm"
        invoke([self.k, "build", "--offline", "--target", "wasm32-wasip1", "--cc", wasm_cc,
                "-O3", "-o", streaming, ksrc], self.env)
        for n, width in ((9_437_261, 4093), (32_543_971, 65_519)):
            payload = hashlib.shake_256(b"module perf wasi streaming copy").digest(n)
            source.write_bytes(payload)
            args = (*io_paths, width)
            def check(result, n=n, digest=hashlib.sha256(payload).digest()):
                validate(result, n, digest)

            self.case(f"wasi-copy-chunks-{n}-{width}", "WASI I/O", f"默认 K 数据栈，{width} 字节分块并核对摘要",
                      self.command(*command, streaming, *args, check=check, prepare=clear),
                      {"Rust persistent output": self.command(*command, rm, *args, check=check, prepare=clear),
                       "Rust buffered output": self.command(*command, rm, *args, "buffered", check=check, prepare=clear),
                       "Rust 32 KiB buffer": self.command(*command, rm, *args, "buffered-32k", check=check, prepare=clear),
                       "Rust 128 KiB buffer": self.command(*command, rm, *args, "buffered-128k", check=check, prepare=clear),
                       "Rust reopen output": self.command(*command, rm, *args, "reopen", check=check, prepare=clear)},
                      size=n)

    def package_manager(self):
        base = self.emit / "package-project"
        kroot = base / "k"
        rust = base / "rust"
        for directory in (kroot / "dep", rust / "src", rust / "dep/src"):
            directory.mkdir(parents=True)
        k_dependency = kroot / "dep/dep.k"
        rust_dependency = rust / "dep/src/lib.rs"
        k_dep_source = "namespace dep;\nfn score(x: i64) -> i64 {{ x * 31 + {} }}\n"
        rust_dep_source = "pub fn score(x: i64) -> i64 {{ x * 31 + {} }}\n"
        k_dependency.write_text(k_dep_source.format(7))
        (kroot / "main.k").write_text('import dep from "./dep";\nfn main() { print(dep::score(19)); }\n')
        (rust / "Cargo.toml").write_text('[package]\nname="perf-app"\nversion="0.0.0"\nedition="2024"\n'
                                       '[workspace]\n[dependencies]\nperf-dep={path="dep"}\n'
                                       '[profile.release]\nopt-level=3\nlto="fat"\ncodegen-units=1\npanic="abort"\n')
        (rust / "src/main.rs").write_text('fn main() { println!("{}", perf_dep::score(19)); }\n')
        (rust / "dep/Cargo.toml").write_text('[package]\nname="perf-dep"\nversion="0.0.0"\nedition="2024"\n')
        rust_dependency.write_text(rust_dep_source.format(7))
        manifest = rust / "Cargo.toml"
        invoke([self.cargo, "generate-lockfile", "--offline", "--manifest-path", manifest], self.env)
        check = output(596)
        kbin = base / "app"
        kcommand = [self.k, "build", "--offline", *FAST_K, "--cc", self.cc, "-o", kbin, kroot / "main.k"]
        invoke(kcommand, self.env)
        worker = (PYTHON, FIXTURES / "package_cycle.py")
        def edited_dependency(command, dependency, template, binary, env):
            offset = 7

            def edit():
                nonlocal offset
                offset += 1
                dependency.write_text(template.format(offset))

            def check_edit(_result):
                expected = str(19 * 31 + offset)
                observed = invoke([binary], env)
                assert observed == expected, (dependency, expected, observed)

            return self.command(*command, env=env, prepare=edit, check=check_edit)

        cold, warm, edited = {}, {}, {}
        binaries = [kbin]
        for lto in RUST_LTO_MODES:
            env = {**self.env, "RUSTFLAGS": "-Ctarget-cpu=native",
                   "CARGO_PROFILE_RELEASE_LTO": "false" if lto == "off" else lto}
            target = base / f"rust-{lto}"
            command = (self.cargo, "build", "--release", "--offline", "--locked",
                       "--manifest-path", manifest, "--target-dir", target)
            invoke(command, env)
            binary = target / "release/perf-app"
            binaries.append(binary)
            cold[f"Cargo release LTO={lto}"] = self.command(*worker, "cargo", base, self.cargo,
                                                            manifest, check=check, env=env)
            warm[f"Cargo release LTO={lto}"] = self.command(*command, env=env)
            edited[f"Cargo release LTO={lto}"] = edited_dependency(
                command, rust_dependency, rust_dep_source, binary, env)
        self.case("package-clean", "包管理与构建", "离线解析一个本地依赖，空缓存构建并运行",
                  self.command(*worker, "k", base, self.k, self.cc, kroot / "main.k", check=check), cold, reps=3)
        warm_check = None
        if ((sys.platform == "darwin" and self.cc in (Path("/usr/bin/clang"), Path("/usr/bin/cc"))) or
                (sys.platform == "linux" and self.cc in (Path("/usr/bin/gcc"), Path("/usr/bin/cc")))):
            phase_report = invoke([*kcommand, "--stats"], self.env)
            expected_phases = "semantic checks 0, C emission 0, native compilation and linking 0"
            self.report["package_warm_phases"] = phase_report.splitlines()
            if "up to date " in phase_report:
                assert expected_phases in phase_report, phase_report
                warm_check = contains("up to date ")
        self.case("package-warm", "包管理与构建", "同一工程再次构建并验证复用",
                  self.command(*kcommand, check=warm_check), warm)
        for binary in binaries:
            assert invoke([binary], self.env) == "596"
        self.case("package-edit", "包管理与构建", "修改已构建工程的本地依赖，重建并核对产物",
                  edited_dependency(kcommand, k_dependency, k_dep_source, kbin, self.env), edited)

        build = self.emit / "runtime-cache-project"
        build.mkdir()
        ksrc, rsrc, expected = generate_program(build, 768)
        runtime_env = {**self.env, "K_HOME": str(build / "shared-runtime-home")}
        flags = ("-O3", "--cpu=native")
        prepared = (PYTHON, FIXTURES / "package_cycle.py", "k-runtime-warm", build,
                    self.k, self.cc, ksrc, *flags)
        assert invoke(prepared, runtime_env) == str(expected)
        check_build = output(expected)
        rust_build = {"rustc -O3 without LTO": self.command(*worker, "rustc", build, self.rustc, rsrc,
                                                          *rust_flags("off"), check=check_build)}
        self.case("build-cold-runtime-768", "构建", "新项目、空 K_HOME、编译并执行，双方关闭 LTO",
                  self.command(*worker, "k", build, self.k, self.cc, ksrc, *flags, check=check_build),
                  rust_build, reps=5, size=768)
        self.case("build-warm-runtime-768", "构建", "新产物、已预热运行时缓存，双方关闭 LTO",
                  self.command(*prepared, env=runtime_env, check=check_build), rust_build, reps=5, size=768)

    def protocols(self):
        lsp = self.emit / "lsp"
        lsp.mkdir()
        (lsp / "Cargo.toml").write_text('[package]\nname="module-perf"\nversion="0.0.0"\nedition="2024"\n[workspace]\n')
        # rust-analyzer discovers the Cargo root through src/main.rs.
        (lsp / "src").mkdir()
        k, rust = lsp / "main.k", lsp / "src/main.rs"
        k.write_text('fn target(x: i64) -> i64 { x * 2 + 1 }\nfn main() { print(target(7)); }\n')
        rust.write_text('fn target(x: i64) -> i64 { x * 2 + 1 }\nfn main() { println!("{}", target(7)); }\n')
        protocol = (PYTHON, FIXTURES / "protocols.py")
        # Both servers get the workspace root rather than the Rust source directory.
        count = 48
        self.case("lsp-interaction", "语言服务", "打开真实工程，逐项验证定义导航和悬停",
                  self.command(*protocol, "lsp", k, "klang", count, self.k, "lsp", check=output(count)),
                  {"rust-analyzer": self.command(*protocol, "lsp", rust, "rust", count, self.ra,
                                                check=output(count))}, reps=3)
        # debugserver can stall when attaching to an executable on an external volume.
        dap = Path(tempfile.mkdtemp(prefix="klang-perf-dap-")).resolve()
        lldb = Path(invoke(["/usr/bin/xcrun", "--find", "lldb-dap"], self.env))
        env = {**self.env, "K_LLDB_DAP": str(lldb), "K_HOME": str(dap / "home")}
        k, rust = dap / "main.k", dap / "main.rs"
        k.write_text("fn main() {\n    let value: i64 = 41;\n    print(value); // PERF_STOP\n}\n")
        rust.write_text('fn main() {\n    let value: i64 = 41;\n    println!("{}", value); // PERF_STOP\n}\n')
        kbin, rbin = dap / "k-dap-app", dap / "rust-dap-app"
        invoke([self.k, "build", "--offline", "--cc", self.cc, "--debug", "-o", kbin, k], env)
        invoke([self.rustc, "-g", "-Copt-level=0", "-o", rbin, rust], self.env)
        self.case("dap-debug-session", "调试适配器", "真实 LLDB，断点、栈帧和局部变量查询后继续",
                  self.command(*protocol, "dap", k, kbin, 12, self.k, "dap", check=output(36), env=env),
                  {"LLDB DAP / Rust": self.command(*protocol, "dap", rust, rbin, 12, lldb,
                                                   check=output(36), env=env)}, reps=3)
        node = Path(shutil.which("node")).resolve()
        tests = sorted((ROOT / "vscode/test").glob("*.test.js"))
        self.case("vscode-client-contracts", "VS Code 扩展", "编辑器适配和语言服务集成测试套件",
                  self.command(node, "--test", "--test-reporter=tap", *tests, check=contains("# fail 0"),
                               env={**self.env, "K_TEST_COMPILER": str(self.k)}), reps=3)

    def cordis(self, refs):
        binary = self.build / "extensions/cordis/k-cordis"
        for n in (8, 48):
            root = self.emit / f"cordis-{n}"
            root.mkdir()
            manifest = root / "cordis.json"
            nodes, choices, records = {}, {}, {}
            for i in range(n):
                service, provider = f"s{i}", f"p{i}"
                file = root / f"{provider}.dylib"
                payload = hashlib.shake_256(str(i).encode()).digest(65536)
                file.write_bytes(payload)
                records[service] = hashlib.sha256(payload).hexdigest()
                node = {"service": service, "version": 1, "library": file.name}
                if i + 1 < n:
                    node["requires"] = {f"s{i + 1}": {"minVersion": 1, "maxVersion": 1}}
                nodes[provider] = node
                choices[service] = provider
            manifest.write_text(json.dumps({"version": 2, "selections": choices, "providers": nodes}) + "\n")
            command = [binary, "resolve", "s0", "--manifest", manifest]
            def validate_k(result, expected=records, count=n):
                value = json.loads(result.out)
                assert value["identity"].startswith("sha256:")
                graph = value["graph"]
                assert len(graph["nodes"]) == count
                for node in graph["nodes"]:
                    assert node["sha256"] == expected[node["service"]], node
                edges = {(edge["from"], edge["to"]) for edge in graph["edges"]}
                assert edges == {(f"s{i}", f"s{i + 1}") for i in range(count - 1)}, graph
            expected = "\n".join([f"{name} {digest}" for name, digest in records.items()] +
                                 [",".join(reversed(records))])
            self.case(f"cordis-resolve-{n}", "Cordis", "同一依赖图、版本边界与 SHA-256；Rust 实现受测子集",
                      self.command(*command, check=validate_k),
                      {f"serde_json/sha2 ({variant})": self.command(ref, "cordis", manifest, check=output(expected))
                       for variant, ref in refs.items()}, size=n)
        ctest = Path(shutil.which("ctest")).resolve()
        for name, module, test in (
            ("cordis-activation", "Cordis", "cordis_(static_host|native_host|unit_test)"),
            ("cordis-reload", "Cordis 热替换与背压", "cordis_application_stream"),
            ("cordis-tcp", "Cordis TCP 宿主服务", "cordis_tcp_(receive|stream)"),
            ("cordis-transform", "源码转换与锁定构建", "cordis_(source_transform|locked_build)"),
            ("cordis-diagnostics", "Cordis 诊断提供者", "lsp_cordis_(diagnostics|protocol)"),
        ):
            self.case(name, module, "通过实际宿主和提供者执行已有契约夹具",
                      self.command(ctest, "--test-dir", self.build, "--output-on-failure", "-R",
                                   f"^{test}$", check=contains("100% tests passed")), reps=3)

    def profiles(self):
        for module, sources in (
            ("图形", ("gfx_render", "gfx_compute", "gfx_textures")),
            ("音频", ("audio_mixer", "audio_errors")),
            ("物理", ("physics_world", "physics_recording", "physics_queries")),
            ("UI", ("ui_widgets", "ui_render", "ui_edit")),
        ):
            for source in sources:
                directory = source.split("_")[0]
                path = ROOT / "test" / directory / (source + ".k")
                exe = self.emit / source
                expected = (ROOT / "test/expected" / (source + ".out")).read_text().strip()
                self.k_build(path, exe, *FAST_K)
                self.case(source, module, "实际原生模块契约及完整输出校验",
                          self.command(exe, check=output(expected)), reps=3)

    def extended_contracts(self):
        # The existing suites validate outputs across JIT, AOT and standalone execution.
        env = {**self.env, "PYTHONPATH": os.pathsep.join(str(ROOT / directory)
                                                       for directory in ("scripts", "test"))}
        driver = (
            "from importlib import import_module\n"
            "from pathlib import Path\n"
            "from sys import argv\n"
            "from tempfile import TemporaryDirectory\n"
            "from toolchain import CC\n"
            "module, compiler, clang, root = argv[1:]\n"
            "cc = CC('clang', clang, None, 'gcc', 'benchmark C compiler')\n"
            "with TemporaryDirectory(dir=root) as scratch:\n"
            "    getattr(import_module(module), 'check_' + module)(Path(compiler), cc, Path(scratch), jit=True)\n"
            "print('verified')\n"
        )
        for name, module in (("async_io", "宿主 OS I/O"), ("channel_async", "异步任务与运行时"),
                             ("tasks_combinators", "异步任务与运行时"), ("tensor_dlpack", "C ABI")):
            out = self.emit / name
            out.mkdir()
            self.case(name, module, "公开工具链编译和运行现有异步、取消或 ABI 契约",
                      self.command(PYTHON, "-c", driver, name, self.k, self.cc, out, env=env,
                                   check=output("verified")), reps=3)

        for name in ("stdlib_slot_pool_equivalence", "stdlib_slice_pool_model"):
            exe = self.emit / name
            self.k_build(ROOT / "test/stdlib" / f"{name}.k", exe, *FAST_K)
            expected = (ROOT / "test/expected" / f"{name}.out").read_text().strip()
            self.case(name, "资源所有权", "池分配、复用和释放的可执行模型",
                      self.command(exe, check=output(expected)), reps=3)

        stage_one = self.build / "generated/stage1"
        generated = self.emit / "selfhost"
        generated.mkdir()
        filenames = ("k_selfhost.c", "k_selfhost.h")
        expected = {}
        for name in filenames:
            with (stage_one / name).open("rb") as source:
                expected[name] = hashlib.file_digest(source, "sha256").digest()

        def verify_artifacts(_):
            for name in filenames:
                with (generated / name).open("rb") as source:
                    assert hashlib.file_digest(source, "sha256").digest() == expected[name], name

        self.case("selfhost-reemit", "自举编译器", "已安装编译器重新发射整套 C 与头文件，逐字节核对 Stage 1",
                  self.command("/bin/sh", "-c", 'cd "$1" || exit; shift; exec "$@"', "k-selfhost", ROOT,
                               self.k, "-o", generated / filenames[0], "--standalone", "--header",
                               generated / filenames[1], "--stdlib", "stdlib", "-O2", "src/k/selfhost.k",
                               check=verify_artifacts), reps=3)

    def delivery(self):
        package = self.emit / "k-release"
        archive = self.emit / "k-release.tar.gz"
        packaged_binary = package / self.k.name

        def verify_package(_):
            assert invoke([packaged_binary, "version"], self.env) == self.report["tools"]["k"]

        def verify_archive(_):
            with tempfile.TemporaryDirectory(prefix="archive-", dir=self.emit) as scratch:
                with tarfile.open(archive) as bundle:
                    bundle.extractall(scratch, filter="data")
                exe = Path(scratch) / package.name / self.k.name
                assert invoke([exe, "version"], self.env) == self.report["tools"]["k"]

        self.case("release-layout", "发行", "构建 Release 安装布局并验证打包后的编译器",
                  self.command(PYTHON, ROOT / "scripts/package_release.py", "--build", self.build,
                               "--config", "Release", "--cordis", "--out", package, check=verify_package,
                               prepare=lambda: shutil.rmtree(package) if package.exists() else None), reps=3)
        self.case("release-archive", "发行", "归档完整安装布局，并解包验证编译器可以启动",
                  self.command(PYTHON, ROOT / "scripts/archive_release.py", package, archive,
                               check=verify_archive), reps=3)
        self.report["release_archive_bytes"] = archive.stat().st_size
        site = self.emit / "site"
        self.case("documentation-site", "文档", "构建双语文档站点并检查页面链接",
                  self.command(PYTHON, ROOT / "docs/site/build.py", "--out", site, "--check",
                               check=contains("0 broken links"),
                               prepare=lambda: shutil.rmtree(site) if site.exists() else None), reps=3)
        examples = self.emit / "reference-examples"
        self.case("documentation-examples", "文档", "从公开语言参考提取示例、编译、运行并验证输出",
                  self.command(PYTHON, ROOT / "scripts/check_doc_examples.py", ROOT / "docs/reference.md",
                               "--out-dir", examples, "--exe", self.k, "--run", "--jobs", 4,
                               prepare=lambda: shutil.rmtree(examples) if examples.exists() else None), reps=3)


    def editor_host(self):
        if not self.args.vscode or not self.args.vscode_extensions:
            raise RuntimeError("editor-host needs --vscode and --vscode-extensions")
        app = self.args.vscode.resolve()
        extensions = self.args.vscode_extensions.resolve()
        cli = app.parent.parent / "Resources/app/bin/code"
        self.report["tools"]["vscode"] = invoke([cli, "--version"], self.env)
        self.report["tools"]["vscode_extensions"] = invoke(
            [cli, "--extensions-dir", extensions, "--list-extensions", "--show-versions"], self.env)
        prefix = (PYTHON, FIXTURES / "editor.py", app, self.k, self.ra, extensions)
        self.case("vscode-extension-host", "VS Code 扩展", "真实 VS Code 激活、保存、诊断、JIT 与 LSP",
                  self.command(*prefix, "contract", 1, check=output("verified")), reps=3)
        for count in (12, 48):
            check = output(count)
            rust_installed = any(extensions.glob("rust-lang.rust-analyzer-*"))
            self.case(f"vscode-hover-definition-{count}", "VS Code 扩展", "新编辑器进程和工作区，逐项验证游标查询",
                      self.command(*prefix, "klang", count, check=check),
                      {"VS Code rust-analyzer": self.command(*prefix, "rust", count, check=check)}
                      if rust_installed else None, reps=3, size=count)

    def portfolio(self):
        from paired import digest
        from run_bench import RUST_N, write_sized

        if self.args.frozen is None:
            raise RuntimeError("portfolio needs --frozen pointing to a passing paired suite")
        frozen = self.args.frozen.resolve()
        if json.loads((frozen / "report.json").read_text())["status"] != "passed":
            raise RuntimeError("the paired suite did not pass")
        manifest = json.loads((frozen / "manifest.json").read_text())
        alternatives = {
            "calc": ["calc_box.rs"], "graph-csr": ["graph_arena.rs", "graph_nested.rs"],
            "blur-rows": ["blur_index.rs"], "sexp-owned": ["sexp_arena.rs"],
            "lru-open": ["lru_hashmap.rs"], "respond-dto": ["respond_stream.rs"],
            "word-count": ["words_open.rs"],
        }
        newer = self.args.challenger_rustc
        if newer:
            self.report["tools"]["challenger_rustc"] = invoke([newer, "-Vv"], self.env)
        for item in manifest["workloads"]:
            for case in item["cases"]:
                name = item["id"]
                n = case["size"]
                previous = frozen / f"{name}-{n}"
                target = self.emit / f"candidate-{name}-{n}"
                target.mkdir()
                shutil.copyfile(ROOT / "bench/rust/bench.rs", target / "bench.rs")
                profiles = [(self.rustc, "thin")] + ([(newer, "fat"), (newer, "thin")] if newer else [])
                candidates = {"frozen Rust fat": previous / "rust-target/release/paired-bench"}
                for source in [item["rust"], *alternatives.get(name, ())]:
                    src = ROOT / "bench/rust" / source
                    trial = target / source
                    if item.get("input"):
                        shutil.copyfile(src, trial)
                    else:
                        write_sized(src, trial, n, RUST_N)
                    build_modes = profiles if source == item["rust"] else [(self.rustc, "fat"), (self.rustc, "thin")]
                    for rustc, lto in build_modes:
                        key = f"{rustc.parent.parent.name} {trial.stem} {lto}"
                        out = target / f"{trial.stem}-{rustc.parent.parent.name}-{lto}"
                        try:
                            invoke([rustc, "--edition=2021", *rust_flags(lto), "-o", out, trial], self.env)
                            candidates[key] = out
                        except (RuntimeError, OSError) as error:
                            print(f"Candidate build rejected: {key}: {str(error)[-900:]}", flush=True)
                arguments = []
                after = output(case["stdout"])
                prepare = None
                if item.get("input"):
                    arguments.append(previous / "input")
                    assert digest(arguments[0]) == case["input_sha256"]
                if item.get("input") == "file_copy":
                    copied = target / "copied"
                    arguments.append(copied)

                    def prepare(path=copied):
                        path.unlink(missing_ok=True)

                    def after(result, path=copied, spec=case):
                        output(spec["stdout"])(result)
                        assert path.is_file() and digest(path) == spec["input_sha256"], "copy digest mismatch"
                self.case(f"portfolio-{name}-{n}", f"运行时和标准库/{item['family']}",
                          "相同输出，先按独立校准试次选最快 Rust 候选",
                          self.command(previous / "k-app", *arguments, check=after, prepare=prepare),
                          {key: self.command(path, *arguments, check=after, prepare=prepare)
                           for key, path in candidates.items()}, size=n)


def ffi_checksum(n):
    state = 0
    for i in range(n):
        state = (state * 31 + i * 17) & 0xfffffff
    return state


def generate_program(root, n):
    k, rust = root / "main.k", root / "main.rs"
    ksrc, rsrc = [], []
    for i in range(n):
        expr = f"(x ^ {i + 13}) + {i} * 3"
        ksrc.append(f"fn part_{i}(x: i64) -> i64 {{ {expr} }}\n")
        rsrc.append(f"fn part_{i}(x: i64) -> i64 {{ {expr} }}\n")
    sequence = "\n".join(f"    total += part_{i}(input);" for i in range(n))
    ksrc.append(f"fn main() {{\n    var total: i64 = 0;\n    let input: i64 = 17;\n{sequence}\n    print(total);\n}}\n")
    rsrc.append(f'fn main() {{\n    let mut total: i64 = 0;\n    let input: i64 = 17;\n{sequence}\n'
                '    println!("{}", total);\n}\n')
    k.write_text("".join(ksrc), encoding="utf-8")
    rust.write_text("".join(rsrc), encoding="utf-8")
    return k, rust, sum((17 ^ (i + 13)) + i * 3 for i in range(n))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    for option in ("install", "build", "out", "rustc"):
        ap.add_argument("--" + option, type=Path, required=True)
    for option in ("wasi-clang", "wasmtime", "rust-wasi-sysroot"):
        ap.add_argument("--" + option, type=Path)
    ap.add_argument("--reps", type=int, default=9)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--vscode", type=Path)
    ap.add_argument("--vscode-extensions", type=Path)
    ap.add_argument("--frozen", type=Path, help="passing paired result directory for Rust candidate selection")
    ap.add_argument("--challenger-rustc", type=Path, help="second Rust compiler for the portfolio")
    ap.add_argument("--first", choices=("k", "rust"), default="k")
    ap.add_argument("--only", help="comma-separated groups")
    ap.add_argument("--fat-only", action="store_true", help="skip thin LTO candidates")
    args = ap.parse_args()
    if args.reps < 3 or args.warmup < 1:
        ap.error("use at least three measured rounds and one warmup")
    suite = Suite(args)
    refs = {}
    if any(suite.selected(g) for g in (
        "compiler", "native", "runtime", "runtime-holdouts", "channel-threads", "channel-contention",
        "tcp-latency", "serialization", "cordis"
    )):
        try:
            refs = suite.references(thin=not args.fat_only)
        except (AssertionError, OSError, RuntimeError, subprocess.TimeoutExpired) as error:
            suite.failure("build-rust-references", error)
    for group, call in (
        ("compiler", lambda: suite.source_tools(refs)),
        ("direct", suite.native_direct),
        ("native", lambda: suite.repo_workloads(refs) if refs else None),
        ("runtime", lambda: suite.repo_workloads(refs) if refs and not suite.selected("native") else None),
        ("serialization", lambda: suite.serialization(refs) if refs else None),
        ("runtime-holdouts", lambda: suite.runtime_holdouts(refs) if refs else None),
        ("channel-threads", lambda: suite.channel_threads(refs) if refs else None),
        ("channel-contention", lambda: suite.channel_contention(refs) if refs else None),
        ("tcp-latency", lambda: suite.tcp_latency(refs) if refs else None),
        ("wasi", suite.wasi),
        ("packages", suite.package_manager),
        ("editors", suite.protocols),
        ("editor-host", suite.editor_host if args.vscode else lambda: None),
        ("cordis", lambda: suite.cordis(refs)),
        ("contracts", suite.profiles),
        ("extended-contracts", suite.extended_contracts),
        ("delivery", suite.delivery),
        ("portfolio", suite.portfolio if args.frozen else lambda: None),
    ):
        if suite.selected(group):
            try:
                call()
            except (AssertionError, OSError, RuntimeError, subprocess.TimeoutExpired) as error:
                suite.failure(group, error)
    suite.save()
    return bool(suite.report["failures"])


if __name__ == "__main__":
    raise SystemExit(main())
