#!/usr/bin/env python3
"""Targeted CLI, toolchain, cache, format, and build-driver coverage suite."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile


def run_k(exe: Path, args: list[str], *, cwd: Path | None = None, env: dict | None = None):
    return subprocess.run(
        [str(exe), *args],
        cwd=cwd,
        env=env,
        capture_output=True,
        text=True,
    )


def make_exec(path: Path, script: str):
    path.write_text(script, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def check_tools_coverage(exe: Path):
    exe = Path(exe).resolve()
    base_env = os.environ.copy()

    with tempfile.TemporaryDirectory(prefix="k_tools_cov_") as td:
        root = Path(td)
        khome = root / "khome"
        khome.mkdir()
        env = base_env.copy()
        env["K_HOME"] = str(khome)

        prog = root / "hello.k"
        prog.write_text("fn main() { print(42); }\n", encoding="utf-8", newline="\n")
        prog2 = root / "hello2.k"
        prog2.write_text("fn main() { print(99); }\n", encoding="utf-8", newline="\n")

        # 1. Builtin link flags (`--gfx-link`, `--physics-link`, invalid)
        r_tc0 = run_k(exe, ["toolchain", "--json"], env=env)
        assert r_tc0.returncode == 0, r_tc0
        builtins = set(json.loads(r_tc0.stdout).get("builtin", []))
        r = run_k(exe, ["--gfx-link", "cc"], env=env)
        if "gfx" in builtins:
            assert r.returncode == 0 and r.stdout.strip().endswith(".rsp"), r
        else:
            assert r.returncode != 0 and "without the package gfx" in r.stderr, r
        r = run_k(exe, ["--physics-link", "cc"], env=env)
        if "physics" in builtins:
            assert r.returncode == 0 and r.stdout.strip().endswith(".rsp"), r
        else:
            assert r.returncode != 0 and "without the package physics" in r.stderr, r
        r = run_k(exe, ["--gfx-link", "bogus"], env=env)
        assert r.returncode != 0, r

        # 2. `k toolchain` (human-readable + --json + K_CC error/unknown + K_HOME/config)
        r = run_k(exe, ["toolchain"], env=env)
        assert r.returncode == 0 and "C compiler:" in r.stdout, r
        r = run_k(exe, ["toolchain", "--json"], env=env)
        assert r.returncode == 0 and '"cc"' in r.stdout, r

        env_bad_cc = env.copy()
        env_bad_cc["K_CC"] = str(root / "no_such_cc")
        r = run_k(exe, ["toolchain", "--json"], env=env_bad_cc)
        assert '"cc": null' in r.stdout and "cc_error" in r.stdout, r

        env_unk_cc = env.copy()
        env_unk_cc["K_CC"] = "unknown_cc_name_xyz"
        r = run_k(exe, ["toolchain"], env=env_unk_cc)
        assert "unknown C compiler name" in r.stdout or "unknown C compiler name" in r.stderr, r

        # Fake `gcc` and fake `cl.exe` for toolchain probing paths (POSIX shell shims)
        if os.name == "posix":
            fake_gcc = root / "fake-gcc"
            make_exec(fake_gcc, '#!/bin/sh\necho "gcc (Fake) 14.1.0"\n')
            env_gcc = env.copy()
            env_gcc["K_CC"] = str(fake_gcc)
            r = run_k(exe, ["toolchain", "--json"], env=env_gcc)
            assert '"gcc"' in r.stdout, r

            fake_cl = root / "cl.exe"
            make_exec(fake_cl, '#!/bin/sh\necho "Microsoft (R) C/C++ Optimizing Compiler Version 19.40.0"\n')
            env_cl = env.copy()
            env_cl["K_CC"] = str(fake_cl)
            env_cl["VCToolsVersion"] = "14.40"
            r = run_k(exe, ["toolchain", "--json"], env=env_cl)
            assert "MSVC" in r.stdout, r

            # K_HOME/config with `cc = ...` (clear K_CC so K_HOME/config is consulted)
            (khome / "config").write_text(f'cc = "{fake_gcc.as_posix()}";\n', encoding="utf-8")
            env_cfg = env.copy()
            env_cfg.pop("K_CC", None)
            r = run_k(exe, ["toolchain"], env=env_cfg)
            assert "K_HOME/config" in r.stdout, r
            # Malformed K_HOME/config triggers toolchain CompileError path (src/main.cpp)
            (khome / "config").write_text('bad_key = "oops";\n', encoding="utf-8")
            r_bad_cfg = run_k(exe, ["toolchain"], env=env_cfg)
            assert r_bad_cfg.returncode != 0, r_bad_cfg
            (khome / "config").unlink()
        elif os.name == "nt":
            # Windows toolchain discovery paths in src/toolchain.h (L410-462) & src/build.h (L394-395)
            fake_bin = root / "win_fake_cc"
            fake_bin.mkdir()
            (fake_bin / "cl.cmd").write_text(
                "@echo Microsoft (R) C/C++ Optimizing Compiler Version 19.40.0\r\n", encoding="utf-8"
            )
            (fake_bin / "clang-cl.cmd").write_text("@echo clang version 19.0.0\r\n", encoding="utf-8")
            (fake_bin / "gcc.cmd").write_text("@echo gcc (Fake) 14.1.0\r\n", encoding="utf-8")
            (fake_bin / "cc.cmd").write_text("@echo cc (Fake) 1.0.0\r\n", encoding="utf-8")
            empty_dir = root / "win_empty_dir"
            empty_dir.mkdir()
            fake_pf = root / "win_fake_pf"
            llvm_bin = fake_pf / "LLVM" / "bin"
            llvm_bin.mkdir(parents=True)
            src_stub = Path(os.environ.get("SystemRoot", r"C:\Windows")) / "System32" / "where.exe"
            if src_stub.is_file():
                shutil.copy2(src_stub, llvm_bin / "clang.exe")

            base_win_env = env.copy()
            base_win_env.pop("K_CC", None)

            # 1. msvc / clang-cl / gcc / cc found on PATH
            env_path_cc = base_win_env.copy()
            env_path_cc["PATH"] = str(fake_bin)
            env_path_cc["ProgramFiles(x86)"] = str(empty_dir)
            for req_cc in ("msvc", "clang-cl", "gcc", "cc"):
                ec = env_path_cc.copy()
                ec["K_CC"] = req_cc
                r = run_k(exe, ["toolchain", "--json"], env=ec)
                assert r.returncode == 0, (req_cc, r)

            # 2. clang found in VS LLVM (if installed) and in ProgramFiles\LLVM\bin\clang.exe
            env_vs_clang = base_win_env.copy()
            env_vs_clang["PATH"] = str(empty_dir)
            env_vs_clang["K_CC"] = "clang"
            run_k(exe, ["toolchain", "--json"], env=env_vs_clang)

            if (llvm_bin / "clang.exe").is_file():
                env_pf_clang = base_win_env.copy()
                env_pf_clang["PATH"] = str(empty_dir)
                env_pf_clang["ProgramFiles(x86)"] = str(empty_dir)
                env_pf_clang["ProgramFiles"] = str(fake_pf)
                env_pf_clang["K_CC"] = "clang"
                r = run_k(exe, ["toolchain", "--json"], env=env_pf_clang)
                assert r.returncode == 0 and "Program Files" in r.stdout, r

            # 3. msvc via ImportVcvars when cl is not on PATH
            env_vcvars = base_win_env.copy()
            env_vcvars["PATH"] = str(empty_dir)
            env_vcvars["K_CC"] = "msvc"
            run_k(exe, ["toolchain", "--json"], env=env_vcvars)

            # 4. Default --shared .dll output path in src/build.h (L394-395)
            sh_prog = root / "sh_lib.k"
            sh_prog.write_text("export fn add(a: i64, b: i64) -> i64 {\n    return a + b;\n}\n", encoding="utf-8")
            r_sh = run_k(exe, ["build", "--shared", "--dry-run", str(sh_prog)], env=env)
            assert r_sh.returncode == 0, r_sh

        # 3. `k cache` subcommands: stats (human + --json), managed native dep files (L79-80),
        #    zero-byte runtime marker entry (L231-233), unknown subcommand, help
        h1 = "v1-" + "1" * 64
        h2 = "v1-" + "2" * 64
        art_dir = khome / "build" / "native" / h1
        (art_dir / "output").mkdir(parents=True)
        (art_dir / "output" / "blob.bin").write_bytes(b"A" * 4096)
        (art_dir / "dependencies").mkdir(parents=True)
        (art_dir / "dependencies" / "dep.stamp").write_bytes(b"D" * 256)
        art_marker = khome / "build" / "native" / h2 / "output"
        art_marker.mkdir(parents=True)
        (art_marker / "aot-runtime-dependencies").write_text("keep\n", encoding="utf-8")
        rt_dir = khome / "build" / "runtime" / ("v1-" + "3" * 64)
        rt_dir.mkdir(parents=True, exist_ok=True)
        (rt_dir / "k_runtime.o").write_bytes(b"B" * 128)
        r = run_k(exe, ["cache", "stats"], env=env)
        assert r.returncode == 0 and "K_HOME" in r.stdout, r
        r = run_k(exe, ["cache", "stats", "--json"], env=env)
        assert r.returncode == 0 and json.loads(r.stdout), r
        for bud in ("1024", "0"):
            r = run_k(exe, ["cache", "prune", "--budget", bud], env=env)
            assert r.returncode == 0 and "managed artifacts" in r.stdout, (bud, r)
        r = run_k(exe, ["cache", "prune", "--budget", "notanumber"], env=env)
        assert r.returncode != 0, r
        r = run_k(exe, ["cache", "stats", "bogus_arg"], env=env)
        assert r.returncode != 0 and "unexpected cache argument" in r.stderr, r
        r = run_k(exe, ["cache", "bogus_subcmd"], env=env)
        assert r.returncode != 0 and "usage: k cache" in r.stderr, r
        r = run_k(exe, ["cache"], env=env)
        assert r.returncode != 0, r

        # 4. `k format` CLI errors (`--check --verify`, missing dir/file, internal error recovery)
        r = run_k(exe, ["format", "--check", "--verify", str(prog)], env=env)
        assert r.returncode == 2 and "not both" in r.stderr, r
        env_fmt_fault = env.copy()
        env_fmt_fault["K_TEST_FAULT_INJECT"] = "format.layout"
        r = run_k(exe, ["format", "--check", str(prog)], env=env_fmt_fault)
        # In coverage builds this hits RunFormat internal error (rc == 2); in normal builds seam is off (rc == 0).
        assert r.returncode in (0, 2), r
        r = run_k(exe, ["format", str(root / "no_such_path_xyz.k")], env=env)
        assert r.returncode == 2 and ("cannot open" in r.stderr or "cannot read" in r.stderr), r
        if os.name == "posix" and os.geteuid() != 0:
            unreadable_dir = root / "no_perm_dir"
            unreadable_dir.mkdir()
            unreadable_file = root / "no_perm.k"
            unreadable_file.write_text("fn main() {}\n", encoding="utf-8")
            unreadable_dir.chmod(0)
            unreadable_file.chmod(0)
            try:
                r = run_k(exe, ["format", str(unreadable_dir)], env=env)
                assert r.returncode == 2 and "cannot read the directory" in r.stderr, r
                r = run_k(exe, ["format", str(unreadable_file)], env=env)
                assert r.returncode == 2 and "cannot read" in r.stderr, r
            finally:
                unreadable_dir.chmod(0o700)
                unreadable_file.chmod(0o600)

        # 5. `k build` default output path (no -o), --shared default output, CPATH identity,
        #    failing C compiler, --stack-reserve (K/M/G/bad), WASI target with fake clang
        r = run_k(exe, ["build", str(prog)], cwd=root, env=env)
        hello_bin = root / ("hello.exe" if os.name == "nt" else "hello")
        assert r.returncode == 0 and hello_bin.is_file(), r
        lib_prog = root / "libhello.k"
        lib_prog.write_text("export fn add_exp(a: i64, b: i64) -> i64 { a + b }\n", encoding="utf-8", newline="\n")
        r = run_k(exe, ["build", "--shared", str(lib_prog)], cwd=root, env=env)
        assert r.returncode == 0, r
        env_cpath = env.copy()
        env_cpath["CPATH"] = str(root)
        r = run_k(exe, ["build", "--dry-run", str(prog), "-o", str(root / "hello_cp")], env=env_cpath)
        assert r.returncode == 0, r
        if os.name == "posix":
            fail_cc = root / "fail-cc"
            make_exec(
                fail_cc,
                '#!/bin/sh\n'
                'if [ "$1" = "--version" ]; then echo "clang version 19.0.0"; exit 0; fi\n'
                'echo "forced cc error" >&2; exit 1\n',
            )
            r = run_k(exe, ["build", "--cc", str(fail_cc), str(prog), "-o", str(root / "fail_out")], env=env)
            assert r.returncode != 0, r
        for sz in ("64K", "4M", "1G"):
            r = run_k(exe, ["build", "--dry-run", "--stack-reserve", sz, str(prog), "-o", str(root / "hello_sr")], env=env)
            assert r.returncode == 0, (sz, r)
        r = run_k(exe, ["build", "--stack-reserve", "badsize", str(prog), "-o", str(root / "hello_sr")], env=env)
        assert r.returncode != 0, r

        # Fake WASI clang via --cc: first producing valid wasm magic, then invalid output!
        if os.name == "posix":
            fake_wasi_ok = root / "wasi-clang-ok"
            make_exec(
                fake_wasi_ok,
                '#!/bin/sh\n'
                'if [ "$1" = "--version" ]; then echo "clang version 19.0.0"; exit 0; fi\n'
                'out=""\n'
                'while [ $# -gt 0 ]; do\n'
                '  if [ "$1" = "-o" ]; then shift; out="$1"; fi\n'
                '  shift\n'
                'done\n'
                'if [ -n "$out" ]; then printf "\\000asm\\001\\000\\000\\000" > "$out"; fi\n',
            )
            r = run_k(exe, ["build", "--target", "wasm32-wasip1", "--cc", str(fake_wasi_ok), str(prog)], cwd=root, env=env)
            assert r.returncode == 0 and (root / "hello.wasm").is_file(), r

            fake_wasi_bad = root / "wasi-clang-bad"
            make_exec(
                fake_wasi_bad,
                '#!/bin/sh\n'
                'if [ "$1" = "--version" ]; then echo "clang version 19.0.0"; exit 0; fi\n'
                'out=""\n'
                'while [ $# -gt 0 ]; do\n'
                '  if [ "$1" = "-o" ]; then shift; out="$1"; fi\n'
                '  shift\n'
                'done\n'
                'if [ -n "$out" ]; then printf "NOT_WASM_BYTES" > "$out"; fi\n',
            )
            r = run_k(exe, ["build", "--target", "wasm32-wasip1", "--cc", str(fake_wasi_bad), str(prog), "-o", str(root / "bad.wasm")], env=env)
            assert r.returncode != 0 and "WebAssembly executable" in r.stderr, r

        # 6. Precompiled Apple runtime cache paths (`runtime/apple/default.{o,stamp}`)
        if sys.platform == "darwin":
            staged_bin_dir = root / "staged_k"
            staged_bin_dir.mkdir()
            staged_exe = staged_bin_dir / "k"
            try:
                os.link(exe, staged_exe)
            except OSError:
                shutil.copy2(exe, staged_exe)
            apple_rt = staged_bin_dir / "runtime" / "apple"
            apple_rt.mkdir(parents=True)
            (apple_rt / "default.o").write_bytes(b"fake-obj")
            (apple_rt / "default.stamp").write_text("bad-stamp\n", encoding="utf-8")
            env_apple = env.copy()
            env_apple["K_HOME"] = str(root / "khome_apple1")
            env_apple.pop("K_INSTRUMENT_RUNTIME_DIR", None)
            env_apple.pop("K_CC", None)
            # First run with mismatched stamp + verbose -> exercises probe & stamp check fallback
            r = run_k(staged_exe, ["build", "-v", str(prog), "-o", str(root / "apple_out1")], env=env_apple)
            assert r.returncode == 0, r
            # Second run with TOOLCHAINS env guard set -> hits env guard in FindPrecompiledAppleRuntime
            env_apple_guard = env_apple.copy()
            env_apple_guard["K_HOME"] = str(root / "khome_apple2")
            env_apple_guard["TOOLCHAINS"] = "default"
            r = run_k(staged_exe, ["build", str(prog), "-o", str(root / "apple_out2")], env=env_apple_guard)
            assert r.returncode == 0, r

        # 6b. Live progress bar on a real PTY (covers progress.cpp ANSI escape stripping & line clipping)
        if os.name == "posix":
            import pty
            import select
            slow_cc = root / "slow-cc"
            make_exec(
                slow_cc,
                '#!/bin/sh\n'
                'if [ "$1" = "--version" ]; then echo "clang version 19.0.0"; exit 0; fi\n'
                'printf "\\033[32mcompiling very long progress status line '
                + "x" * 110
                + '\\033[0m\\033X\\tdetail\\r\\n"\n'
                'sleep 0.4\n'
                'exec /usr/bin/clang "$@"\n',
            )
            master_fd, slave_fd = pty.openpty()
            env_pty = env.copy()
            env_pty["K_PROGRESS"] = "live"
            env_pty["K_HOME"] = str(root / "khome_pty")
            proc = subprocess.Popen(
                [str(exe), "build", "--cc", str(slow_cc), str(prog), "-o", str(root / "pty_out")],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=slave_fd,
                env=env_pty,
            )
            os.close(slave_fd)
            chunks = []
            while True:
                rlist, _, _ = select.select([master_fd], [], [], 0.2)
                if rlist:
                    try:
                        data = os.read(master_fd, 4096)
                        if not data:
                            break
                        chunks.append(data)
                    except OSError:
                        break
                elif proc.poll() is not None:
                    break
            os.close(master_fd)
            assert proc.wait(timeout=30) == 0, b"".join(chunks).decode("utf-8", "replace")

        # 7. CLI option validation & diagnostic paths in src/main.cpp
        bad_out_dir = root / ("out_is_dir.exe" if os.name == "nt" else "out_is_dir")
        bad_out_dir.mkdir()
        bad_cli_cases = [
            (["build", "--target", "sparc64", str(prog)], "supports --target native"),
            (["build", "--target", "wasm32-wasip1", "--shared", str(prog)], "safe reference checks"),
            (["run", "--shared", str(prog)], "--shared is an option of k build"),
            (["run", "--lto", str(prog)], "options of k build"),
            (["build", "--target", "wasm32-wasip1", "--lto", str(prog)], "not supported for the WASI target"),
            (["build", "--header", str(root / "h.h"), str(prog)], "--header only with --shared"),
            (["check", str(prog), str(prog2)], "multiple input files"),
            (["--header", str(root / "h.h"), str(prog)], "--header requires"),
            (["--multi-test", str(prog)], "--multi-test"),
            (["--unknown-cli-flag-xyz", str(prog)], "unknown option"),
            (["build", str(prog), "-o", str(bad_out_dir)], ""),
        ]
        # Build failure with AppleClang ExecutableCache active on cold runtime (hits build.h L469-472)
        bad_hdr_dir = root / "bad_hdr_prog"
        bad_hdr_dir.mkdir()
        bad_c_prog = bad_hdr_dir / "bad_hdr.k"
        bad_c_prog.write_text("extern fn ext_f() -> i64;\nfn main() { print(ext_f()); }\n", encoding="utf-8", newline="\n")
        (bad_hdr_dir / "bad_hdr.build").write_text(
            'c_flags_cc = ["-Werror=unknown-warning-cov-999"];\n'
            'c_flags_msvc = ["/unknown-flag-cov-999"];\n',
            encoding="utf-8",
            newline="\n",
        )
        env_cold = env.copy()
        env_cold["K_HOME"] = str(root / "khome_cold_fail")
        r = run_k(exe, ["build", str(bad_c_prog), "-o", str(root / "bad_hdr_out")], env=env_cold)
        assert r.returncode != 0, r
        for argv, want in bad_cli_cases:
            r = run_k(exe, argv, env=env)
            assert r.returncode != 0, (argv, r)
            if want:
                combined = r.stdout + r.stderr
                assert want in combined, (argv, want, combined)

        # --bce-lines & failing --bce-test annotation
        bce_prog = root / "bce_test.k"
        bce_prog.write_text(
            "fn f(a: i64[:], i: i64) -> i64 { a[i] }\n"
            "fn main() { let xs: i64[2] = [1, 2]; print(f(xs, 0)); }\n",
            encoding="utf-8",
            newline="\n",
        )
        r = run_k(exe, ["check", "--bce-lines", str(bce_prog)], env=env)
        assert r.returncode == 0 and "bce-line:" in (r.stdout + r.stderr), r
        bce_fail = root / "bce_fail.k"
        bce_fail.write_text(
            "fn f(a: i64[:], i: i64) -> i64 { a[i] } // bce:elide\n"
            "fn main() { let xs: i64[2] = [1, 2]; print(f(xs, 0)); }\n",
            encoding="utf-8",
            newline="\n",
        )
        r = run_k(exe, ["check", "--bce-test", str(bce_fail)], env=env)
        assert r.returncode != 0 and "annotation failure" in (r.stdout + r.stderr), r

        # Package with no git on PATH (hits packages.h FindGit missing error on POSIX)
        if os.name == "posix":
            git_prog = root / "need_git.k"
            git_prog.write_text('import extp from "example.com/a/b@v1";\nfn main() {}\n', encoding="utf-8")
            env_nogit = env.copy()
            env_nogit["PATH"] = str(root / "empty_path")
            (root / "empty_path").mkdir()
            r = run_k(exe, ["check", str(git_prog)], env=env_nogit)
            assert r.returncode != 0 and "is not fetched" in r.stderr, r
            r = run_k(exe, ["check", "--update", str(git_prog)], env=env_nogit)
            assert r.returncode != 0 and "cannot find `git` on PATH" in (r.stdout + r.stderr), r

    print("tools_coverage ok")


if __name__ == "__main__":
    exe = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("build/k")
    check_tools_coverage(exe)
