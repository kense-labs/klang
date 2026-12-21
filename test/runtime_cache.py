"""The build driver's shared runtime cache, usage report and eviction."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

import toolchain as tc


def check_linux_runtime_seed(exe, base):
    exe = Path(exe).resolve()
    base = Path(base).resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="released runtime ", dir=base) as tmp:
        root = Path(tmp)
        source = root / "main.k"
        source.write_text('fn main() { print(596); }\n', encoding="utf-8")
        env = dict(PATH="/usr/bin:/bin", LC_ALL="C.UTF-8", K_PROGRESS="plain")
        native = ("-O3", "--cpu=native")
        native_lto = (*native, "--lto")

        def build(name, flags, *, driver=exe, cc="/usr/bin/cc", seeded=True, extra_env=None):
            folder = root / name
            folder.mkdir()
            output = folder / "app"
            state = {**env, "K_HOME": str(folder / "home"), **(extra_env or {})}
            args = [driver, "build", "--offline", "--cc", cc, *flags, "-o", output, source]
            run = subprocess.run(args, cwd=root, env=state, capture_output=True, text=True, timeout=60)
            diagnostics = run.stdout + run.stderr
            used_seed = "using packaged runtime object" in diagnostics
            compiled = "compiling the runtime" in diagnostics
            if run.returncode or used_seed != seeded or compiled == seeded:
                raise RuntimeError(f"Linux runtime seed {name} expected hit={seeded}:\n{diagnostics}")
            result = subprocess.check_output([output], env=state, text=True, timeout=10)
            if result != "596\n":
                raise RuntimeError(f"Linux runtime seed {name}: unexpected output {result!r}")

        for driver_name in ("cc", "gcc"):
            for level in ("-O2", "-O3"):
                for flavor, flags in (
                    ("", ()), ("-native", ("--cpu=native",)),
                    ("-lto", ("--lto",)), ("-native-lto", ("--cpu=native", "--lto")),
                ):
                    build(f"{driver_name}{level}{flavor}", (level, *flags), cc=f"/usr/bin/{driver_name}")

        second = root / "second.k"
        shutil.copyfile(source, second)
        for flavor, flags in (("native", native), ("lto", native_lto)):
            common = [exe, "build", "--offline", "--cc", "/usr/bin/cc", *flags]
            shared_env = {**env, "K_HOME": str(root / f"concurrent-{flavor}")}
            outputs = root / f"first-{flavor}", root / f"second-{flavor}"
            with subprocess.Popen([*common, "-o", outputs[0], source], cwd=root, env=shared_env,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as worker:
                other = subprocess.run([*common, "-o", outputs[1], second], cwd=root, env=shared_env,
                                       capture_output=True, text=True, timeout=60)
                first, _ = worker.communicate(timeout=60)
            diagnostics = first + other.stdout + other.stderr
            if (worker.returncode or other.returncode or diagnostics.count("using packaged runtime object") != 1 or
                    "compiling the runtime" in diagnostics):
                raise RuntimeError(f"Linux runtime seed concurrent {flavor} builds failed:\n{diagnostics}")
            for output in outputs:
                if subprocess.check_output([output], env=shared_env, text=True, timeout=10) != "596\n":
                    raise RuntimeError("concurrent seeded build returned the wrong output")

        headers = root / "headers"
        headers.mkdir()
        (headers / "stdio.h").write_text(
            "#include_next <stdio.h>\nextern int k_seed_header_probe(void);\n", encoding="utf-8")
        build("header-change", native, seeded=False, extra_env={"CPATH": str(headers)})
        build("lto-header-change", native_lto, seeded=False, extra_env={"CPATH": str(headers)})

        wrapper = root / "custom-gcc"
        wrapper.write_text('#!/bin/sh\nexec /usr/bin/gcc "$@"\n', encoding="utf-8")
        wrapper.chmod(0o755)
        build("custom-driver", native, cc=wrapper, seeded=False)
        build("lto-custom-driver", native_lto, cc=wrapper, seeded=False)

        modified = root / "modified-release"
        modified.mkdir()
        shutil.copy2(exe, modified / "k")
        shutil.copytree(exe.parent / "stdlib", modified / "stdlib")
        seeds = modified / "native-runtime"
        originals = exe.parent / "native-runtime"
        shutil.copytree(originals, seeds)
        for name, field, replacement in (("plan-mismatch", 1, "0" * 64), ("invalid-digest", 2, "/" * 64)):
            for stamp in originals.glob("*.stamp"):
                lines = stamp.read_text().splitlines()
                target = field + int(field == 2 and lines[0] == "k-native-runtime-gcc-lto-v1")
                lines[target] = replacement
                (seeds / stamp.name).write_text("\n".join(lines) + "\n", encoding="ascii")
            build(name, native, driver=modified / "k", seeded=False)
            build(f"lto-{name}", native_lto, driver=modified / "k", seeded=False)
        for stamp in originals.glob("*.stamp"):
            lines = stamp.read_text().splitlines()
            if lines[0] == "k-native-runtime-gcc-lto-v1":
                lines[2] = "0" * len(lines[2])
                (seeds / stamp.name).write_text("\n".join(lines) + "\n", encoding="ascii")
        build("lto-compiler-mismatch", native_lto, driver=modified / "k", seeded=False)
        for stamp in originals.glob("*.stamp"):
            shutil.copyfile(stamp, seeds / stamp.name)
        for obj in seeds.glob("*.o"):
            obj.write_bytes(obj.read_bytes() + b"corrupt")
        build("object-corruption", native, driver=modified / "k", seeded=False)
        build("lto-object-corruption", native_lto, driver=modified / "k", seeded=False)


def check_executable_cache(exe, base):
    linux = sys.platform == "linux"
    compiler = "cc" if linux else "clang"
    env = dict(PATH="/usr/bin:/bin", K_PROGRESS="plain", LC_ALL="C")
    if linux:
        if not Path("/usr/bin/cc").is_file() or not Path("/usr/bin/ld").is_file():
            return False
        gcc = subprocess.run(["/usr/bin/cc", "--version"], env=env, capture_output=True, text=True)
        linker = subprocess.run(["/usr/bin/cc", "-Xlinker", "--help", "-o", "/dev/null"],
                                env=env, capture_output=True, text=True)
        if (gcc.returncode or "Free Software Foundation" not in gcc.stdout or
                linker.returncode or "--dependency-file FILE" not in linker.stdout + linker.stderr):
            return False
    elif sys.platform == "darwin":
        if (shutil.which("clang") != "/usr/bin/clang" or
                any(Path("/usr/local", p).exists() for p in ("include", "lib"))):
            return False
        sdk = subprocess.run(["xcrun", "--show-sdk-path"], capture_output=True, text=True)
        if sdk.returncode or not sdk.stdout.strip():
            return False
        if any((Path(sdk.stdout.strip()) / "usr/local" / p).exists() for p in ("include", "lib")):
            return False
    else:
        return False
    with tempfile.TemporaryDirectory(prefix="executable cache ", dir=base) as tmp:
        root = Path(tmp)
        home = root / "home"
        source, app = root / "app.k", root / "app"
        env["K_HOME"] = str(home)
        if "LLVM_PROFILE_FILE" in os.environ:
            env["LLVM_PROFILE_FILE"] = os.environ["LLVM_PROFILE_FILE"]
        cmd = [str(exe), "build", "--cc", compiler, "-O2", "-o", str(app), str(source)]

        def build(*args, hit=False, extra_env=None):
            r = subprocess.run(cmd + list(args), cwd=root, env=dict(env, **(extra_env or {})),
                               text=True, capture_output=True, timeout=60)
            output = r.stdout + r.stderr
            if r.returncode or ("up to date " in output) != hit:
                raise RuntimeError(f"executable cache: expected hit={hit}:\n{output}")
            return output

        def read_app():
            return subprocess.check_output([app], text=True, timeout=10)

        source.write_text('fn main() { print("first"); }\n')
        build()
        original = app.stat().st_mtime_ns
        build(hit=True)
        if app.stat().st_mtime_ns != original or read_app() != "first\n":
            raise RuntimeError("executable cache: an unchanged build changed the executable")
        phases = build("--stats", hit=True)
        if "semantic checks 0, C emission 0, native compilation and linking 0" not in phases:
            raise RuntimeError(f"executable cache: the source cache did not skip compilation:\n{phases}")
        tool_record = b"/usr/bin/ld"
        if linux:
            if "C compiler version probes 0" not in phases:
                raise RuntimeError(f"executable cache: the system GCC was probed again:\n{phases}")
        else:
            tool_record = b"T/bin/clang"
            sdk_dir = Path(sdk.stdout.strip()).parent
            xcode_sdk = "/Platforms/MacOSX.platform/Developer/SDKs"
            expected_clang = None
            if str(sdk_dir).endswith(xcode_sdk):
                expected_clang = Path(str(sdk_dir).removesuffix(xcode_sdk)) / "Toolchains/XcodeDefault.xctoolchain/usr/bin/clang"
            elif sdk_dir == Path("/Library/Developer/CommandLineTools/SDKs"):
                expected_clang = sdk_dir.parent / "usr/bin/clang"
            clang = subprocess.check_output(["/usr/bin/xcrun", "--find", "clang"], env=env, text=True).strip()
            if expected_clang is not None and Path(clang) == expected_clang and "C compiler version probes 0" not in phases:
                raise RuntimeError(f"executable cache: the default Apple compiler was probed again:\n{phases}")
        index = next(home.glob("build/prog/*/exe.inputs"))
        receipt = index.read_bytes()
        index.write_bytes(receipt[:-1])
        build()
        build(hit=True)
        if read_app() != "first\n":
            raise RuntimeError("executable cache: a truncated input record changed the executable")
        if linux:
            body = index.read_bytes()[:-64].split(b"\0")
            digest_field = body.index(b"-ldl") + 1
            key_digests = body[digest_field]
            if len(key_digests) != 128:
                raise RuntimeError("executable cache: missing GCC plan or source digest")
            for offset in (0, 64):
                body[digest_field] = key_digests[:offset] + b"0" * 64 + key_digests[offset + 64:]
                stale = b"\0".join(body)
                index.write_bytes(stale + hashlib.sha256(stale).hexdigest().encode())
                build()
                build(hit=True)
                if read_app() != "first\n":
                    raise RuntimeError("executable cache: a stale GCC digest changed the executable")
        body = index.read_bytes()[:-64].split(b"\0")
        body[body.index(tool_record) + 1] = b"missing"
        stale = b"\0".join(body)
        index.write_bytes(stale + hashlib.sha256(stale).hexdigest().encode())
        build()
        build(hit=True)
        build("--dry-run")
        build(hit=True)
        source.write_text('fn main() { print("second"); }\n')
        build()
        if read_app() != "second\n":
            raise RuntimeError("executable cache: a source edit kept the old executable")
        app.unlink()
        build()
        app.chmod(0o644)
        build()
        if read_app() != "second\n":
            raise RuntimeError("executable cache: the rebuilt executable did not run")
        runtime = next(home.glob("build/runtime/*/*/k_runtime.o"))
        os.utime(runtime, None)
        build()
        build(hit=True)
        with subprocess.Popen(cmd, cwd=root, env=env, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT) as worker:
            build(hit=True)
            output, _ = worker.communicate(timeout=60)
            if worker.returncode or b"up to date " not in output:
                raise RuntimeError(f"executable cache: concurrent hit:\n{tc.decode(output)}")
        source.write_text('fn main() { print("first"); }\n')
        other = root / "other.k"
        other.write_text('fn main() { print("other"); }\n')
        other_cmd = cmd[:-1] + [str(other)]
        with subprocess.Popen(other_cmd, cwd=root, env=env, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT) as worker:
            build()
            output, _ = worker.communicate(timeout=60)
            if worker.returncode:
                raise RuntimeError(f"executable cache: second root:\n{tc.decode(output)}")
        for command, expected in ((cmd, "first\n"), (other_cmd, "other\n")):
            subprocess.run(command, cwd=root, env=env, check=True, capture_output=True, timeout=60)
            if read_app() != expected:
                raise RuntimeError("executable cache: another root's binary was reused")
        build(extra_env={"CPATH": str(root)})

        dep_src = root / "dep" / "dep.k"
        dep_src.parent.mkdir()
        source.write_text('import dep from "./dep";\nfn main() { print(dep::answer()); }\n')
        dep_src.write_text('namespace dep;\nfn answer() -> i64 { 11 }\n')
        build()
        build(hit=True)
        if read_app() != "11\n":
            raise RuntimeError("executable cache: initial dependency output differs")
        stat = dep_src.stat()
        dep_src.write_text('namespace dep;\nfn answer() -> i64 { 22 }\n')
        os.utime(dep_src, ns=(stat.st_atime_ns, stat.st_mtime_ns))
        build()
        build(hit=True)
        if read_app() != "22\n":
            raise RuntimeError("executable cache: an edit with restored timestamp reused the binary")
        dep_src.unlink()
        missing = subprocess.run(cmd, cwd=root, env=env, capture_output=True, text=True, timeout=60)
        if not missing.returncode or "up to date " in missing.stdout + missing.stderr:
            raise RuntimeError("executable cache: a missing dependency reused the binary")

        source.write_text('fn main() { let value = 42; print(value as i64); }\n')
        for _ in range(2):
            run = subprocess.run(cmd, cwd=root, env=env, capture_output=True, text=True, timeout=60)
            if run.returncode or "warning" not in run.stdout + run.stderr:
                raise RuntimeError(f"executable cache: a repeated build lost its warning:\n{run.stdout}{run.stderr}")

        source.write_text('fn main() { print("driver"); }\n')
        build()
        build(hit=True)
        tools = root / "tools"
        tools.mkdir()
        wrapper = tools / compiler
        wrapper.write_text('#!/bin/sh\nprintf "%s\\n" "$1" >> "$K_CACHE_DRIVER_LOG"\n'
                           f'exec /usr/bin/{compiler} "$@"\n')
        wrapper.chmod(0o755)
        log = root / "driver.log"
        build(extra_env={"PATH": str(tools) + os.pathsep + env["PATH"], "K_CACHE_DRIVER_LOG": str(log)})
        if "--version" not in log.read_text().splitlines() or read_app() != "driver\n":
            raise RuntimeError("executable cache: changing the compiler selection skipped the probe")
        if linux:
            fast = ("--cc", "gcc", "-O3", "--lto", "--cpu=native")
            build(*fast)
            phases = build(*fast, "--stats", hit=True)
            if ("semantic checks 0, C emission 0, native compilation and linking 0" not in phases or
                    "C compiler version probes 0" not in phases):
                raise RuntimeError("executable cache: GNU LTO did not skip the build")
            if read_app() != "driver\n":
                raise RuntimeError("executable cache: native GCC LTO executable differed")
        return True


def check_runtime_cache(exe, cc, base):
    base = Path(base).resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="runtime-cache-", dir=base) as tmp:
        root = Path(tmp)
        compiler = root / ("cache-cc" + tc.EXE_SUFFIX)
        ok, log = cc.compile(Path(__file__).with_name("runtime_cache_cc.c"), compiler)
        if not ok:
            raise RuntimeError(log)
        # A clang-cl basename selects MSVC flag spelling without importing
        # Visual Studio's environment. The probe understands both styles.
        msvc = root / ("clang-cl" + tc.EXE_SUFFIX)
        shutil.copy2(compiler, msvc)
        for driver in (compiler, msvc):
            for debug in (False, True):
                case = root / f"{driver.stem}-{'debug' if debug else 'release'}"
                case.mkdir()
                _check_case(exe, driver, case, debug)


def _check_case(exe, compiler, base, debug):
    home = base / "home"
    env = dict(os.environ, K_HOME=str(home), K_CACHE_TEST=str(base))
    for name in ("CPATH", "C_INCLUDE_PATH", "CL", "_CL_", "CCC_OVERRIDE_OPTIONS"):
        env.pop(name, None)
    flags = ["--debug"] if debug else []

    def command(name, extra=()):
        project = base / name
        project.mkdir(exist_ok=True)
        source = project / f"{name}.k"
        tc.write_text(source, 'fn main() { print("cache"); }\n')
        return [str(arg) for arg in (exe, "build", "--cc", compiler, *flags, *extra,
                                    "-o", project / (name + tc.EXE_SUFFIX), source)]

    def run(name, extra=(), extra_env=None):
        args = command(name, extra)
        return subprocess.run(args, cwd=Path(args[-1]).parent, env=dict(env, **(extra_env or {})),
                              capture_output=True, text=True, errors="replace", timeout=30)

    def start(name):
        args = command(name)
        return subprocess.Popen(args, cwd=Path(args[-1]).parent, env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def require(good, message):
        if not good:
            raise RuntimeError(f"runtime cache ({base.name}): {message}")

    def cached_objects():
        return list(home.glob("build/runtime/*/*/k_runtime.o")) + \
               list(home.glob("build/runtime/*/*/k_runtime.obj"))

    def wait_for(predicate, message):
        deadline = time.monotonic() + 20
        while not predicate():
            require(time.monotonic() < deadline, message)
            time.sleep(0.01)

    def cache(*args):
        result = subprocess.run([str(exe), "cache", *args, "--json"], cwd=base, env=env,
                                capture_output=True, text=True, timeout=30)
        require(result.returncode == 0, result.stdout + result.stderr)
        return json.loads(result.stdout)

    def entry_bytes(entry):
        return sum(p.stat().st_size for p in entry.rglob("*") if p.is_file() and not p.is_symlink())

    require(cache("stats")["total_bytes"] == 0 and not home.exists(),
            "stats created a cache directory")
    dry = run("dry", ["--dry-run"])
    require(dry.returncode == 0 and "k_runtime" in dry.stdout + dry.stderr,
            dry.stdout + dry.stderr)
    require(not (home / "build/runtime").exists(), "dry run changed the runtime cache")

    (base / "fail").touch()
    failed = run("failed")
    require(failed.returncode != 0 and
            "intentional runtime compile failure" in failed.stdout + failed.stderr,
            failed.stdout + failed.stderr)
    require(not cached_objects(), "a failed compile published an object")
    logs = list(home.glob("build/runtime/*/*/cc.log"))
    require(len(logs) == 1 and "intentional runtime compile failure" in logs[0].read_text(),
            "failed compile did not preserve its diagnostic log")
    (base / "fail").unlink()
    before = set(base.glob("started-*"))

    workers = []
    try:
        # The first retry leaves a partial object on disk while the other
        # builders start. Neither a cache hit nor a second writer may use it.
        workers.append(start("concurrent_0"))
        wait_for(lambda: set(base.glob("started-*")) != before,
                 "runtime compiler did not start")
        require(not cached_objects(), "an unfinished object became a cache hit")
        for i in range(1, 4):
            workers.append(start(f"concurrent_{i}"))
        wait_for(lambda: len(list(home.glob("build/prog/*/concurrent_*.c"))) == 4,
                 "concurrent builders did not generate their programs")
        (base / "release").touch()
        for worker in workers:
            output, _ = worker.communicate(timeout=30)
            require(worker.returncode == 0, tc.decode(output))
    finally:
        (base / "release").touch()
        for worker in workers:
            if worker.poll() is None:
                worker.kill()
            worker.communicate()

    require(len(set(base.glob("started-*")) - before) == 1,
            "concurrent builders compiled the same runtime more than once")
    objects = cached_objects()
    require(len(objects) == 1 and objects[0].read_text() == "complete",
            "runtime object was not published after compilation")
    for i in range(4):
        name = f"concurrent_{i}"
        require((base / name / (name + tc.EXE_SUFFIX)).read_text() == "linked",
                "a concurrent project did not link")
    stamp = objects[0].stat().st_mtime_ns
    warm = run("warm")
    require(warm.returncode == 0, warm.stdout + warm.stderr)
    require(objects[0].stat().st_mtime_ns == stamp and
            len(set(base.glob("started-*")) - before) == 1,
            "a warm build recompiled the runtime")

    variant_env = {"SDKROOT": str(base / "sdk")}
    alternate = run("alternate", extra_env=variant_env)
    require(alternate.returncode == 0, alternate.stdout + alternate.stderr)
    original = objects[0]
    alternatives = set(cached_objects()) - {original}
    require(len(alternatives) == 1, "a different SDK selection reused the cached runtime")
    alternate_object = alternatives.pop()

    legacy = home / "build/runtime/old-runtime/old-tool/k_runtime"
    package = home / "build/pkg/local/dependency/native.o"
    checkout = home / "pkg/locked/source.k"
    for path in (legacy, package, checkout):
        path.parent.mkdir(parents=True)
        path.write_bytes(b"keep")
    runtime_bytes = entry_bytes(original.parent.parent) + entry_bytes(alternate_object.parent.parent)
    if not tc.IS_WINDOWS:
        # A valid-looking entry name cannot redirect the pruner outside its store.
        linked_entry = home / "build/runtime" / ("v1-" + "0" * 64)
        linked_entry.symlink_to(checkout.parent, target_is_directory=True)

    stats = cache("stats")
    groups = stats["groups_bytes"]
    require(stats["managed_runtime_bytes"] == runtime_bytes and groups["runtime"] == runtime_bytes + 4,
            f"incorrect runtime accounting: {stats}")
    require(groups["native_packages"] == 4 and groups["git_checkouts"] == 4 and
            groups["project_builds"] > 0 and stats["total_bytes"] == sum(groups.values()),
            f"incorrect cache accounting: {stats}")

    (base / "pause-link").touch()
    with start("in_use") as worker:
        try:
            wait_for(lambda: (base / "link-started").exists(), "native link did not start")
            in_use = entry_bytes(original.parent.parent)
            report = cache("prune", "--budget", str(in_use))
            require(original.is_file() and not alternate_object.exists() and
                    report["reclaimed_bytes"] == runtime_bytes - in_use and
                    report["remaining_bytes"] == in_use and report["budget_met"],
                    f"did not meet budget with a live link: {report}")
            report = cache("prune", "--budget", "0")
            require(original.is_file() and report["reclaimed_bytes"] == 0 and
                    report["remaining_bytes"] == report["skipped_in_use_bytes"] == in_use and
                    not report["budget_met"], f"did not report the protected bytes: {report}")
        finally:
            (base / "finish-link").touch()
        output, _ = worker.communicate(timeout=30)
        require(worker.returncode == 0, tc.decode(output))

    rebuilt = run("rebuilt", ["--offline"], variant_env)
    require(rebuilt.returncode == 0 and alternate_object.read_text() == "complete",
            rebuilt.stdout + rebuilt.stderr)
    report = cache("prune", "--budget", "0")
    require(report["budget_met"] and report["remaining_bytes"] == 0 and
            report["reclaimed_bytes"] == report["before_bytes"],
            f"idle cache did not meet budget: {report}")
    require(all(p.read_bytes() == b"keep" for p in (legacy, package, checkout)),
            "prune changed data outside the managed cache")
