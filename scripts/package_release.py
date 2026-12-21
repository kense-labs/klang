#!/usr/bin/env python3
"""Lays out a release of the compiler from a CMake build of it, for
.github/workflows/release.yml, and as a way to try one locally.

The compiler finds what it needs beside its own binary when the build tree
it was built in is not there (main.cpp's StdlibDirs, jit.h's JitLibPath,
builtin.h's BuiltinSrcDir and BuiltinPackageLinkFile), so a release is one
directory:

  k[.exe]          the compiler, with the blessed packages compiled in
  stdlib/              the standard library (pure language core)
  include/klang/       native task driver for host components
  tcclib/              TinyCC's headers and support archive, for in-process runs
  native-runtime/      verified system compiler runtime objects on macOS and Linux
  pkg/<package>/       each builtin package's K sources, sidecar, docs and
                       license, without its vendored dependencies (third_party/);
                       lib/ holding the static libraries a `k build` of a
                       program using it links, and link-msvc.rsp and
                       link-cc.rsp naming them relative to themselves
  packages/            bundled packages that were not compiled in
  docs/, samples/      as in this tree (less the samples' test harness)
  vscode/              the prebuilt VS Code extension
  man/k.1          the help as a man page (k help --man)
  licenses/            the licenses of what the compiler and the packages'
                       libraries are built from
  README.md, LICENSE, LICENSE-APACHE, NOTICE

With --cordis, the optional Cordis
extension files are also included:
  k-cordis[.exe]       standalone Cordis graph resolver CLI (when built)
  include/cordis/      headers for native Cordis providers
  extensions/cordis/pkg/cordis.k
                       Cordis K bindings (auto-discovered when K_ENABLE_CORDIS=ON)
  lib/                 the Cordis host, providers and engine in that profile

Configure with -DK_BUILTIN_LIBS=all (or a subset) and build the configuration
given here first. Directory inventories use the files Git tracks, so nothing
a run left in samples/ or docs/ is shipped. If no packages are
compiled in, the release will omit the pkg/ directory.

  python scripts/package_release.py --build build --config Release --out dist/klang
"""

import argparse
from hashlib import sha256
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
EXE_SUFFIX = ".exe" if os.name == "nt" else ""

# What the samples directory holds for the test suite rather than for people.
SAMPLES_HARNESS = {"run_samples.py", "expected"}

LICENSE_NAME = re.compile(r"^(LICEN[CS]E|COPYING|RELICENSING)", re.IGNORECASE)


def fail(msg):
    sys.exit(f"package_release: {msg}")


def tracked(subdir):
    """Tracked paths under `subdir` that are present in the working tree."""
    out = subprocess.run(["git", "-C", str(REPO_ROOT), "ls-files", "-z", "--", subdir],
                         check=True, capture_output=True).stdout
    return [Path(p) for p in out.decode("utf-8").split("\0") if p and (REPO_ROOT / p).exists()]


def copy_file(src, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def copy_tracked(subdir, out, skip=()):
    for rel in tracked(subdir):
        parts = rel.relative_to(subdir).parts
        if parts[0] in skip:
            continue
        copy_file(REPO_ROOT / rel, out / rel)


def builtin_packages(build):
    """(name, source directory) of each package compiled into the compiler,
    from the build inventory kept by cmake/package.cmake."""
    inventory = build / "generated" / "builtin_package_sources.tsv"
    if inventory.exists():
        rows = [line.split("\t", 1) for line in inventory.read_text(encoding="utf-8").splitlines()]
        return [(name, Path(srcdir)) for name, srcdir in rows]
    # Also package builds made before the inventory was separate.
    header = build / "generated" / "builtin_packages.h"
    if not header.exists():
        fail(f"{header} is missing: configure {build} first")
    rows = re.findall(r'\{ "(\w+)", \w+, "([^"]*)",', header.read_text(encoding="utf-8"))
    return [(name, Path(srcdir)) for name, srcdir in rows]


def rsp_items(path):
    items = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if len(line) > 1 and line[0] == '"' and line[-1] == '"':
            line = line[1:-1]
        if line:
            items.append(line)
    return items


def rsp_text(items):
    return "".join((f'"{i}"' if " " in i else i) + "\n" for i in items)


def under(path, root):
    try:
        path.resolve().relative_to(root)
        return True
    except ValueError:
        return False


def package_libraries(name, rspdir, build, out):
    """Copies the libraries of the package's link closure that its build
    made into out/lib/ and writes its response files naming them there,
    relative to the response files; system libraries stay as they are."""
    build = build.resolve()
    copied = {}
    for style in ("msvc", "cc"):
        rsp = rspdir / f"link-{style}.rsp"
        if not rsp.exists():
            fail(f"{rsp} is missing: build the compiler in this configuration first")
        items = []
        for item in rsp_items(rsp):
            path = Path(item)
            if path.is_absolute() and path.is_file() and under(path, build):
                rel = f"lib/{path.name}"
                if copied.setdefault(rel, path.resolve()) != path.resolve():
                    fail(f"package {name}: two libraries named {path.name}")
                item = rel
            elif build.as_posix().lower() in item.replace("\\", "/").lower():
                fail(f"package {name}: {rsp} names the build tree in {item!r}, "
                     f"which a release cannot carry")
            items.append(item)
        (out / f"link-{style}.rsp").write_text(rsp_text(items), encoding="utf-8", newline="\n")
    for rel, src in copied.items():
        copy_file(src, out / rel)


def package_sources(name, srcdir, out):
    """The package as its repository has it, less version control and its
    vendored dependencies, whose license files go to licenses/."""
    if not (srcdir / f"{name}.k").is_file():
        fail(f"package {name}: {srcdir} has no {name}.k")
    for entry in sorted(srcdir.iterdir()):
        if entry.name.startswith(".git") or entry.name in {"third_party", "build", "__pycache__"}:
            continue
        if entry.is_dir():
            shutil.copytree(entry, out / entry.name, ignore=shutil.ignore_patterns("__pycache__"))
        else:
            copy_file(entry, out / entry.name)


def collect_licenses(third_party, out):
    if not third_party.is_dir():
        return
    for dep in sorted(third_party.iterdir()):
        if not dep.is_dir():
            continue
        for f in sorted(dep.iterdir()):
            if f.is_file() and LICENSE_NAME.match(f.name):
                copy_file(f, out / dep.name / f.name)


def package_cordis(build, config, out):
    cordis_src = REPO_ROOT / "extensions" / "cordis" / "src"
    for header in ("application.h", "diagnostics.h",
                   "tcp_read.h", "tcp_policy.h", "tcp_stream.h"):
        copy_file(cordis_src / header, out / "include/cordis" / header)
    pkg_src = REPO_ROOT / "extensions/cordis/pkg"
    pkg_dst = out / "extensions/cordis/pkg"
    for name in ("cordis.k", "cordis_cli.k"):
        copy_file(pkg_src / name, pkg_dst / name)
    shutil.copytree(pkg_src / "cli", pkg_dst / "cli")
    copy_file(REPO_ROOT / "extensions/cordis/examples/cli_demo.k", out / "extensions/cordis/examples/cli_demo.k")
    cli_name = "k-cordis" + EXE_SUFFIX
    cli = next((p for p in (build / "extensions/cordis" / config / cli_name,
                            build / "extensions/cordis" / cli_name,
                            build / config / cli_name,
                            build / cli_name) if p.exists()), None)
    if cli:
        copy_file(cli, out / cli_name)
    for ext_name in ("libk_cordis_ext.so", "libk_cordis_ext.dylib", "k_cordis_ext.dll"):
        ext = build / "extensions/cordis" / ext_name
        if ext.exists():
            copy_file(ext, out / "lib" / ext_name)


def package_macos_runtime(out):
    """Seed the first native build for the system Clang's release profiles."""
    cc = "/usr/bin/clang"
    version = subprocess.run([cc, "--version"], capture_output=True)
    if version.returncode or not version.stdout.startswith(b"Apple clang version "):
        print("system Apple Clang unavailable, skipping native runtime objects")
        return
    seed = out / "native-runtime"
    seed.mkdir()
    with tempfile.TemporaryDirectory(prefix="k-native-runtime-") as temp:
        source = Path(temp) / "k_runtime.c"
        preprocessed = Path(temp) / "k_runtime.i"
        subprocess.run([out / "k", "--emit-runtime", source], check=True)
        deployment_targets = ["default", "13.3"]
        host_version = platform.mac_ver()[0]
        if host_version and host_version not in deployment_targets:
            deployment_targets.append(host_version)
        native = "-mcpu=native" if platform.machine() == "arm64" else "-march=native"
        for profile in deployment_targets:
            env = dict(os.environ)
            if profile == "default":
                env.pop("MACOSX_DEPLOYMENT_TARGET", None)
            else:
                env["MACOSX_DEPLOYMENT_TARGET"] = profile
            for flags in (("-O2",), ("-O3",), ("-O3", native)):
                plan = subprocess.check_output([cc, *flags, "-###", "-c", "-x", "c", "-", "-o", "-",
                                                "-fdebug-compilation-dir=/", "-fcoverage-compilation-dir=/"],
                                               env=env, stderr=subprocess.STDOUT)
                plan_digest = sha256(plan).hexdigest()
                name = profile if flags == ("-O2",) and profile in ("default", "13.3") else f"profile-{plan_digest}"
                object_file = seed / (name + ".o")
                processed = subprocess.check_output([cc, *flags, "-E", "-P", source], env=env)
                preprocessed.write_bytes(processed)
                subprocess.run([cc, *flags, "-x", "cpp-output", "-c", preprocessed, "-o", object_file],
                               env=env, check=True)
                object_digest = sha256(object_file.read_bytes()).hexdigest()
                source_digest = sha256(processed).hexdigest()
                (seed / (name + ".stamp")).write_text(
                    f"k-native-runtime-v1\n{plan_digest}\n{object_digest}\n{source_digest}\n", encoding="ascii")


def gcc_cc1_build_id(cc, env):
    try:
        cc1 = os.fsdecode(subprocess.check_output(
            [cc, "-print-prog-name=cc1"], env=env, stderr=subprocess.DEVNULL,
        ).strip())
        if not os.path.isabs(cc1):
            return ""
        notes = subprocess.check_output(
            ["/usr/bin/readelf", "-n", cc1], env=env, stderr=subprocess.DEVNULL,
        )
    except (OSError, subprocess.CalledProcessError):
        return ""
    match = re.search(rb"Build ID: ([0-9a-f]+)\n", notes)
    return match[1].decode("ascii") if match else ""


def package_linux_runtime(out):
    """Seed runtime builds that use the release host's system GCC drivers."""
    env = dict(os.environ, LC_ALL="C")
    overrides = ("COMPILER_PATH", "GCC_EXEC_PREFIX", "GCC_COMPARE_DEBUG", "DEPENDENCIES_OUTPUT", "SUNPRO_DEPENDENCIES")
    if any(name in env for name in overrides):
        print("GCC overrides active, skipping native runtime objects")
        return
    drivers = []
    for cc in ("/usr/bin/cc", "/usr/bin/gcc"):
        if not Path(cc).is_file():
            continue
        version = subprocess.run([cc, "--version"], env=env, capture_output=True)
        if version.returncode == 0 and b"Free Software Foundation" in version.stdout:
            drivers.append(cc)
    if not drivers:
        print("system GCC unavailable, skipping native runtime objects")
        return

    seed = out / "native-runtime"
    profiles = [
        (optimization, *lto, *cpu)
        for optimization in ("-O2", "-O3")
        for lto in ((), ("-flto",))
        for cpu in ((), ("-march=native",))
    ]
    with tempfile.TemporaryDirectory(prefix="k-native-runtime-") as temp:
        source = Path(temp) / "k_runtime.c"
        object_file = Path(temp) / "k_runtime.o"
        subprocess.run([out / "k", "--emit-runtime", source], check=True)
        for cc in drivers:
            cc1_id = gcc_cc1_build_id(cc, env)
            for flags in profiles:
                lto = "-flto" in flags
                if lto and not cc1_id:
                    continue
                try:
                    plan = subprocess.check_output([cc, *flags, "-pipe", "-###", "-c", "-x", "c", "-", "-o", "-"],
                                                   env=env, stderr=subprocess.STDOUT)
                    processed = subprocess.check_output([cc, *flags, "-E", "-P", source], env=env)
                    source_digest = sha256(processed).hexdigest()
                    if lto:
                        # GCC records its working directory in the LTO sections.
                        # Feed the exact verified translation unit through stdin.
                        subprocess.run(
                            [cc, *flags, "-pipe", f"-frandom-seed=klang-runtime-{source_digest}",
                             "-x", "cpp-output", "-c", "-", "-o", object_file],
                            cwd="/", input=processed, env=env, check=True,
                        )
                    else:
                        subprocess.run([cc, *flags, "-pipe", "-c", source, "-o", object_file], env=env, check=True)
                except subprocess.CalledProcessError:
                    print(f"skipping native runtime profile for {cc} {' '.join(flags)}")
                    continue
                plan_digest = sha256(plan).hexdigest()
                object_digest = sha256(object_file.read_bytes()).hexdigest()
                packaged_object = seed / f"object-{object_digest}.o"
                if not packaged_object.is_file():
                    copy_file(object_file, packaged_object)
                if lto:
                    header = f"k-native-runtime-gcc-lto-v1\n{plan_digest}\n{cc1_id}\n"
                else:
                    header = f"k-native-runtime-v1\n{plan_digest}\n"
                (seed / f"profile-{plan_digest}.stamp").write_text(
                    f"{header}{object_digest}\n{source_digest}\n", encoding="ascii")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--build", default="build", help="the CMake build directory")
    ap.add_argument("--config", default="Release", help="the configuration that was built")
    ap.add_argument("--out", required=True, help="the release directory to write (replaced)")
    ap.add_argument("--cordis", action="store_true", help="include the optional Cordis extension files")
    args = ap.parse_args()
    build = Path(args.build).resolve()
    out = Path(args.out).resolve()
    exe_name = "k" + EXE_SUFFIX
    exe = next((p for p in (build / args.config / exe_name, build / exe_name) if p.exists()), None)
    if not exe:
        fail(f"no {exe_name} under {build} for {args.config}")
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)

    copy_file(exe, out / exe_name)
    if sys.platform == "darwin":
        package_macos_runtime(out)
    if args.cordis:
        package_cordis(build, args.config, out)
    copy_file(REPO_ROOT / "src/runtime/runtime_tasks.h", out / "include/klang/runtime_tasks.h")
    tcclib = build / "tcclib"
    if not (tcclib / "include" / "stddef.h").exists():
        fail(f"{tcclib} is incomplete: build the compiler first")
    shutil.copytree(tcclib, out / "tcclib")
    if sys.platform == "linux":
        package_linux_runtime(out)

    packages = builtin_packages(build)
    for name, srcdir in packages:
        pkgout = out / "pkg" / name
        package_sources(name, srcdir, pkgout)
        rspdir = build / "pkg" / name / args.config
        if rspdir.is_dir():
            package_libraries(name, rspdir, build, pkgout)
        collect_licenses(srcdir / "third_party", out / "licenses" / name)
        print(f"package {name}: from {srcdir}")

    licenses = build / "generated" / "builtin_package_licenses.tsv"
    if licenses.is_file():
        for line in licenses.read_text(encoding="utf-8").splitlines():
            package, dependency, filename = line.split("\t", 2)
            path = Path(filename)
            copy_file(path, out / "licenses" / package / dependency / path.name)

    builtins = {name for name, _ in packages}
    for srcdir in sorted((REPO_ROOT / "packages").iterdir()):
        if srcdir.name not in builtins and (srcdir / f"{srcdir.name}.k").is_file():
            package_sources(srcdir.name, srcdir, out / "packages" / srcdir.name)

    copy_tracked("stdlib", out)
    copy_tracked("docs", out)
    copy_tracked("samples", out, skip=SAMPLES_HARNESS)
    for rel in ("README.md", "LICENSE", "LICENSE-APACHE", "NOTICE", "vscode/klang-language.vsix",
                "vscode/README.md", "vscode/LICENSE"):
        copy_file(REPO_ROOT / rel, out / rel)
    collect_licenses(REPO_ROOT / "third_party", out / "licenses")
    man = subprocess.run([str(out / exe_name), "help", "--man"], capture_output=True)
    if man.returncode != 0 or not man.stdout.startswith(b".TH K 1"):
        fail(f"k help --man failed:\n{man.stderr.decode(errors='replace')}")
    (out / "man").mkdir()
    (out / "man" / "k.1").write_bytes(man.stdout)
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
