#!/usr/bin/env python3
"""Comprehensive unit & integration test suite with real line-coverage gating
for S8 (scripts/*.py and scripts/install.sh).

Runs completely offline in isolated temporary directories (no network calls, no
mutations to the repository or the user's HOME). Measures exact executable line
coverage via Python's sys.monitoring (Python 3.12+) or sys.settrace fallback,
and bash DEBUG-trap line tracing for scripts/install.sh.
"""

from __future__ import annotations

import argparse
import builtins
import contextlib
import ctypes
import dis
import errno
import hashlib
import importlib.util
import io
import json
import os
import platform
import re
import runpy
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import textwrap
import types
import unittest
import unittest.mock as mock
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPTS_DIR = REPO_ROOT / "scripts"

PY_SCRIPTS = [
    SCRIPTS_DIR / "pow10_table.py",
    SCRIPTS_DIR / "archive_release.py",
    SCRIPTS_DIR / "check_doc_examples.py",
    SCRIPTS_DIR / "package_release.py",
    SCRIPTS_DIR / "coverage_report.py",
    SCRIPTS_DIR / "reproduce_core.py",
    SCRIPTS_DIR / "toolchain.py",
]
SH_SCRIPT = SCRIPTS_DIR / "install.sh"


# ---------------------------------------------------------------------------
# Coverage collection (Python 3.12 sys.monitoring / fallback sys.settrace)
# ---------------------------------------------------------------------------

def _collect_code_lines(co: types.CodeType, out: set[int]) -> None:
    if hasattr(co, "co_lines"):
        for _start, _end, lineno in co.co_lines():
            if lineno is not None and lineno > 0:
                out.add(lineno)
    else:
        for _off, lineno in dis.findlinestarts(co):
            if lineno is not None and lineno > 0:
                out.add(lineno)
    for const in co.co_consts:
        if isinstance(const, types.CodeType):
            _collect_code_lines(const, out)


def python_executable_lines(path: Path) -> set[int]:
    src = path.read_text(encoding="utf-8")
    co = compile(src, str(path.resolve()), "exec")
    lines: set[int] = set()
    _collect_code_lines(co, lines)
    return lines


class PythonLineCoverage:
    def __init__(self, targets: list[Path]) -> None:
        self.targets = {str(p.resolve()): p for p in targets}
        self.hits: dict[str, set[int]] = {k: set() for k in self.targets}
        self._active = False
        self._use_monitoring = hasattr(sys, "monitoring")
        self._tool_id = 2  # COVERAGE_ID

    def start(self) -> None:
        if self._active:
            return
        self._active = True
        if self._use_monitoring:
            mon = sys.monitoring
            self._tool_id = getattr(mon, "COVERAGE_ID", 2)
            # Pick a free tool id if COVERAGE_ID is already taken.
            for candidate in (self._tool_id, 3, 4, 5):
                try:
                    mon.use_tool_id(candidate, "k_scripts_cov")
                    self._tool_id = candidate
                    break
                except ValueError:
                    continue
            hits = self.hits
            targets = self.targets

            def on_line(code: types.CodeType, lineno: int):
                fn = code.co_filename
                bucket = hits.get(fn)
                if bucket is not None:
                    bucket.add(lineno)
                    return None
                # Resolve once if symlink/relative path
                try:
                    resolved = str(Path(fn).resolve())
                except OSError:
                    return mon.DISABLE
                bucket = hits.get(resolved)
                if bucket is not None:
                    hits[fn] = bucket
                    bucket.add(lineno)
                    return None
                return mon.DISABLE

            mon.register_callback(self._tool_id, mon.events.LINE, on_line)
            mon.set_events(self._tool_id, mon.events.LINE)
        else:
            hits = self.hits

            def tracer(frame, event, _arg):
                if event == "line":
                    fn = frame.f_code.co_filename
                    bucket = hits.get(fn)
                    if bucket is not None:
                        bucket.add(frame.f_lineno)
                    else:
                        try:
                            resolved = str(Path(fn).resolve())
                        except OSError:
                            return None
                        bucket = hits.get(resolved)
                        if bucket is not None:
                            hits[fn] = bucket
                            bucket.add(frame.f_lineno)
                        else:
                            return None
                return tracer

            sys.settrace(tracer)

    def stop(self) -> None:
        if not self._active:
            return
        self._active = False
        if self._use_monitoring:
            mon = sys.monitoring
            mon.set_events(self._tool_id, 0)
            mon.register_callback(self._tool_id, mon.events.LINE, None)
            try:
                mon.free_tool_id(self._tool_id)
            except ValueError:
                pass
        else:
            sys.settrace(None)


def shell_executable_lines(path: Path) -> tuple[set[int], list[tuple[int, int]]]:
    """Identify executable statement lines in a POSIX sh script (excluding
    comments, blanks, heredoc bodies, multiline single-quoted script literals,
    backslash continuations, function headers, case-pattern-only lines, empty
    case arms, and closing structural keywords). Also returns multiline
    single-quoted command spans (start_ln, end_ln) so bash's end-of-command
    DEBUG trap inside $(...) maps back to the command's start line."""
    raw_lines = path.read_text(encoding="utf-8").splitlines()
    executable: set[int] = set()
    spans: list[tuple[int, int]] = []
    heredoc_delim: str | None = None
    sq_start: int | None = None
    prev_continued = False
    structural = {"{", "}", ";;", "then", "else", "fi", "done", "esac", "do", "in"}

    for idx, line in enumerate(raw_lines, 1):
        stripped = line.strip()
        if heredoc_delim is not None:
            if stripped == heredoc_delim:
                heredoc_delim = None
            continue
        if sq_start is not None:
            # Count unescaped single quotes to find the end of multiline string
            if line.count("'") % 2 == 1:
                spans.append((sq_start, idx))
                sq_start = None
            prev_continued = stripped.endswith("\\")
            continue
        was_cont = prev_continued
        prev_continued = stripped.endswith("\\")
        if was_cont:
            continue
        if not stripped or stripped.startswith("#"):
            continue
        # Detect heredoc start (the command line itself IS executable, body isn't)
        m_hd = re.search(r"<<-?\s*'?([A-Za-z_][A-Za-z0-9_]*)'?", stripped)
        if m_hd:
            heredoc_delim = m_hd.group(1)
            executable.add(idx)
            continue
        # Detect start of a multiline single-quoted argument (e.g. python3 -c ' or awk ')
        if stripped.count("'") % 2 == 1:
            sq_start = idx
            executable.add(idx)
            continue
        if stripped in structural or stripped.startswith("}"):
            continue
        # Function header: `foo() {`
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*\s*\(\)\s*\{$", stripped):
            continue
        # Empty case arm (no command): `*":$INSTALL_DIR:"*) ;;`
        if re.match(r"^[^()]+\)\s*;;$", stripped):
            continue
        # Case pattern label without a command on the same line: `-v|--version)`
        if stripped.endswith(")") and not stripped.startswith(("if ", "elif ", "while ", "for ")):
            # Exclude subshells `( ... )` and command assignments `x=$(...)`
            if "(" not in stripped or stripped.startswith("*)"):
                continue
        executable.add(idx)
    return executable, spans


def load_script_module(path: Path, name: str) -> types.ModuleType:
    if str(SCRIPTS_DIR) not in sys.path:
        sys.path.insert(0, str(SCRIPTS_DIR))
    resolved = str(path.resolve())
    spec = importlib.util.spec_from_file_location(name, resolved)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


def make_executable(path: Path, content: str) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        f.write(content)
    path.chmod(0o755)
    return path


class _TextIO(io.StringIO):
    def reconfigure(self, **_kwargs):
        pass


def run_main_cli(mod: types.ModuleType, argv: list[str], *, env_patch: dict[str, str | None] | None = None):
    out, err = _TextIO(), _TextIO()
    old_env = os.environ.copy()
    try:
        if env_patch:
            for k, v in env_patch.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
        with mock.patch.object(sys, "argv", argv), \
             contextlib.redirect_stdout(out), \
             contextlib.redirect_stderr(err):
            try:
                rc = mod.main()
                code = 0 if rc is None else rc
            except SystemExit as e:
                code = e.code
    finally:
        os.environ.clear()
        os.environ.update(old_env)
    return code, out.getvalue(), err.getvalue()


# Global container populated inside main() after coverage starts
MODS: dict[str, types.ModuleType] = {}
SH_HITS: set[int] = set()


# ---------------------------------------------------------------------------
# 1. scripts/pow10_table.py
# ---------------------------------------------------------------------------

class TestPow10Table(unittest.TestCase):
    def test_leading_128_and_main(self):
        mod = MODS["pow10_table"]
        self.assertEqual(mod.leading_128(0), 1 << 127)
        self.assertEqual(mod.leading_128(43), 0xE596B7B0C643C7196D9CCD05D0000000)
        self.assertEqual(mod.leading_128(-348), 0xFA8FD5A0081C02881732C869CD60E453)
        self.assertEqual(mod.leading_128(-1), 0xCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            runpy.run_path(str((SCRIPTS_DIR / "pow10_table.py").resolve()), run_name="__main__")
        text = out.getvalue()
        self.assertIn("const float_text::POW10_128", text)
        self.assertIn("1e-348, 1e-347", text)
        self.assertIn("1e346, 1e347", text)


# ---------------------------------------------------------------------------
# 2. scripts/archive_release.py
# ---------------------------------------------------------------------------

class TestArchiveRelease(unittest.TestCase):
    def test_tar_zip_and_errors(self):
        mod = MODS["archive_release"]
        with tempfile.TemporaryDirectory(prefix="k-test-arch-") as td:
            root = Path(td) / "klang-rel"
            (root / "sub").mkdir(parents=True)
            (root / "README.md").write_text("hello\n", encoding="utf-8")
            exe = root / "sub" / "k"
            exe.write_bytes(b"#!/bin/sh\necho hi\n")
            exe.chmod(0o755)

            tar_out = Path(td) / "klang.tar.gz"
            zip_out = Path(td) / "klang.zip"

            # Valid tar.gz via __main__
            with mock.patch.object(sys, "argv", ["archive_release.py", str(root), str(tar_out)]), \
                 mock.patch.dict(os.environ, {"SOURCE_DATE_EPOCH": "1700000000"}):
                runpy.run_path(str((SCRIPTS_DIR / "archive_release.py").resolve()), run_name="__main__")
            self.assertTrue(tar_out.is_file())
            with tarfile.open(tar_out, "r:gz") as tf:
                names = tf.getnames()
                self.assertIn("klang-rel/README.md", names)
                self.assertIn("klang-rel/sub/k", names)

            # Valid zip via main()
            code, _, _ = run_main_cli(mod, ["archive_release.py", str(root), str(zip_out)],
                                      env_patch={"SOURCE_DATE_EPOCH": "0"})
            self.assertEqual(code, 0)
            with zipfile.ZipFile(zip_out) as zf:
                znames = zf.namelist()
                self.assertIn("klang-rel/", znames)
                self.assertIn("klang-rel/README.md", znames)
                self.assertIn("klang-rel/sub/k", znames)

            # Error: missing root dir
            code, _, err = run_main_cli(mod, ["archive_release.py", str(Path(td) / "missing"), str(tar_out)])
            self.assertEqual(code, 2)
            self.assertIn("must exist", err)

            # Error: archive inside root
            code, _, err = run_main_cli(mod, ["archive_release.py", str(root), str(root / "in.tar.gz")])
            self.assertEqual(code, 2)
            self.assertIn("outside", err)

            # Error: bad extension
            code, _, err = run_main_cli(mod, ["archive_release.py", str(root), str(Path(td) / "bad.tar")])
            self.assertEqual(code, 2)
            self.assertIn(".tar.gz or .zip", err)

            # Error: out-of-range SOURCE_DATE_EPOCH
            code, _, err = run_main_cli(mod, ["archive_release.py", str(root), str(tar_out)],
                                        env_patch={"SOURCE_DATE_EPOCH": "-5"})
            self.assertEqual(code, 1)
            self.assertIn("gzip timestamp range", err)

            # Error: symlink in release tree
            (root / "badlink").symlink_to(root / "README.md")
            code, _, err = run_main_cli(mod, ["archive_release.py", str(root), str(tar_out)])
            self.assertEqual(code, 1)
            self.assertIn("regular file or directory", err)


# ---------------------------------------------------------------------------
# 3. scripts/check_doc_examples.py
# ---------------------------------------------------------------------------

class TestCheckDocExamples(unittest.TestCase):
    def _make_mock_compiler(self, td: Path) -> Path:
        return make_executable(td / "mock_k.py", textwrap.dedent(f"""\
            #!{sys.executable}
            import sys
            from pathlib import Path
            args = sys.argv[1:]
            if args and args[0] == "check":
                src = Path(args[1]).read_text(encoding="utf-8")
                if "COMPILE_FAIL" in src:
                    sys.stderr.write("mock.k:1: error: bad syntax\\n")
                    sys.exit(1)
                if "ONLY_MAIN_WRAP" in src and "fn main()" not in src:
                    sys.stderr.write("mock.k:1: error: needs main\\n")
                    sys.exit(1)
                if "WARN_ME" in src:
                    sys.stderr.write("mock.k:1: warning: unused x\\n")
                    sys.exit(0)
                print("parsed ok")
                print("typechecked ok")
                sys.exit(0)
            src = Path(args[0]).read_text(encoding="utf-8")
            if "RUN_EXIT_FAIL" in src:
                sys.stderr.write("boom runtime\\n")
                sys.exit(7)
            if "RUN_WRONG_OUT" in src:
                print("wrong")
                sys.exit(0)
            print("hello doc")
            sys.exit(0)
        """))

    def test_all_branches(self):
        mod = MODS["check_doc_examples"]
        with tempfile.TemporaryDirectory(prefix="k-test-doc-") as td:
            tpath = Path(td)
            mock_k = self._make_mock_compiler(tpath)
            out_dir = tpath / "out"

            # Test find_compiler found & missing
            fake_root = tpath / "repo"
            (fake_root / "build").mkdir(parents=True)
            with mock.patch.object(mod, "ROOT", str(fake_root)):
                with self.assertRaises(SystemExit):
                    mod.find_compiler()
                exe_name = "k.exe" if sys.platform == "win32" else "k"
                (fake_root / "build" / exe_name).write_text("", encoding="utf-8")
                self.assertTrue(mod.find_compiler().endswith(exe_name))

            # Build markdown covering every check() & read_blocks() branch
            md_ok = tpath / "ok.md"
            md_ok.write_text(textwrap.dedent("""\
                # Title

                <!-- fragment -->
                ```klang
                not checked
                ```

                ```klang
                fn main() {
                    print("hello doc");
                }
                ```

                ```
                hello doc
                ```

                ```klang
                fn main() {
                    print("no expected block");
                }
                ```

                <!-- check-only -->
                ```klang
                fn main() {
                    // check only
                }
                ```

                ```klang
                let x = ONLY_MAIN_WRAP;
                ```

                ```klang
                let bad = COMPILE_FAIL; // error
                ```
            """), encoding="utf-8")

            # Parallel run with --run -v (covers outside-ROOT path, threads, verbose ok paths)
            code, out, _ = run_main_cli(
                mod,
                ["check_doc_examples.py", str(md_ok), "--exe", str(mock_k),
                 "--out-dir", str(out_dir), "--run", "-v", "-j", "2"],
            )
            self.assertEqual(code, 0, out)
            self.assertIn("output as shown", out)
            self.assertIn("expected error", out)
            self.assertIn("0 failures", out)

            # Single-job + --line filter + __main__ entrypoint
            with mock.patch.object(sys, "argv", [
                "check_doc_examples.py", str(md_ok), "--exe", str(mock_k),
                "--out-dir", str(out_dir), "-j", "1", "--line", "9",
            ]), contextlib.redirect_stdout(_TextIO()):
                with self.assertRaises(SystemExit) as cm:
                    runpy.run_path(str((SCRIPTS_DIR / "check_doc_examples.py").resolve()), run_name="__main__")
                self.assertEqual(cm.exception.code, 0)

            # Failure branches: expected error that compiled, no form compiles, warning,
            # run non-zero exit, run output mismatch
            md_fail = tpath / "fail.md"
            md_fail.write_text(textwrap.dedent("""\
                ```klang
                let unexpected_ok = 1; // error
                ```

                ```klang
                let broken = COMPILE_FAIL;
                ```

                ```klang
                let w = WARN_ME;
                ```

                ```klang
                fn main() {
                    // RUN_EXIT_FAIL
                }
                ```

                ```klang
                fn main() {
                    // RUN_WRONG_OUT
                }
                ```
                ```
                expected text
                ```
            """), encoding="utf-8")
            code, out, _ = run_main_cli(
                mod,
                ["check_doc_examples.py", str(md_fail), "--exe", str(mock_k),
                 "--out-dir", str(out_dir), "--run", "-j", "1"],
            )
            self.assertEqual(code, 1)
            self.assertIn("expected an error, but it compiled", out)
            self.assertIn("no form compiles", out)
            self.assertIn("the compiler warns", out)
            self.assertIn("the program exited 7", out)
            self.assertIn("the output differs", out)
            self.assertIn("5 failures", out)


# ---------------------------------------------------------------------------
# 4. scripts/package_release.py
# ---------------------------------------------------------------------------

class TestPackageRelease(unittest.TestCase):
    def _make_fake_k(self, path: Path, *, man_ok: bool = True) -> Path:
        return make_executable(path, textwrap.dedent(f"""\
            #!{sys.executable}
            import sys
            from pathlib import Path
            args = sys.argv[1:]
            if args[:2] == ["help", "--man"]:
                if {man_ok!r}:
                    sys.stdout.write(".TH K 1\\n.SH NAME\\nk\\n")
                    sys.exit(0)
                sys.stderr.write("man broken\\n")
                sys.exit(1)
            if args and args[0] == "--emit-runtime":
                Path(args[1]).write_text("int k_rt_stub(void) {{ return 0; }}\\n", encoding="utf-8")
                sys.exit(0)
            sys.exit(0)
        """))

    def test_linux_runtime_profiles(self):
        mod = MODS["package_release"]
        with tempfile.TemporaryDirectory(prefix="k-test-gcc-package-") as td:
            out = Path(td)
            drivers = ("/usr/bin/cc", "/usr/bin/gcc")
            cc1 = "/usr/lib/gcc/host/cc1"
            cc1_id = "a1" * 20
            is_file = Path.is_file

            def tool_exists(path):
                return path.as_posix() in drivers or is_file(path)

            def fake_run(cmd, **kwargs):
                args = list(map(str, cmd))
                if "--version" in args:
                    self.assertEqual(kwargs["env"]["LC_ALL"], "C")
                    return subprocess.CompletedProcess(cmd, 0, b"Copyright Free Software Foundation", b"")
                if "--emit-runtime" in args:
                    Path(args[-1]).write_text("int runtime_seed;\n")
                else:
                    self.assertIn("-pipe", args)
                    flags = args[1:args.index("-pipe")]
                    if args[0] == drivers[1] and flags == ["-O2", "-march=native"]:
                        raise subprocess.CalledProcessError(1, cmd)
                    if "-flto" in flags:
                        self.assertEqual(kwargs["cwd"], "/")
                        self.assertEqual(kwargs["input"], b"preprocessed source")
                        source_digest = hashlib.sha256(kwargs["input"]).hexdigest()
                        self.assertEqual(args[-7:-1], [
                            f"-frandom-seed=klang-runtime-{source_digest}", "-x", "cpp-output", "-c", "-", "-o",
                        ])
                    Path(args[-1]).write_bytes(" ".join(flags).encode())
                return subprocess.CompletedProcess(cmd, 0)

            def fake_check_output(cmd, **kwargs):
                self.assertEqual(kwargs["env"]["LC_ALL"], "C")
                if "-print-prog-name=cc1" in cmd:
                    return f"{cc1}\n".encode()
                if cmd[0] == "/usr/bin/readelf":
                    self.assertEqual(cmd, ["/usr/bin/readelf", "-n", cc1])
                    return f"    Build ID: {cc1_id}\n".encode()
                if "-###" in cmd:
                    self.assertIn("-pipe", cmd)
                    return " ".join(cmd).encode()
                self.assertIn("-E", cmd)
                return b"preprocessed source"

            def package(release, probe):
                with mock.patch.dict(os.environ, {}, clear=True), \
                     mock.patch.object(Path, "is_file", autospec=True, side_effect=tool_exists), \
                     mock.patch.object(subprocess, "run", side_effect=fake_run), \
                     mock.patch.object(subprocess, "check_output", side_effect=probe), \
                     contextlib.redirect_stdout(io.StringIO()) as stdout:
                    mod.package_linux_runtime(release)
                return stdout.getvalue()

            stdout = package(out, fake_check_output)
            self.assertIn("skipping native runtime profile", stdout)
            seeds = out / "native-runtime"
            stamps = list(seeds.glob("*.stamp"))
            self.assertEqual(len(stamps), 15)
            self.assertEqual(len(list(seeds.glob("*.o"))), 8)
            lto_count = 0
            for stamp in stamps:
                version, plan, *contents = stamp.read_text().splitlines()
                if version == "k-native-runtime-gcc-lto-v1":
                    producer, obj, source = contents
                    self.assertEqual(producer, cc1_id)
                    lto_count += 1
                else:
                    self.assertEqual(version, "k-native-runtime-v1")
                    obj, source = contents
                self.assertEqual(stamp.stem, f"profile-{plan}")
                self.assertEqual(source, hashlib.sha256(b"preprocessed source").hexdigest())
                self.assertEqual(obj, hashlib.sha256((seeds / f"object-{obj}.o").read_bytes()).hexdigest())
            self.assertEqual(lto_count, 8)

            def no_build_id(cmd, **kwargs):
                if cmd[0] == "/usr/bin/readelf":
                    return b""
                return fake_check_output(cmd, **kwargs)

            package(out / "no-build-id", no_build_id)
            stamps = list((out / "no-build-id" / "native-runtime").glob("*.stamp"))
            self.assertEqual(len(stamps), 7)
            self.assertTrue(all(s.read_text().startswith("k-native-runtime-v1\n") for s in stamps))

            with mock.patch.object(subprocess, "check_output", return_value=b"cc1\n"):
                self.assertEqual(mod.gcc_cc1_build_id(drivers[0], {}), "")
            with mock.patch.object(subprocess, "check_output", side_effect=[cc1.encode(), FileNotFoundError()]):
                self.assertEqual(mod.gcc_cc1_build_id(drivers[0], {}), "")

            with mock.patch.dict(os.environ, {"GCC_EXEC_PREFIX": "/non-default"}, clear=True), \
                 contextlib.redirect_stdout(io.StringIO()) as stdout:
                mod.package_linux_runtime(out / "override")
            self.assertIn("overrides active", stdout.getvalue())

            with mock.patch.dict(os.environ, {}, clear=True), \
                 mock.patch.object(Path, "is_file", return_value=False), \
                 contextlib.redirect_stdout(io.StringIO()) as stdout:
                mod.package_linux_runtime(out / "missing")
            self.assertIn("system GCC unavailable", stdout.getvalue())

    def test_helpers_and_full_packaging(self):
        mod = MODS["package_release"]
        with tempfile.TemporaryDirectory(prefix="k-test-pkg-") as td:
            tpath = Path(td)
            build = tpath / "build"
            out = tpath / "dist"
            (build / "generated").mkdir(parents=True)
            (build / "tcclib" / "include").mkdir(parents=True)
            (build / "tcclib" / "include" / "stddef.h").write_text("", encoding="utf-8")

            # builtin_packages: missing -> header fallback -> tsv
            with self.assertRaises(SystemExit):
                mod.builtin_packages(build)
            (build / "generated" / "builtin_packages.h").write_text(
                '{ "demo", k_demo, "/tmp/demo", 0 }\n', encoding="utf-8"
            )
            self.assertEqual(mod.builtin_packages(build), [("demo", Path("/tmp/demo"))])

            # Prepare fake builtin package with libs, subdirs, third_party licenses
            pkg_src = tpath / "pkg_demo"
            (pkg_src / "sub").mkdir(parents=True)
            (pkg_src / "third_party" / "depa").mkdir(parents=True)
            (pkg_src / "third_party" / "depa" / "LICENSE.txt").write_text("MIT\n", encoding="utf-8")
            (pkg_src / "third_party" / "file_ignored.txt").write_text("x", encoding="utf-8")
            (pkg_src / "demo.k").write_text("fn f() {}\n", encoding="utf-8")
            (pkg_src / "sub" / "helper.k").write_text("// sub\n", encoding="utf-8")
            (pkg_src / ".git").mkdir()
            (pkg_src / "build").mkdir()
            (pkg_src / "__pycache__").mkdir()

            # Test package_sources missing .k error
            empty_pkg = tpath / "empty_pkg"
            empty_pkg.mkdir()
            with self.assertRaises(SystemExit):
                mod.package_sources("nope", empty_pkg, tpath / "out_nope")

            # Test collect_licenses when third_party missing
            mod.collect_licenses(tpath / "no_tp", tpath / "lic_none")

            # Test package_libraries error paths + happy path
            rspdir = build / "pkg" / "demo" / "Release"
            rspdir.mkdir(parents=True)
            with self.assertRaises(SystemExit):
                mod.package_libraries("demo", rspdir, build, tpath / "pkg_err1")

            lib1 = build / "a" / "libfoo.a"
            lib2 = build / "b" / "libfoo.a"
            lib1.parent.mkdir(parents=True)
            lib2.parent.mkdir(parents=True)
            lib1.write_bytes(b"a")
            lib2.write_bytes(b"b")
            # Duplicate library name error
            (rspdir / "link-msvc.rsp").write_text(f'"{lib1}"\n"{lib2}"\n', encoding="utf-8")
            (rspdir / "link-cc.rsp").write_text("-lm\n", encoding="utf-8")
            pkg_out_err = tpath / "pkg_err2"
            pkg_out_err.mkdir()
            with self.assertRaises(SystemExit):
                mod.package_libraries("demo", rspdir, build, pkg_out_err)
            # Leaked build path error
            (rspdir / "link-msvc.rsp").write_text(f"-L{build.resolve()}/nonexistent\n", encoding="utf-8")
            with self.assertRaises(SystemExit):
                mod.package_libraries("demo", rspdir, build, pkg_out_err)
            # Valid rsp files (with quoted path containing space + outside-build absolute lib + system lib)
            spaced = build / "sub dir" / "libbar.a"
            spaced.parent.mkdir(parents=True)
            spaced.write_bytes(b"bar")
            outside_lib = tpath / "libext.a"
            outside_lib.write_bytes(b"ext")
            (rspdir / "link-msvc.rsp").write_text(f'"{lib1}"\nuser32.lib\n', encoding="utf-8")
            (rspdir / "link-cc.rsp").write_text(f'"{spaced}"\n"{outside_lib}"\n-lm\n', encoding="utf-8")
            (build / "generated" / "builtin_package_sources.tsv").write_text(
                f"demo\t{pkg_src}\n", encoding="utf-8"
            )
            extra_lic = tpath / "ext_license.txt"
            extra_lic.write_text("BSD\n", encoding="utf-8")
            (build / "generated" / "builtin_package_licenses.tsv").write_text(
                f"demo\textdep\t{extra_lic}\n", encoding="utf-8"
            )

            # Missing k exe error
            code, _, _ = run_main_cli(mod, ["package_release.py", "--build", str(build), "--out", str(out)])
            self.assertIsInstance(code, str)
            self.assertIn("no k", code)

            # Create fake k + k-cordis + k_cordis_ext
            k_exe = self._make_fake_k(build / ("k" + mod.EXE_SUFFIX), man_ok=True)
            make_executable(build / "extensions" / "cordis" / ("k-cordis" + mod.EXE_SUFFIX), "#!/bin/sh\n")
            (build / "extensions" / "cordis" / "libk_cordis_ext.so").write_bytes(b"ELF")

            # Missing tcclib error
            (build / "tcclib" / "include" / "stddef.h").unlink()
            with mock.patch.object(sys, "platform", "linux"):
                code, _, _ = run_main_cli(mod, ["package_release.py", "--build", str(build), "--out", str(out)])
                self.assertIsInstance(code, str)
                self.assertIn("incomplete", code)
            (build / "tcclib" / "include" / "stddef.h").write_text("", encoding="utf-8")

            # Full packaging on darwin (with mocked Apple clang success + pre-existing out dir + --cordis)
            out.mkdir(exist_ok=True)
            (out / "stale").write_text("old", encoding="utf-8")
            real_run = subprocess.run

            def fake_subproc_run(cmd, *a, **kw):
                if isinstance(cmd, (list, tuple)) and cmd and str(cmd[0]) == "/usr/bin/clang":
                    if "--version" in cmd:
                        return subprocess.CompletedProcess(cmd, 0, b"Apple clang version 16.0.0\n", b"")
                    if "-o" in cmd:
                        o_idx = list(cmd).index("-o") + 1
                        Path(cmd[o_idx]).write_bytes(b"OBJ")
                    return subprocess.CompletedProcess(cmd, 0, b"", b"")
                return real_run(cmd, *a, **kw)

            def fake_check_output(cmd, *a, **kw):
                if str(cmd[0]) == "/usr/bin/clang":
                    if "-###" in cmd:
                        deployment = kw["env"].get("MACOSX_DEPLOYMENT_TARGET", "default")
                        return (deployment + " " + " ".join(cmd[1:cmd.index("-###")])).encode()
                    return b"preprocessed"
                return subprocess.check_output(cmd, *a, **kw)

            with mock.patch.object(sys, "platform", "darwin"), \
                 mock.patch.object(subprocess, "run", side_effect=fake_subproc_run), \
                 mock.patch.object(subprocess, "check_output", side_effect=fake_check_output):
                code, stdout, _ = run_main_cli(
                    mod, ["package_release.py", "--build", str(build), "--out", str(out), "--cordis"]
                )
            self.assertEqual(code, 0, stdout)
            self.assertTrue((out / "man" / "k.1").is_file())
            self.assertTrue((out / "k-cordis" + mod.EXE_SUFFIX).is_file() if False else (out / ("k-cordis" + mod.EXE_SUFFIX)).is_file())
            self.assertTrue((out / "native-runtime" / "default.stamp").is_file())
            self.assertTrue((out / "native-runtime" / "13.3.stamp").is_file())
            profiles = list((out / "native-runtime").glob("profile-*.stamp"))
            self.assertGreaterEqual(len(profiles), 4)
            for profile in profiles:
                self.assertTrue(profile.with_suffix(".o").is_file())
            self.assertTrue((out / "pkg" / "demo" / "lib" / "libfoo.a").is_file())
            self.assertTrue((out / "licenses" / "demo" / "extdep" / "ext_license.txt").is_file())

            # Test package_macos_runtime when Apple clang unavailable
            with mock.patch.object(subprocess, "run",
                                   return_value=subprocess.CompletedProcess([], 1, b"gcc", b"")), \
                 contextlib.redirect_stdout(io.StringIO()) as buf:
                mod.package_macos_runtime(tpath / "no_apple")
            self.assertIn("unavailable", buf.getvalue())

            # Test man page failure
            self._make_fake_k(k_exe, man_ok=False)
            with mock.patch.object(sys, "platform", "linux"):
                code, _, _ = run_main_cli(mod, ["package_release.py", "--build", str(build), "--out", str(out)])
                self.assertIsInstance(code, str)
                self.assertIn("k help --man failed", code)
            self._make_fake_k(k_exe, man_ok=True)

            with mock.patch.object(sys, "platform", "linux"), \
                 mock.patch.object(sys, "argv", ["package_release.py", "--build", str(build), "--out", str(out)]), \
                 contextlib.redirect_stdout(io.StringIO()):
                runpy.run_path(str((SCRIPTS_DIR / "package_release.py").resolve()), run_name="__main__")


# ---------------------------------------------------------------------------
# 5. scripts/coverage_report.py
# ---------------------------------------------------------------------------

class TestCoverageReport(unittest.TestCase):
    def test_line_gate_requires_coverage_evidence(self):
        mod = MODS["coverage_report"]
        with tempfile.TemporaryDirectory(prefix="k-test-covrep-gate-") as td:
            root = Path(td)
            (root / "src").mkdir()
            (root / "src" / "example.cpp").write_text(
                "// LCOV_EXCL_LINE\n// LCOV_EXCL_BR_START\n// LCOV_EXCL_BOGUS\n", encoding="utf-8",
            )
            with mock.patch.object(mod, "REPO", root):
                self.assertEqual(mod.audit_unreachable_ratio()[:2], (2, 3))

            disabled = root / "empty.lcov"
            disabled.write_text("SF:third_party/a.c\nDA:1,1\nend_of_record\n", encoding="utf-8")
            report = root / "report.lcov"
            gate_args = ["coverage_report.py", "--enforce-min", "99", "--enforce-per-subsystem", "99"]
            code, _, err = run_main_cli(mod, [*gate_args, "--merge-lcov", str(disabled), "--lcov-out", str(report)])
            self.assertEqual(code, 1)
            self.assertIn("no owned executable lines", err)
            self.assertFalse(report.exists())

            covered = root / "covered.lcov"
            records = ["src/parser.h", "src/lsp.h", "src/runtime/a.h",
                       "extensions/cordis/src/graph.cpp", "stdlib/std.k", "packages/gfx/src/gfx.c"]
            covered.write_text("SF:src/parser.h\nDA:1,1\nend_of_record\n", encoding="utf-8")
            with mock.patch.object(mod, "audit_unreachable_ratio", return_value=(0, 10, 0.0)):
                code, _, err = run_main_cli(mod, [*gate_args, "--merge-lcov", str(covered)])
                self.assertEqual(code, 1)
                self.assertIn("S3:runtime has no executable line coverage data", err)
                covered.write_text("".join(f"SF:{name}\nDA:1,1\nend_of_record\n" for name in records), encoding="utf-8")
                code, _, err = run_main_cli(mod, [*gate_args, "--merge-lcov", str(covered)])
                self.assertEqual(code, 0, err)

            with mock.patch.object(mod, "collect_cov_objects", return_value=[]), \
                 mock.patch.object(mod, "merge_and_export_llvm", return_value={}):
                code, _, err = run_main_cli(mod, [*gate_args, "--build-dir", str(root)])
            self.assertEqual(code, 1)
            self.assertIn("has no owned executable lines", err)

    def test_all_functions_and_cli(self):
        mod = MODS["coverage_report"]
        with tempfile.TemporaryDirectory(prefix="k-test-covrep-") as td:
            tpath = Path(td)

            # find_llvm_tool: darwin xcrun, PATH fallback, missing
            with mock.patch.object(sys, "platform", "darwin"), \
                 mock.patch.object(subprocess, "run",
                                   return_value=subprocess.CompletedProcess([], 0, "/usr/bin/llvm-cov\n", "")):
                self.assertEqual(mod.find_llvm_tool("llvm-cov"), ["xcrun", "llvm-cov"])
            with mock.patch.object(sys, "platform", "linux"), \
                 mock.patch.object(shutil, "which", return_value="/usr/bin/llvm-cov"):
                self.assertEqual(mod.find_llvm_tool("llvm-cov"), ["/usr/bin/llvm-cov"])
            with mock.patch.object(sys, "platform", "linux"), \
                 mock.patch.object(shutil, "which", return_value=None):
                with self.assertRaises(RuntimeError):
                    mod.find_llvm_tool("llvm-cov")

            # classify_file all branches
            self.assertEqual(mod.classify_file("src/runtime/foo.h"), "S3:runtime")
            self.assertEqual(mod.classify_file("src/k/selfhost.k"), "S1:compiler_core")
            self.assertEqual(mod.classify_file("src/k/compiler/lsp_workspace.k"), "S2:tools_lsp_dap")
            self.assertIsNone(mod.classify_file("src/runtime_inline.h"))
            self.assertEqual(mod.classify_file("src/lsp.h"), "S2:tools_lsp_dap")
            self.assertEqual(mod.classify_file("src/k_host.c"), "S2:tools_lsp_dap")
            self.assertEqual(mod.classify_file("src/compiler_extension.h"), "S2:tools_lsp_dap")
            self.assertEqual(mod.classify_file("src/parser.h"), "S1:compiler_core")
            self.assertIsNone(mod.classify_file("extensions/cordis/compiler/cordis_lsp_test.cpp"))
            self.assertIsNone(mod.classify_file("extensions/cordis/compiler/cordis_lsp_test.k"))
            self.assertEqual(mod.classify_file("extensions/cordis/src/graph.cpp"), "S4:cordis")
            self.assertEqual(mod.classify_file("extensions/cordis/src/cordis_cli.k"), "S4:cordis")
            self.assertEqual(mod.classify_file("stdlib/std.k"), "S5:stdlib_k")
            self.assertIsNone(mod.classify_file("packages/gfx/src/ui_nuklear.c"))
            self.assertEqual(mod.classify_file("packages/gfx/src/gfx.c"), "S6:packages")
            self.assertIsNone(mod.classify_file("docs/readme.md"))

            # format_line_ranges
            self.assertEqual(mod.format_line_ranges([]), [])
            self.assertEqual(mod.format_line_ranges([1, 2, 3, 5, 7, 8]), ["1-3", "5", "7-8"])

            # audit_unreachable_ratio on a small temp REPO
            fake_repo = tpath / "repo"
            (fake_repo / "src").mkdir(parents=True)
            (fake_repo / "src" / "a.h").write_text("int x = 1;\nK_UNREACHABLE();\n", encoding="utf-8")
            (fake_repo / "src" / "runtime_inline.h").write_text("K_UNREACHABLE();\n", encoding="utf-8")
            (fake_repo / "src" / "note.txt").write_text("K_UNREACHABLE();\n", encoding="utf-8")
            with mock.patch.object(mod, "REPO", fake_repo):
                ex, tot, ratio = mod.audit_unreachable_ratio()
            self.assertEqual((ex, tot), (1, 2))
            self.assertAlmostEqual(ratio, 50.0)

            # collect_cov_objects
            bdir = tpath / "build"
            (bdir / "extensions" / "cordis").mkdir(parents=True)
            (bdir / "k_home" / "build" / "runtime" / "r1").mkdir(parents=True)
            (bdir / "k-bins").mkdir(parents=True)
            for p in [
                bdir / "k",
                bdir / "k_core_unit_test",
                bdir / "extensions" / "cordis" / "libk_cordis_host.dylib",
                bdir / "extensions" / "cordis" / "libk_cordis_test_fixture.dylib",
                bdir / "k_home" / "build" / "runtime" / "r1" / "k_runtime.o",
                bdir / "k_home" / "build" / "runtime" / "r1" / "k_runtime.obj",
            ]:
                p.write_bytes(b"x")
            kbin = make_executable(bdir / "k-bins" / "prog1", "#!/bin/sh\n")
            # Symlink to test deduplication
            (bdir / "k-bins" / "prog1_link").symlink_to(kbin)
            objs = mod.collect_cov_objects(bdir)
            names = [o.name for o in objs]
            self.assertIn("k", names)
            self.assertIn("libk_cordis_host.dylib", names)
            self.assertIn("libk_cordis_test_fixture.dylib", names)
            self.assertIn("k_runtime.o", names)
            self.assertIn("k_runtime.obj", names)
            self.assertEqual(names.count("prog1"), 1)

            # merge_and_export_llvm error paths + full multi-tier merge
            with self.assertRaises(RuntimeError):
                mod.merge_and_export_llvm(bdir, objs)
            (bdir / "prof").mkdir()
            (bdir / "prof" / "a.profraw").write_bytes(b"p")
            with mock.patch.object(mod, "find_llvm_tool", side_effect=lambda n: [n]), \
                 mock.patch.object(mod, "run_cmd", return_value=subprocess.CompletedProcess([], 0, "", "")):
                with self.assertRaises(RuntimeError):
                    mod.merge_and_export_llvm(bdir, [])

            rp = str(fake_repo.resolve()).replace("\\", "/") + "/"
            lcov_k = textwrap.dedent(f"""\
                SF:{rp}src/parser.h
                FN:10,parse_a
                FN:20,parse_b
                FNDA:5,parse_a
                FNDA:0,parse_b
                DA:10,5
                DA:11,0
                DA:20,0
                BRDA:10,0,0,5
                BRDA:10,0,1,-
                end_of_record
                SF:{rp}third_party/ignored.c
                DA:1,0
                end_of_record
            """)
            lcov_test = textwrap.dedent(f"""\
                SF:{rp}src/parser.h
                FN:10,parse_a
                FN:20,parse_b
                FN:30,deferred_unused
                FNDA:2,parse_a
                FNDA:3,parse_b
                FNDA:0,deferred_unused
                DA:10,2
                DA:11,4
                DA:20,3
                DA:21,0
                DA:31,0
                BRDA:10,0,1,2
                BRDA:31,0,0,0
                end_of_record
            """)

            generated = bdir / "generated" / "stage1" / "k_selfhost.c"
            generated.parent.mkdir(parents=True)
            generated.write_text(
                '#line 10 "src/k/compiler/types.k"\nint a;\n'
                '#line 10\nint b;\n'
                '#line 1 "<k-generated>"\nint synthetic;\n'
                '#line 4 "extensions/cordis/pkg/cordis_graph.k"\nint c;\nint d;\n'
                f'#line 3 "{rp}stdlib/std.k"\nint e;\n'
                '#line 3 "../../unowned.k"\nint f;\n'
                '#line 7 "src/k/cli_main.k"\nint g;\n'
                '#line 0\nint untracked;\n',
                encoding="utf-8",
            )
            mapped_lcov = (
                f"SF:{generated}\nDA:2,0\nDA:4,5\nDA:6,1\nDA:8,4\nDA:9,0\n"
                "DA:11,2\nDA:13,1\nDA:15,0\nDA:17,1\nend_of_record\n"
                f"SF:{generated.with_name('missing-stage1')}/build/prog/missing.c\n"
                "DA:3,1\nend_of_record\n"
            )

            def fake_llvm_cmd(cmd, **kw):
                if "export" in cmd:
                    obj_arg = cmd[3]
                    if obj_arg.endswith("k"):
                        return subprocess.CompletedProcess(cmd, 0, lcov_k + mapped_lcov, "")
                    if obj_arg.endswith("k_core_unit_test"):
                        return subprocess.CompletedProcess(cmd, 0, lcov_test, "")
                    return subprocess.CompletedProcess(cmd, 1, "", "err")
                return subprocess.CompletedProcess(cmd, 0, "", "")

            lcov_file = bdir / "out.lcov"
            with mock.patch.object(mod, "REPO", fake_repo), \
                 mock.patch.object(mod, "find_llvm_tool", side_effect=lambda n: [n]), \
                 mock.patch.object(mod, "run_cmd", side_effect=fake_llvm_cmd):
                merged = mod.merge_and_export_llvm(bdir, [bdir / "k", bdir / "k_core_unit_test", bdir / "k-bins" / "prog1"], lcov_file)
                self.assertEqual(merged["src/parser.h"]["lines"][11], 4)
                self.assertNotIn(31, merged["src/parser.h"]["lines"])
                self.assertEqual(merged["src/parser.h"]["funcs"]["parse_b"], 3)
                self.assertEqual(merged["src/parser.h"]["branches"][(10, "0", "1")], 2)

                self.assertEqual(merged["src/k/compiler/types.k"]["lines"], {10: 5})
                self.assertEqual(merged["src/k/cli_main.k"]["lines"], {7: 0})
                self.assertEqual(merged["extensions/cordis/pkg/cordis_graph.k"]["lines"], {4: 4, 5: 0})
                self.assertEqual(merged["stdlib/std.k"]["lines"], {3: 2})
                reloaded = mod.merge_lcov_files([lcov_file])
                self.assertEqual(reloaded["extensions/cordis/pkg/cordis_graph.k"]["lines"], {4: 4, 5: 0})
                self.assertEqual(reloaded["src/k/cli_main.k"]["lines"], {7: 0})

            # merge_lcov_files: missing file error + union of two files
            with self.assertRaises(RuntimeError):
                mod.merge_lcov_files([tpath / "does_not_exist.lcov"])
            l1 = tpath / "l1.lcov"
            l2 = tpath / "l2.lcov"
            l1.write_text(f"SF:{rp}src/parser.h\nFNDA:1,f\nDA:1,1\nDA:2,0\nBRDA:1,0,0,-\nend_of_record\nSF:ignored.c\nDA:1,0\nend_of_record\n", encoding="utf-8")
            l2.write_text("SF:src/parser.h\nFNDA:3,f\nDA:1,0\nDA:2,5\nBRDA:1,0,0,2\nend_of_record\n", encoding="utf-8")
            with mock.patch.object(mod, "REPO", fake_repo):
                u = mod.merge_lcov_files([l1, l2])
            self.assertEqual(u["src/parser.h"]["lines"][2], 5)
            self.assertEqual(u["src/parser.h"]["funcs"]["f"], 3)
            self.assertEqual(u["src/parser.h"]["branches"][(1, "0", "0")], 2)

            # summarize_llvm with skipped files
            subs, flist = mod.summarize_llvm({
                "ignored.c": {"lines": {1: 1}, "funcs": {}, "branches": {}},
                "stdlib/std.k": merged["stdlib/std.k"],
                **u,
            })
            self.assertIn("S1:compiler_core", subs)
            self.assertIn("S5:stdlib_k", subs)
            self.assertEqual(len(flist), 2)

            # run_spec_audit + run_vscode_coverage
            with mock.patch.object(mod, "run_cmd", return_value=subprocess.CompletedProcess(
                [], 0, "covered by citation: 71 / 72 (98.6%)\nsections that do not exist (2)\n", "")):
                sa = mod.run_spec_audit()
                self.assertEqual(sa["covered"], 71)
                self.assertEqual(sa["broken_citations"], 2)

            with mock.patch.object(shutil, "which", return_value=None):
                self.assertIsNone(mod.run_vscode_coverage(bdir / "k"))
            with mock.patch.object(shutil, "which", return_value="/usr/bin/node"), \
                 mock.patch.object(mod, "run_cmd", return_value=subprocess.CompletedProcess(
                     [], 0, "ℹ client.js | 100.00 | 90.00 | 100.00 |\n", "")):
                vc = mod.run_vscode_coverage(bdir / "k")
                self.assertIsNotNone(vc)
                self.assertIn("client.js", vc["reported"])

            # CLI main(): missing args error
            code, _, err = run_main_cli(mod, ["coverage_report.py"])
            self.assertEqual(code, 2)
            self.assertIn("specify either", err)

            # CLI main() with --merge-lcov, --lcov-out, --json-out, --missed-ranges, --ratchet, --enforce-*
            ratchet_json = tpath / "ratchet.json"
            ratchet_json.write_text(json.dumps({
                "subsystems": {
                    "S1:compiler_core": {"lines_cov": 100, "lines_tot": 100},
                    "S9:missing_sub": {"lines_cov": 10, "lines_tot": 10},
                }
            }), encoding="utf-8")
            l_part = tpath / "part.lcov"
            l_part.write_text("SF:src/parser.h\nDA:1,1\nDA:2,0\nend_of_record\n", encoding="utf-8")
            out_json = tpath / "summary.json"
            out_lcov = tpath / "merged_out.lcov"
            with mock.patch.object(mod, "REPO", fake_repo), \
                 mock.patch.object(mod, "run_spec_audit", return_value={"covered": 1, "total": 1, "percent": 100.0, "broken_citations": 0}):
                code, stdout, stderr = run_main_cli(mod, [
                    "coverage_report.py", "--merge-lcov", str(l_part),
                    "--lcov-out", str(out_lcov), "--json-out", str(out_json),
                    "--missed-ranges", "5", "--enforce-min", "99.0",
                    "--enforce-per-subsystem", "99.0", "--ratchet", str(ratchet_json),
                ])
            self.assertEqual(code, 1)
            self.assertIn("exemption ratio", stderr)
            self.assertIn("overall line coverage", stderr)
            self.assertIn("subsystem S1:compiler_core", stderr)
            self.assertIn("ratchet subsystem S9:missing_sub missing", stderr)
            self.assertIn("ratchet regression in S1:compiler_core", stderr)
            self.assertIn("missed: 2", stdout)
            self.assertTrue(out_json.is_file())
            self.assertTrue(out_lcov.is_file())

            # CLI main() with --build-dir + --vscode passing (also covers __main__)
            (fake_repo / "src" / "a.h").write_text("int x = 1;\n", encoding="utf-8")
            with mock.patch.object(mod, "REPO", fake_repo), \
                 mock.patch.object(mod, "find_llvm_tool", side_effect=lambda n: [n]), \
                 mock.patch.object(mod, "run_cmd", side_effect=fake_llvm_cmd), \
                 mock.patch.object(mod, "run_spec_audit", return_value={"covered": 1, "total": 1, "percent": 100.0, "broken_citations": 0}), \
                 mock.patch.object(mod, "run_vscode_coverage", return_value={
                     "returncode": 0, "owned_files": ["client.js"],
                     "reported": {"client.js": {"line_pct": 100.0, "branch_pct": 100.0, "func_pct": 100.0}},
                     "unloaded_zero_files": [],
                 }):
                code, stdout, _ = run_main_cli(mod, [
                    "coverage_report.py", "--build-dir", str(bdir), "--vscode",
                    "--lcov-out", str(out_lcov),
                ])
                self.assertEqual(code, 0, stdout)
                self.assertIn("VS Code JS", stdout)

            # Cover `if __name__ == "__main__":` via runpy with --merge-lcov
            with mock.patch.object(sys, "argv", ["coverage_report.py", "--merge-lcov", str(l2)]), \
                 contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaises(SystemExit) as cm:
                    runpy.run_path(str((SCRIPTS_DIR / "coverage_report.py").resolve()), run_name="__main__")
                self.assertEqual(cm.exception.code, 0)


# ---------------------------------------------------------------------------
# 6. scripts/toolchain.py
# ---------------------------------------------------------------------------

class TestToolchain(unittest.TestCase):
    def test_helpers_and_discovery(self):
        mod = MODS["toolchain"]
        with tempfile.TemporaryDirectory(prefix="k-test-tc-") as td:
            tpath = Path(td)

            # setup_console (including ValueError/AttributeError path)
            bad_stream = types.SimpleNamespace(reconfigure=mock.Mock(side_effect=ValueError("closed")))
            with mock.patch.object(sys, "stdout", bad_stream), mock.patch.object(sys, "stderr", bad_stream):
                mod.setup_console()

            # decode, num, write_text
            self.assertEqual(mod.decode(b"a\r\nb"), "a\nb")
            self.assertEqual(mod.decode("x\r\ny"), "x\ny")
            self.assertEqual(mod.num(20.95, 1), "21.0")
            p = tpath / "t.txt"
            mod.write_text(p, "hi\n")
            self.assertEqual(p.read_bytes(), b"hi\n")

            # find_klang
            with self.assertRaises(SystemExit):
                mod.find_klang(tpath / "missing_k")
            fake_k = make_executable(tpath / "fake_k", "#!/bin/sh\necho ok\n")
            self.assertEqual(mod.find_klang(fake_k), fake_k.resolve())
            fake_repo = tpath / "repo"
            with mock.patch.object(mod, "REPO_ROOT", fake_repo):
                with self.assertRaises(SystemExit):
                    mod.find_klang()
                (fake_repo / "build").mkdir(parents=True)
                (fake_repo / "build" / ("k" + mod.EXE_SUFFIX)).write_text("", encoding="utf-8")
                self.assertTrue(mod.find_klang().exists())

            # have_gfx, builtin_modules, native_link, gfx_link, native_imports, native_unavailable
            with mock.patch.object(mod, "REPO_ROOT", fake_repo), \
                 mock.patch.object(mod, "run_capture", return_value=(0, "true\n", "")):
                self.assertTrue(mod.have_gfx(fake_k))
            with mock.patch.object(mod, "run_capture", return_value=(0, '{"builtin":["gfx"]}', "")):
                self.assertEqual(mod.builtin_modules(fake_k), ["gfx"])
            with mock.patch.object(mod, "run_capture", return_value=(0, "not-json", "")):
                self.assertEqual(mod.builtin_modules(fake_k), [])
            cc_gcc = mod.CC("clang", "clang", "clang++", "gcc", "clang 16")
            cc_msvc = mod.CC("v143", "cl", "cl", "msvc", "MSVC 19")
            with mock.patch.object(mod, "run_capture", return_value=(0, "/tmp/link.rsp\n", "")):
                self.assertEqual(mod.gfx_link(fake_k, cc_gcc), ["@/tmp/link.rsp"])
                self.assertEqual(mod.native_link(fake_k, cc_msvc, "physics"), ["@/tmp/link.rsp"])
            self.assertEqual(mod.native_imports("import gfx;\nimport ui;\n"), ["gfx", "ui"])
            self.assertTrue(mod.native_unavailable("audio", mod.AUDIO_UNAVAILABLE))
            self.assertTrue(mod.native_unavailable("gfx", mod.GFX_NO_DEVICE))
            self.assertTrue(mod.native_unavailable("ui", mod.UI_UNAVAILABLE))
            self.assertTrue(mod.native_unavailable("physics", mod.PHYSICS_UNAVAILABLE))

            # msvc_root (non-windows, cached, windows without vswhere, windows with vswhere fail,
            # windows missing vcvars, windows success)
            mod._vs_probed = False
            mod._vs_root = None
            with mock.patch.object(mod, "IS_WINDOWS", False):
                self.assertIsNone(mod.msvc_root())
                self.assertIsNone(mod.msvc_root())  # cached
            pf = tpath / "PF86"
            vswhere = pf / "Microsoft Visual Studio" / "Installer" / "vswhere.exe"
            vs_inst = tpath / "VS2022"
            vcvars = vs_inst / "VC" / "Auxiliary" / "Build" / "vcvars64.bat"
            with mock.patch.object(mod, "IS_WINDOWS", True), \
                 mock.patch.dict(os.environ, {"ProgramFiles(x86)": str(pf)}):
                mod._vs_probed = False
                self.assertIsNone(mod.msvc_root())  # vswhere missing
                vswhere.parent.mkdir(parents=True)
                vswhere.write_text("", encoding="utf-8")
                mod._vs_probed = False
                with mock.patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 1, "", "")):
                    self.assertIsNone(mod.msvc_root())
                mod._vs_probed = False
                with mock.patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0, str(vs_inst) + "\n", "")):
                    self.assertIsNone(mod.msvc_root())  # vcvars missing
                vcvars.parent.mkdir(parents=True)
                vcvars.write_text("", encoding="utf-8")
                mod._vs_probed = False
                with mock.patch.object(subprocess, "run", side_effect=[
                    subprocess.CompletedProcess([], 0, str(vs_inst) + "\n", ""),
                    subprocess.CompletedProcess([], 0, "FOO_VS_VAR=bar\nNOSEP\n", ""),
                ]):
                    self.assertEqual(mod.msvc_root(), vs_inst)
                    self.assertEqual(os.environ.get("FOO_VS_VAR"), "bar")
            mod._vs_probed = False
            mod._vs_root = None

            # CC methods (msvc + gcc + no cxx + compile_programs + compile_shared + compile_object + KlangRuntime)
            cc_nocxx = mod.CC("gcc", "gcc", None, "gcc", "gcc 13")
            ok, msg = cc_nocxx.compile("a.c", tpath / "out", cpp=True)
            self.assertFalse(ok)
            self.assertIn("no C++ compiler", msg)

            rt = mod.KlangRuntime(fake_k, tpath / "rtwork")
            # Emit failure & compile_object failure
            with mock.patch.object(mod, "run_capture", return_value=(1, "", "emit fail")):
                ok, msg = cc_gcc.compile("a.c", tpath / "out", runtime=rt, log=tpath / "c.log")
                self.assertFalse(ok)
                self.assertIn("emit fail", msg)
            rt_failobj = mod.KlangRuntime(fake_k, tpath / "rtwork_fail")
            with mock.patch.object(mod, "run_capture", return_value=(0, "", "")), \
                 mock.patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 1, "", "obj err")):
                ok, msg = rt_failobj.object(cc_gcc)
                self.assertFalse(ok)
                self.assertIn("obj err", msg)

            # Runtime emit success + compile_object success + K_INSTRUMENT_RUNTIME_DIR + compile/shared/programs
            rt2 = mod.KlangRuntime(fake_k, tpath / "rtwork2")
            with mock.patch.object(mod, "run_capture", return_value=(0, "", "")), \
                 mock.patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "ok\n", "")) as run, \
                 mock.patch.dict(os.environ, {"K_INSTRUMENT_RUNTIME_DIR": "/tmp/rt"}), \
                 mock.patch.object(sys, "platform", "linux"):
                ok, _ = cc_gcc.compile(tpath / "a.c", tpath / "a.out", opt=2, defines=("FOO=1",),
                                       cpp=True, warn="none", strict_decls=True, runtime=rt2, log=tpath / "ok.log")
                self.assertTrue(ok)
                compile_args, link_args = [call.args[0] for call in run.call_args_list]
                self.assertIn("-fcoverage-mapping", compile_args)
                self.assertIn("-fprofile-instr-generate", link_args)
                run.reset_mock()
                ok, _ = cc_nocxx.compile(tpath / "a.c", tpath / "b.out", opt=0, strict_decls=True, runtime=rt2)
                self.assertTrue(ok)
                compile_args, link_args = [call.args[0] for call in run.call_args_list]
                self.assertNotIn("-fcoverage-mapping", compile_args)
                self.assertNotIn("-fprofile-instr-generate", compile_args)
                self.assertNotIn("-fprofile-instr-generate", link_args)
                ok, _ = cc_msvc.compile(tpath / "a.c", tpath / "m.exe", opt=1, defines=("A",),
                                        cpp=True, warn="none", runtime=rt2)
                self.assertTrue(ok)
                c1 = tpath / "p1.c"
                c1.write_text("int main(void){return 0;}\n", encoding="utf-8")
                ok, _ = cc_gcc.compile_programs([c1], tpath / "multi")
                self.assertTrue(ok)
                ok, _ = cc_gcc.compile_shared(c1, tpath / "a.so", includes=[tpath])
                self.assertTrue(ok)
                ok, _ = cc_msvc.compile_shared([c1], tpath / "a.dll", includes=[tpath])
                self.assertTrue(ok)

            # _first_line OSError + normal stdout/stderr/empty, _version_of, _toolset_name, _is_real_gcc
            with mock.patch.object(subprocess, "run", side_effect=OSError("missing")):
                self.assertEqual(mod._first_line(["no_such"]), "")
            self.assertEqual(mod._first_line([sys.executable, "-c", "print('  ok  ')"]), "ok")
            self.assertEqual(mod._first_line([sys.executable, "-c", "import sys; sys.stderr.write('err\\n')"],
                                             stderr_too=True), "err")
            self.assertEqual(mod._first_line([sys.executable, "-c", ""]), "")
            self.assertEqual(mod._version_of("clang version 17.0.1"), "17.0.1")
            self.assertEqual(mod._version_of("gcc 13.2"), "13.2")
            self.assertEqual(mod._version_of(""), "unknown")
            self.assertEqual(mod._toolset_name("14.50.1"), "v145")
            self.assertEqual(mod._toolset_name("14.38.1"), "v143")
            self.assertEqual(mod._toolset_name("9.0"), "msvc")
            with mock.patch.object(mod, "_first_line", return_value="gcc (Ubuntu) 13.2"):
                self.assertTrue(mod._is_real_gcc("gcc"))

            # find_ccs (MSVC branch, GCC/Clang branch, Windows empty warning)
            vc_root = tpath / "vs"
            cl_exe = vc_root / "VC" / "Tools" / "MSVC" / "14.38" / "bin" / "Hostx64" / "x64" / "cl.exe"
            clangcl = vc_root / "VC" / "Tools" / "Llvm" / "x64" / "bin" / "clang-cl.exe"
            clang_in_vs = vc_root / "VC" / "Tools" / "Llvm" / "x64" / "bin" / "clang.exe"
            for p_exe in (cl_exe, clangcl, clang_in_vs):
                p_exe.parent.mkdir(parents=True, exist_ok=True)
                p_exe.write_text("", encoding="utf-8")
            with mock.patch.object(mod, "msvc_root", return_value=vc_root), \
                 mock.patch.dict(os.environ, {"VCToolsVersion": "14.38"}), \
                 mock.patch.object(mod, "_first_line", return_value="version 19.38"):
                found_vs = mod.find_ccs()
                self.assertIn("v143", found_vs)
                self.assertIn("clang", found_vs)

            with mock.patch.object(mod, "msvc_root", return_value=None), \
                 mock.patch.object(shutil, "which", side_effect=lambda x: f"/usr/bin/{x}" if x in ("gcc", "clang") else None), \
                 mock.patch.object(mod, "_is_real_gcc", return_value=False), \
                 mock.patch.object(mod, "_first_line", return_value="clang version 16.0"):
                found_nix = mod.find_ccs()
                self.assertEqual(list(found_nix.keys()), ["clang"])

            with mock.patch.object(mod, "msvc_root", return_value=None), \
                 mock.patch.object(shutil, "which", return_value=None), \
                 mock.patch.object(mod, "IS_WINDOWS", True), \
                 contextlib.redirect_stderr(io.StringIO()) as err:
                self.assertEqual(mod.find_ccs(), {})
                self.assertIn("no Visual Studio found", err.getvalue())

            # find_clang_c (in VS & absent)
            with mock.patch.object(shutil, "which", return_value=None), \
                 mock.patch.object(mod, "msvc_root", return_value=vc_root), \
                 mock.patch.object(mod, "_first_line", return_value="clang version 17.0"):
                self.assertIsNotNone(mod.find_clang_c())
            with mock.patch.object(shutil, "which", return_value=None), \
                 mock.patch.object(mod, "msvc_root", return_value=None):
                self.assertIsNone(mod.find_clang_c())

            # test_cc
            with mock.patch.object(mod, "find_ccs", return_value={"v143": cc_msvc, "clang": cc_gcc}), \
                 mock.patch.object(mod, "find_clang_c", return_value=cc_gcc):
                self.assertEqual(mod.test_cc("native"), cc_msvc)
                self.assertEqual(mod.test_cc("clang"), cc_gcc)
                self.assertEqual(mod.test_cc("msvc"), cc_msvc)
                self.assertEqual(mod.test_cc("v143"), cc_msvc)
                with self.assertRaises(SystemExit):
                    mod.test_cc("nonexistent")

            # sanitizer helpers & find_rustc
            with mock.patch.dict(os.environ, {"LSAN_OPTIONS": ""}):
                mod.use_sanitizer_suppressions()
                self.assertIn("lsan.supp", os.environ["LSAN_OPTIONS"])
            self.assertTrue(mod.sanitizer_failure("ERROR: AddressSanitizer: heap-use-after-free"))
            self.assertFalse(mod.sanitizer_failure("normal error"))
            with mock.patch.object(shutil, "which", return_value="/usr/bin/rustc"):
                self.assertEqual(mod.find_rustc(), Path("/usr/bin/rustc"))
            with mock.patch.object(shutil, "which", return_value=None):
                mod.find_rustc()

            # _peak_windows (OSError, fail, success)
            with mock.patch.object(ctypes, "WinDLL", side_effect=OSError("no psapi"), create=True):
                self.assertEqual(mod._peak_windows(1), 0)
            fake_psapi_fail = types.SimpleNamespace(GetProcessMemoryInfo=lambda *a: 0)
            with mock.patch.object(ctypes, "WinDLL", return_value=fake_psapi_fail, create=True):
                self.assertEqual(mod._peak_windows(1), 0)

            def fake_gpmi(_h, ptr, _cb):
                pmc = ctypes.cast(ptr, ctypes.POINTER(mod._PMC)).contents
                pmc.PeakWorkingSetSize = 4096
                return 1

            fake_psapi_ok = types.SimpleNamespace(GetProcessMemoryInfo=fake_gpmi)
            with mock.patch.object(ctypes, "WinDLL", return_value=fake_psapi_ok, create=True):
                self.assertEqual(mod._peak_windows(1), 4096)

            # run_measured (POSIX real + mocked Windows)
            echo_sh = make_executable(tpath / "echo_sh", "#!/bin/sh\ncat\necho done\n")
            stdin_f = tpath / "in.txt"
            stdin_f.write_text("hi\n", encoding="utf-8")
            res = mod.run_measured(echo_sh, stdin_path=stdin_f, output_dir=tpath)
            self.assertEqual(res.code, 0)
            self.assertIn("hi", res.out)

            class FakePopen:
                def __init__(self, _argv, stdin=None, stdout=None, stderr=None, env=None):
                    self._handle = 99
                    self.returncode = 0
                    stdout.write(b"win-out\n")
                    stderr.write(b"win-err\n")
                def wait(self):
                    return 0

            with mock.patch.object(mod, "IS_WINDOWS", True), \
                 mock.patch.object(subprocess, "Popen", FakePopen), \
                 mock.patch.object(mod, "_peak_windows", return_value=8192):
                wres = mod.run_measured(echo_sh, stdin_path=stdin_f, output_dir=tpath)
                self.assertEqual(wres.peak, 8192)
                self.assertEqual(wres.out, "win-out")

            # run_capture (normal, stdin_path, ETXTBSY retry, non-ETXTBSY re-raise)
            rc, out_s, _ = mod.run_capture([echo_sh], stdin_path=stdin_f)
            self.assertEqual(rc, 0)
            self.assertIn("hi", out_s)
            ebusy = OSError(errno.ETXTBSY, "busy")
            with mock.patch.object(subprocess, "run", side_effect=[ebusy, subprocess.CompletedProcess([], 0, b"ok", b"")]), \
                 mock.patch.object(mod.time, "sleep"):
                self.assertEqual(mod.run_capture(["x"])[1], "ok")
            with mock.patch.object(subprocess, "run", side_effect=OSError(errno.ENOENT, "nope")):
                with self.assertRaises(OSError):
                    mod.run_capture(["x"])

            # cpu_name, ram_bytes, os_name across macOS / Linux / Windows
            # macOS
            with mock.patch.object(mod, "IS_WINDOWS", False), mock.patch.object(mod, "IS_MACOS", True), \
                 mock.patch.object(mod, "_first_line", return_value="MockAppleSilicon"):
                self.assertEqual(mod.cpu_name(), "MockAppleSilicon")
                self.assertGreater(mod.ram_bytes(), 0)
                self.assertIn("macOS", mod.os_name())
            with mock.patch.object(mod, "IS_WINDOWS", False), mock.patch.object(mod, "IS_MACOS", True), \
                 mock.patch.object(mod, "_first_line", return_value=""):
                self.assertTrue(bool(mod.cpu_name()))
            # Linux
            fake_cpuinfo = tpath / "cpuinfo"
            fake_cpuinfo.write_text("processor : 0\nmodel name : MockCPU\n", encoding="utf-8")
            real_read_text = Path.read_text

            def read_cpuinfo(self_p, *a, **kw):
                if str(self_p) == "/proc/cpuinfo":
                    return fake_cpuinfo.read_text(*a, **kw)
                return real_read_text(self_p, *a, **kw)

            with mock.patch.object(mod, "IS_WINDOWS", False), mock.patch.object(mod, "IS_MACOS", False), \
                 mock.patch.object(Path, "read_text", read_cpuinfo):
                self.assertEqual(mod.cpu_name(), "MockCPU")
                self.assertTrue(bool(mod.os_name()))
            with mock.patch.object(mod, "IS_WINDOWS", False), mock.patch.object(mod, "IS_MACOS", False), \
                 mock.patch.object(Path, "read_text", side_effect=OSError("no proc")):
                self.assertTrue(bool(mod.cpu_name()))
            with mock.patch.object(mod, "IS_WINDOWS", False), \
                 mock.patch.object(os, "sysconf", side_effect=ValueError("bad")), \
                 mock.patch.object(mod, "_first_line", return_value="1048576"):
                self.assertEqual(mod.ram_bytes(), 1048576)

            # Windows cpu_name, ram_bytes, os_name
            fake_winreg = types.SimpleNamespace(
                HKEY_LOCAL_MACHINE=1,
                OpenKey=lambda *a: contextlib.nullcontext(1),
                QueryValueEx=lambda *a: ("WinCPU ", 1),
            )
            with mock.patch.object(mod, "IS_WINDOWS", True), \
                 mock.patch.dict(sys.modules, {"winreg": fake_winreg}):
                self.assertEqual(mod.cpu_name(), "WinCPU")
                self.assertIn("Windows", mod.os_name())
            fake_winreg_err = types.SimpleNamespace(
                HKEY_LOCAL_MACHINE=1,
                OpenKey=mock.Mock(side_effect=OSError("denied")),
            )
            with mock.patch.object(mod, "IS_WINDOWS", True), \
                 mock.patch.dict(sys.modules, {"winreg": fake_winreg_err}):
                self.assertTrue(bool(mod.cpu_name()))

            def fake_gms(ptr):
                ctypes.cast(ptr, ctypes.POINTER(ctypes.c_uint32 * 4))
                # Write ullTotalPhys at offset 8
                ctypes.memmove(ctypes.addressof(ptr._obj) + 8, ctypes.byref(ctypes.c_uint64(65536)), 8)
                return 1

            fake_windll = types.SimpleNamespace(kernel32=types.SimpleNamespace(GlobalMemoryStatusEx=fake_gms))
            with mock.patch.object(mod, "IS_WINDOWS", True), \
                 mock.patch.object(ctypes, "windll", fake_windll, create=True):
                self.assertEqual(mod.ram_bytes(), 65536)
            fake_windll_0 = types.SimpleNamespace(kernel32=types.SimpleNamespace(GlobalMemoryStatusEx=lambda _p: 0))
            with mock.patch.object(mod, "IS_WINDOWS", True), \
                 mock.patch.object(ctypes, "windll", fake_windll_0, create=True):
                self.assertEqual(mod.ram_bytes(), 0)


# ---------------------------------------------------------------------------
# 7. scripts/reproduce_core.py
# ---------------------------------------------------------------------------

class TestReproduceCore(unittest.TestCase):
    def _make_fake_repo(self, td: Path) -> Path:
        repo = td / "repo"
        (repo / "packages" / "physics").mkdir(parents=True)
        (repo / "packages" / "gfx").mkdir(parents=True)
        (repo / "samples" / "expected").mkdir(parents=True)
        (repo / "samples" / "expected" / "tour.out").write_text("tour ok\n", encoding="utf-8")
        (repo / "hello.txt").write_text("hello\n", encoding="utf-8")
        return repo

    def test_helpers_and_lanes(self):
        mod = MODS["reproduce_core"]
        with tempfile.TemporaryDirectory(prefix="k-test-repro-") as td:
            tpath = Path(td)
            repo = self._make_fake_repo(tpath)

            # Real output() & git_paths() helpers
            self.assertEqual(mod.output(sys.executable, "-c", "print('ok')"), "ok")
            self.assertIn(Path("README.md"), mod.git_paths(os.environ, "--cached", "README.md"))

            # first_difference
            self.assertIsNone(mod.first_difference({"a": 1}, {"a": 1}, "r"))
            self.assertEqual(mod.first_difference({"a": 1}, {"a": 1, "b": 2}, "r")["path"], "r/b")
            self.assertEqual(mod.first_difference({"a": 1, "b": 2}, {"a": 1}, "r")["path"], "r/b")
            self.assertEqual(mod.first_difference({"a": {"x": 1}}, {"a": {"x": 2}}, "r")["path"], "r/a/x")

            # source_inputs: tracked + untracked + .DS_Store + missing + symlink error + git diff error
            (repo / ".DS_Store").write_bytes(b"ds")
            (repo / "extra.txt").write_text("e", encoding="utf-8")
            dest = repo / "out_inside"
            (dest / "ignored.txt").parent.mkdir()
            (dest / "ignored.txt").write_text("i", encoding="utf-8")
            with mock.patch.object(mod, "ROOT", repo), \
                 mock.patch.object(mod, "git_paths", side_effect=[
                     {Path("hello.txt"), Path("deleted.txt")},
                     {Path(".DS_Store"), Path("extra.txt"), Path("out_inside/ignored.txt")},
                 ]), \
                 mock.patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0, b"", b"")), \
                 mock.patch.object(mod, "output", side_effect=["abc123", "1700000000"]):
                si = mod.source_inputs({}, dest)
                self.assertTrue(si["dirty"])
                self.assertIn("hello.txt", si["files"])
                self.assertNotIn(".DS_Store", si["files"])
                self.assertNotIn("out_inside/ignored.txt", si["files"])

            # symlink error in source_inputs
            (repo / "sym").symlink_to(repo / "hello.txt")
            with mock.patch.object(mod, "ROOT", repo), \
                 mock.patch.object(mod, "git_paths", side_effect=[{Path("sym")}, set()]):
                with self.assertRaises(mod.ReproductionError):
                    mod.source_inputs({}, dest)
            (repo / "sym").unlink()

            # git diff rc=2 error
            with mock.patch.object(mod, "ROOT", repo), \
                 mock.patch.object(mod, "git_paths", side_effect=[{Path("hello.txt")}, set()]), \
                 mock.patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 2, b"", b"")):
                with self.assertRaises(mod.ReproductionError):
                    mod.source_inputs({}, dest)

            # host_inputs (Linux missing tool, Linux success, macOS missing SDK settings, macOS success)
            fake_tool = tpath / "tool"
            fake_tool.write_bytes(b"bin")
            with mock.patch.object(sys, "platform", "linux"), \
                 mock.patch.object(shutil, "which", return_value=None):
                with self.assertRaises(mod.ReproductionError):
                    mod.host_inputs(None, str(fake_tool), str(fake_tool), {"PATH": "/bin"})

            os_rel = tpath / "os-release"
            os_rel.write_text("NAME=Ubuntu\n", encoding="utf-8")
            real_read_text = Path.read_text

            def read_osrel(self_p, *a, **kw):
                if str(self_p) == "/etc/os-release":
                    return os_rel.read_text(*a, **kw)
                return real_read_text(self_p, *a, **kw)

            with mock.patch.object(sys, "platform", "linux"), \
                 mock.patch.object(shutil, "which", return_value=str(fake_tool)), \
                 mock.patch.object(Path, "read_text", read_osrel), \
                 mock.patch.object(mod, "output", return_value="ver 1.0"):
                hi_lin = mod.host_inputs(None, str(fake_tool), str(fake_tool), {"PATH": "/bin"})
                self.assertIn("linux", hi_lin)

            sdk_dir = tpath / "MacOSX.sdk"
            sdk_dir.mkdir()
            with mock.patch.object(sys, "platform", "darwin"), \
                 mock.patch.object(mod, "output", return_value=str(sdk_dir)):
                with self.assertRaises(mod.ReproductionError):
                    mod.host_inputs("/Dev", str(fake_tool), str(fake_tool), {"PATH": "/bin"})
            (sdk_dir / "SDKSettings.json").write_text("{}", encoding="utf-8")
            with mock.patch.object(sys, "platform", "darwin"), \
                 mock.patch.object(mod, "output", side_effect=[
                     str(sdk_dir), str(fake_tool), str(fake_tool), str(fake_tool),
                     str(fake_tool), str(fake_tool), "macOS 15", "15.0", "24A",
                     "v1", "v2", "v3", "v4", "v5", "v6", "v7",
                 ]):
                hi_mac = mod.host_inputs("/Dev", str(fake_tool), str(fake_tool), {"PATH": "/bin"})
                self.assertIn("sdk", hi_mac)

            # native_archives (no pin, missing file, bad digest, success)
            deps_dir = tpath / "deps"
            deps_dir.mkdir()
            (repo / "packages" / "physics" / "CMakeLists.txt").write_text("nothing\n", encoding="utf-8")
            with mock.patch.object(mod, "ROOT", repo):
                with self.assertRaises(mod.ReproductionError):
                    mod.native_archives(deps_dir)

            # Create real tar.gz archives and compute their hashes
            hashes = {}
            for dep in ("k_box3d", "k_sdl", "k_nuklear"):
                src_d = tpath / f"src_{dep}" / f"{dep}-1.0"
                src_d.mkdir(parents=True)
                (src_d / "file.txt").write_text(dep, encoding="utf-8")
                arc = deps_dir / f"{dep}.tar.gz"
                with tarfile.open(arc, "w:gz") as tf:
                    tf.add(src_d, arcname=f"{dep}-1.0")
                hashes[dep] = mod.file_digest(arc)

            (repo / "packages" / "physics" / "CMakeLists.txt").write_text(
                f"FetchContent_Declare(k_box3d URL https://ex/box3d.tar.gz URL_HASH SHA256={hashes['k_box3d']})\n",
                encoding="utf-8",
            )
            (repo / "packages" / "gfx" / "CMakeLists.txt").write_text(
                f"FetchContent_Declare(k_sdl URL https://ex/sdl-3.2.tar.gz URL_HASH SHA256={hashes['k_sdl']})\n"
                f"FetchContent_Declare(k_nuklear URL https://ex/nk.tar.gz URL_HASH SHA256={hashes['k_nuklear']})\n",
                encoding="utf-8",
            )
            with mock.patch.object(mod, "ROOT", repo):
                # Missing archive error
                with self.assertRaises(mod.ReproductionError):
                    mod.native_archives(tpath / "empty_deps")
                # Success
                arcs = mod.native_archives(deps_dir)
                self.assertEqual(set(arcs.keys()), {"k_box3d", "k_sdl", "k_nuklear"})
                # Digest mismatch
                (deps_dir / "k_box3d.tar.gz").write_bytes(b"corrupted")
                with self.assertRaises(mod.ReproductionError):
                    mod.native_archives(deps_dir)
                # Restore archive
                with tarfile.open(deps_dir / "k_box3d.tar.gz", "w:gz") as tf:
                    tf.add(tpath / "src_k_box3d" / "k_box3d-1.0", arcname="k_box3d-1.0")

            # native_sources (digest mismatch, multi-root error, valid)
            ns_lane = tpath / "ns_lane"
            ns_lane.mkdir()
            with self.assertRaises(mod.ReproductionError):
                mod.native_sources(ns_lane, {"k_box3d": {**arcs["k_box3d"], "sha256": "0" * 64}}, 1700000000)
            # Multi-root tar
            bad_tar = tpath / "bad_multi.tar.gz"
            with tarfile.open(bad_tar, "w:gz") as tf:
                f1 = tpath / "f1.txt"
                f1.write_text("1", encoding="utf-8")
                tf.add(f1, arcname="f1.txt")
                tf.add(f1, arcname="f2.txt")
            with self.assertRaises(mod.ReproductionError):
                mod.native_sources(tpath / "ns_bad2", {"bad": {"path": str(bad_tar), "sha256": mod.file_digest(bad_tar)}}, 1700000000)
            ns_ok = mod.native_sources(tpath / "ns_ok", arcs, 1700000000)
            self.assertTrue((ns_ok["k_box3d"] / "file.txt").is_file())

            # discover (invalid version, invalid epoch, darwin bundled, linux core)
            fake_src = {
                "commit": "abc", "dirty": False, "epoch": 1700000000, "sha256": "1" * 64,
                "files": {"hello.txt": {"sha256": mod.file_digest(repo / "hello.txt"), "size": 6, "mode": 0o644, "tracked": True}},
            }
            fake_host = {"arch": "arm64", "sdk": {"path": str(sdk_dir)}, "tools": {"ld": {"path": "/usr/bin/ld"}}}
            base_args = types.SimpleNamespace(out=tpath / "out", epoch=None, version="bad version!", profile="core", deps=deps_dir)
            with mock.patch.object(mod, "source_inputs", return_value=fake_src), \
                 mock.patch.object(mod, "host_inputs", return_value=fake_host):
                with self.assertRaises(mod.ReproductionError):
                    mod.discover(base_args, {}, "/Dev", "cmake", "ninja")
                base_args.version = "v1.0.0"
                base_args.epoch = -1
                with self.assertRaises(mod.ReproductionError):
                    mod.discover(base_args, {}, "/Dev", "cmake", "ninja")
                base_args.epoch = 1700000000
                base_args.profile = "bundled"
                with mock.patch.object(sys, "platform", "darwin"), \
                     mock.patch.object(mod, "ROOT", repo):
                    disc_b = mod.discover(base_args, {}, "/Dev", "cmake", "ninja")
                    self.assertEqual(disc_b["build"]["options"]["K_BUILTIN_LIBS"], "all")
                base_args.profile = "core"
                fake_host_lin = {"arch": "x86_64", "tools": {"ld": {"path": "/usr/bin/ld"}}}
                with mock.patch.object(sys, "platform", "linux"), \
                     mock.patch.object(mod, "host_inputs", return_value=fake_host_lin):
                    disc_c = mod.discover(base_args, {}, None, "cmake", "ninja")
                    self.assertEqual(disc_c["archive"]["name"], "klang-v1.0.0-linux-x64-core")

            # snapshot (real git init/add + digest mismatch)
            snap_dir = tpath / "snap1"
            with mock.patch.object(mod, "ROOT", repo):
                mod.snapshot(snap_dir, fake_src["files"], 1700000000, {"PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull})
                self.assertTrue((snap_dir / "hello.txt").is_file())
                with self.assertRaises(mod.ReproductionError):
                    mod.snapshot(tpath / "snap_bad", {"hello.txt": {**fake_src["files"]["hello.txt"], "sha256": "0" * 64}}, 1700000000, {})

            # run_step (capture=True, fail)
            st, out_b = mod.run_step(tpath / "ok.log", sys.executable, "-c", "print('hi')", cwd=tpath, env=os.environ, capture=True)
            self.assertEqual(out_b.strip(), b"hi")
            with self.assertRaises(mod.ReproductionError):
                mod.run_step(tpath / "fail.log", sys.executable, "-c", "import sys; sys.exit(3)", cwd=tpath, env=os.environ)

            # package_lane & smoke_lane across core (macOS and Linux) and bundled (macOS)
            for profile, is_mac in (("core", True), ("bundled", True), ("core", False)):
                lane_parent = tpath / f"run_{profile}_{is_mac}"
                lane_parent.mkdir()
                lane = lane_parent / "a"
                inputs = {
                    "profile": profile,
                    "source": {"files": fake_src["files"]},
                    "native_archives": arcs if profile == "bundled" else {},
                    "host": {
                        "arch": "arm64" if is_mac else "x86_64",
                        **({"sdk": {"path": str(sdk_dir)}} if is_mac else {}),
                        "tools": {k: {"path": f"/usr/bin/{k}"} for k in ("cmake", "ninja", "cc", "cxx", "ar", "ranlib", "ld", "python")},
                    },
                    "build": {"options": {"K_VERSION": "v1"}, "link_flags": ["-fuse-ld=lld"]},
                    "archive": {"name": f"klang-v1-{profile}", "epoch": 1700000000},
                    "environment": {"PATH": "/usr/bin:/bin"},
                }

                def make_fake_run_step(prof, fail_mode=None):
                    def _rs(log, *args, cwd, env, capture=False):
                        log.write_bytes(b"log\n")
                        ln = log.name
                        if ln == "configure.log":
                            b_dir = Path(args[args.index("-B") + 1])
                            b_dir.mkdir(parents=True, exist_ok=True)
                            (b_dir / "k").write_bytes(b"bin")
                        elif ln == "package.log":
                            staged = Path(args[args.index("--out") + 1])
                            (staged / "stdlib").mkdir(parents=True, exist_ok=True)
                            (staged / "samples").mkdir(parents=True, exist_ok=True)
                            (staged / "samples" / "01_tour.k").write_text("fn main(){}\n", encoding="utf-8")
                            (staged / "k").write_bytes(b"#!/bin/sh\n")
                            if is_mac:
                                (staged / "native-runtime").mkdir(parents=True, exist_ok=True)
                                (staged / "native-runtime" / f"{mod.MACOS_DEPLOYMENT_TARGET}.o").write_bytes(b"OBJ")
                            if fail_mode == "core_has_pkg":
                                (staged / "pkg").mkdir(parents=True)
                            elif prof == "bundled":
                                for p_n in ("gfx", "physics"):
                                    if fail_mode != "missing_rsp" or p_n != "physics":
                                        (staged / "pkg" / p_n / "lib").mkdir(parents=True, exist_ok=True)
                                        (staged / "pkg" / p_n / "link-cc.rsp").write_text("-lm\n", encoding="utf-8")
                                        (staged / "pkg" / p_n / "lib" / f"lib{p_n}.a").write_bytes(b"AR")
                                if fail_mode != "missing_lic":
                                    for lic in ("physics/box3d/LICENSE", "gfx/sdl/LICENSE.txt", "gfx/nuklear/LICENSE"):
                                        lp = staged / "licenses" / lic
                                        lp.parent.mkdir(parents=True, exist_ok=True)
                                        lp.write_text("MIT", encoding="utf-8")
                        elif ln == "archive.log":
                            staged = Path(args[-2])
                            arc = Path(args[-1])
                            MODS["archive_release"].write_tar(staged, open(arc, "wb"), 1700000000)
                        elif ln == "native-build.log":
                            log.write_bytes(b"no packaged\n" if fail_mode == "no_packaged_rt" else b"using packaged runtime object\n")
                            Path(args[args.index("-o") + 1]).write_bytes(b"EXE")
                        elif ln == "native-fallback.log":
                            log.write_bytes(b"using packaged runtime object\n" if fail_mode == "bad_fallback" else b"compiling the runtime\n")
                            Path(args[args.index("-o") + 1]).write_bytes(b"EXE")
                        elif ln == "packages-build.log":
                            Path(args[args.index("-o") + 1]).write_bytes(b"EXE")
                        elif ln in ("jit.log", "native-run.log"):
                            return {"seconds": 0.01}, (b"wrong\n" if fail_mode == "wrong_tour" else b"tour ok\n")
                        elif ln == "native-fallback-run.log":
                            return {"seconds": 0.01}, (b"wrong\n" if fail_mode == "wrong_fb" else b"tour ok\n")
                        elif ln in ("packages-jit.log", "packages-run.log"):
                            return {"seconds": 0.01}, (b"bad\n" if fail_mode == "wrong_pkg" else b"native packages ready\n")
                        elif ln.endswith("-cache.log"):
                            nb = 10 if fail_mode == "pkg_rebuilt" and ln == "packages-cache.log" else 0
                            return {"seconds": 0.01}, json.dumps({"home": "/x", "groups_bytes": {"native_packages": nb}}).encode()
                        elif ln.endswith("-prune.log"):
                            rem = 5 if fail_mode == "prune_left" else 0
                            return {"seconds": 0.01}, json.dumps({"home": "/x", "budget_met": rem == 0, "remaining_bytes": rem}).encode()
                        return {"seconds": 0.01}, b""
                    return _rs

                with mock.patch.object(mod, "ROOT", repo), \
                     mock.patch.object(mod, "snapshot", side_effect=lambda s, m, e, env: (s.mkdir(), (s / "samples" / "expected").mkdir(parents=True), (s / "samples" / "expected" / "tour.out").write_text("tour ok\n", encoding="utf-8"))), \
                     mock.patch.object(mod, "run_step", side_effect=make_fake_run_step(profile)):
                    stats, files = mod.package_lane(lane, inputs, 2)
                    mod.smoke_lane(lane, inputs, files, stats)
                    self.assertIn("tour_prune", stats)

                # Test error checks in package_lane & smoke_lane
                if profile == "core" and is_mac:
                    with mock.patch.object(mod, "snapshot", side_effect=lambda s, *a: s.mkdir()), \
                         mock.patch.object(mod, "run_step", side_effect=make_fake_run_step("core", "core_has_pkg")):
                        with self.assertRaises(mod.ReproductionError):
                            mod.package_lane(lane_parent / "err_pkg", inputs, 1)
                    for fm in ("wrong_tour", "no_packaged_rt", "bad_fallback", "wrong_fb", "prune_left"):
                        elane = lane_parent / f"err_{fm}"
                        with mock.patch.object(mod, "snapshot", side_effect=lambda s, *a: (s.mkdir(), (s / "samples" / "expected").mkdir(parents=True), (s / "samples" / "expected" / "tour.out").write_text("tour ok\n", encoding="utf-8"))), \
                             mock.patch.object(mod, "run_step", side_effect=make_fake_run_step("core", fm)):
                            st_e, fl_e = mod.package_lane(elane, inputs, 1)
                            with self.assertRaises(mod.ReproductionError):
                                mod.smoke_lane(elane, inputs, fl_e, st_e)
                    # Extracted payload differs + private_home/pkg exists
                    elane2 = lane_parent / "err_diff"
                    with mock.patch.object(mod, "snapshot", side_effect=lambda s, *a: s.mkdir()), \
                         mock.patch.object(mod, "run_step", side_effect=make_fake_run_step("core")):
                        st_e, fl_e = mod.package_lane(elane2, inputs, 1)
                        with self.assertRaises(mod.ReproductionError):
                            mod.smoke_lane(elane2, inputs, {"extra": {"mode": 0o644}}, st_e)
                    elane3 = lane_parent / "err_homepkg"
                    with mock.patch.object(mod, "snapshot", side_effect=lambda s, *a: (s.mkdir(), (s / "samples" / "expected").mkdir(parents=True), (s / "samples" / "expected" / "tour.out").write_text("tour ok\n", encoding="utf-8"))), \
                         mock.patch.object(mod, "run_step", side_effect=make_fake_run_step("core")):
                        st_e, fl_e = mod.package_lane(elane3, inputs, 1)
                        (elane3 / "smoke" / "k-home" / "pkg").mkdir(parents=True)
                        # smoke_lane calls smoke.mkdir() -> patch Path.mkdir to exist_ok for this test
                        real_mkdir = Path.mkdir
                        with mock.patch.object(Path, "mkdir", lambda self_p, mode=0o777, parents=False, exist_ok=False: real_mkdir(self_p, mode, parents, True)):
                            with self.assertRaises(mod.ReproductionError):
                                mod.smoke_lane(elane3, inputs, fl_e, st_e)
                elif profile == "bundled":
                    for fm in ("missing_rsp", "missing_lic"):
                        with mock.patch.object(mod, "snapshot", side_effect=lambda s, *a: s.mkdir()), \
                             mock.patch.object(mod, "run_step", side_effect=make_fake_run_step("bundled", fm)):
                            with self.assertRaises(mod.ReproductionError):
                                mod.package_lane(lane_parent / f"err_{fm}", inputs, 1)
                    for fm in ("wrong_pkg", "pkg_rebuilt"):
                        elane = lane_parent / f"err_{fm}"
                        with mock.patch.object(mod, "snapshot", side_effect=lambda s, *a: (s.mkdir(), (s / "samples" / "expected").mkdir(parents=True), (s / "samples" / "expected" / "tour.out").write_text("tour ok\n", encoding="utf-8"))), \
                             mock.patch.object(mod, "run_step", side_effect=make_fake_run_step("bundled", fm)):
                            st_e, fl_e = mod.package_lane(elane, inputs, 1)
                            with self.assertRaises(mod.ReproductionError):
                                mod.smoke_lane(elane, inputs, fl_e, st_e)

            # main() CLI validation branches
            with mock.patch.object(sys, "version_info", (3, 11, 0)):
                code, _, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "o1")])
                self.assertEqual(code, 2)
            with mock.patch.object(sys, "platform", "darwin"):
                code, _, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "o2"), "--jobs", "0"])
                self.assertEqual(code, 2)
            with mock.patch.object(sys, "platform", "linux"), mock.patch.object(platform, "machine", return_value="x86_64"):
                code, _, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "o2"), "--profile", "bundled"])
                self.assertEqual(code, 2)
            with mock.patch.object(sys, "platform", "linux"), mock.patch.object(platform, "machine", return_value="riscv64"):
                code, _, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "o2")])
                self.assertEqual(code, 2)
            with mock.patch.object(sys, "platform", "win32"):
                code, _, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "o2")])
                self.assertEqual(code, 2)
            with mock.patch.object(sys, "platform", "darwin"), mock.patch.object(shutil, "which", return_value=None):
                code, _, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "o2")])
                self.assertEqual(code, 2)
            with mock.patch.object(sys, "platform", "darwin"), \
                 mock.patch.object(shutil, "which", return_value="/usr/bin/true"), \
                 mock.patch.object(mod, "output", return_value="/Dev"):
                code, _, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(mod.ROOT)])
                self.assertEqual(code, 2)

            # main() end-to-end mocked: pass, lock mismatch, archive_sha256 mismatch, and __main__
            fake_inputs = {"host": {"arch": "arm64"}, "archive": {"name": "k", "epoch": 0}}
            fake_stats_a = {"archive_sha256": "aaa", "download_bytes": 10, "installed_bytes": 20}
            fake_stats_b = {"archive_sha256": "bbb", "download_bytes": 10, "installed_bytes": 20}
            with mock.patch.object(sys, "platform", "darwin"), \
                 mock.patch.object(shutil, "which", return_value="/usr/bin/true"), \
                 mock.patch.object(mod, "output", return_value="/Dev"), \
                 mock.patch.object(mod, "discover", return_value=fake_inputs), \
                 mock.patch.object(mod, "package_lane", return_value=(fake_stats_a, {"f": 1})), \
                 mock.patch.object(mod, "smoke_lane"):
                code, out_s, _ = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "pass_run"), "--serial"])
                self.assertEqual(code, 0, out_s)
                self.assertIn("Both releases match", out_s)

                # Lock mismatch
                lockf = tpath / "lock.json"
                lockf.write_text(json.dumps({"host": {"arch": "x86_64"}}), encoding="utf-8")
                code, _, err_s = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "lock_fail"), "--lock", str(lockf)])
                self.assertEqual(code, 1)
                self.assertIn("pinned inputs differ", err_s)

            # Archive mismatch (lane a vs lane b)
            with mock.patch.object(sys, "platform", "linux"), \
                 mock.patch.object(platform, "machine", return_value="x86_64"), \
                 mock.patch.object(shutil, "which", return_value="/usr/bin/true"), \
                 mock.patch.object(mod, "discover", return_value=fake_inputs), \
                 mock.patch.object(mod, "package_lane", side_effect=[(fake_stats_a, {"f": 1}), (fake_stats_b, {"f": 1})]), \
                 mock.patch.object(mod, "smoke_lane"):
                code, _, err_s = run_main_cli(mod, ["reproduce_core.py", "--out", str(tpath / "diff_fail"), "--serial"])
                self.assertEqual(code, 1)
                self.assertIn("independent releases differ", err_s)

            # Cover `if __name__ == "__main__":` via runpy (exits 2 on missing --out)
            with mock.patch.object(sys, "argv", ["reproduce_core.py"]), \
                 contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as cm:
                    runpy.run_path(str((SCRIPTS_DIR / "reproduce_core.py").resolve()), run_name="__main__")
                self.assertEqual(cm.exception.code, 2)


# ---------------------------------------------------------------------------
# 8. scripts/install.sh (bash DEBUG-trap line coverage)
# ---------------------------------------------------------------------------

@unittest.skipIf(os.name == "nt", "POSIX shell test")
class TestInstallSh(unittest.TestCase):
    def _run_install_sh(self, args: list[str], *, env: dict[str, str], shims: dict[str, str] | None = None,
                        extra_dir: Path | None = None, include_sys_bin: bool = True) -> subprocess.CompletedProcess:
        with tempfile.TemporaryDirectory(prefix="k-test-instsh-") as td:
            tpath = Path(td)
            trace_file = tpath / "trace.log"
            bin_dir = tpath / "bin"
            bin_dir.mkdir()
            if shims:
                for name, body in shims.items():
                    make_executable(bin_dir / name, body)
            path_parts = [str(bin_dir)]
            if extra_dir:
                path_parts.append(str(extra_dir))
            if include_sys_bin:
                path_parts.extend(["/usr/bin", "/bin"])
            full_env = {
                "PATH": ":".join(path_parts),
                "HOME": env.get("HOME", str(tpath / "home")),
                "TMPDIR": str(tpath / "tmp"),
                **env,
            }
            Path(full_env["HOME"]).mkdir(parents=True, exist_ok=True)
            Path(full_env["TMPDIR"]).mkdir(parents=True, exist_ok=True)
            wrapper = (
                f'exec 9>>"{trace_file}"\n'
                'set -o functrace\n'
                'trap \'printf "%s:%s\\n" "${BASH_SOURCE[0]:-}" "$LINENO" >&9\' DEBUG\n'
                f'source "{SH_SCRIPT.resolve()}" "$@"\n'
            )
            res = subprocess.run(["/bin/bash", "-c", wrapper, "install.sh", *args],
                                 env=full_env, capture_output=True, text=True)
            if trace_file.is_file():
                target = str(SH_SCRIPT.resolve())
                for line in trace_file.read_text(encoding="utf-8", errors="ignore").splitlines():
                    src, sep, ln = line.rpartition(":")
                    if sep and src == target and ln.isdigit():
                        SH_HITS.add(int(ln))
            return res

    def _build_release_fixture(self, repo_dir: Path, asset_name: str, *, include_k: bool = True,
                               k_works: bool = True, corrupt_sum: bool = False, missing_sum: bool = False) -> Path:
        repo_dir.mkdir(parents=True, exist_ok=True)
        payload = repo_dir / "stage" / "klang-payload"
        if payload.exists():
            shutil.rmtree(payload)
        payload.mkdir(parents=True, exist_ok=True)
        if include_k:
            make_executable(payload / "k", "#!/bin/sh\n" + ("echo 'k 0.2.0'\n" if k_works else "exit 1\n"))
        else:
            (payload / "readme.txt").write_text("no k\n", encoding="utf-8")
        arc = repo_dir / asset_name
        with tarfile.open(arc, "w:gz") as tf:
            tf.add(payload, arcname="klang-payload")
        digest = hashlib.sha256(arc.read_bytes()).hexdigest()
        if corrupt_sum:
            digest = "0" * 64
        sums = repo_dir / "SHA256SUMS"
        if missing_sum:
            sums.write_text("# comment only\n", encoding="utf-8")
        else:
            sums.write_text(f"# header\n{digest}  *{asset_name}\n", encoding="utf-8")
        return arc

    def _curl_shim(self, fixture_dir: Path, *, latest_json: str | None = None,
                   releases_json: str | None = None, fail_urls: tuple[str, ...] = ()) -> str:
        return textwrap.dedent(f"""\
            #!{sys.executable}
            import shutil, sys
            from pathlib import Path
            args = sys.argv[1:]
            out = Path(args[args.index("-o") + 1])
            url = args[-1]
            for pat in {fail_urls!r}:
                if pat in url:
                    sys.exit(22)
            LATEST = {latest_json!r}
            RELEASES = {releases_json!r}
            if url.endswith("/releases/latest"):
                if LATEST is None:
                    sys.exit(22)
                out.write_text(LATEST, encoding="utf-8")
                sys.exit(0)
            if "/releases?" in url:
                if RELEASES is None:
                    sys.exit(22)
                out.write_text(RELEASES, encoding="utf-8")
                sys.exit(0)
            name = url.rsplit("/", 1)[-1]
            src = Path({str(fixture_dir)!r}) / name
            if not src.is_file():
                sys.exit(22)
            shutil.copyfile(src, out)
        """)

    def _wget_shim(self, fixture_dir: Path, *, latest_json: str | None = None,
                   releases_json: str | None = None) -> str:
        return textwrap.dedent(f"""\
            #!{sys.executable}
            import shutil, sys
            from pathlib import Path
            args = sys.argv[1:]
            out = Path(args[args.index("-O") + 1])
            url = args[-1]
            LATEST = {latest_json!r}
            RELEASES = {releases_json!r}
            if url.endswith("/releases/latest"):
                if LATEST is None:
                    sys.exit(8)
                out.write_text(LATEST, encoding="utf-8")
                sys.exit(0)
            if "/releases?" in url:
                if RELEASES is None:
                    sys.exit(8)
                out.write_text(RELEASES, encoding="utf-8")
                sys.exit(0)
            name = url.rsplit("/", 1)[-1]
            shutil.copyfile(Path({str(fixture_dir)!r}) / name, out)
        """)

    def _uname_shim(self, sysname: str, machine: str) -> str:
        return f"#!/bin/sh\nif [ \"$1\" = \"-s\" ]; then echo {sysname}; else echo {machine}; fi\n"

    def _minimal_bin(self, dst: Path, exclude: set[str]) -> Path:
        dst.mkdir(parents=True, exist_ok=True)
        for cmd in ("tar", "gzip", "gunzip", "awk", "mktemp", "mkdir", "rm", "mv", "chmod", "dirname",
                    "basename", "find", "head", "grep", "cat", "tr", "printf", "sh"):
            if cmd in exclude:
                continue
            real = shutil.which(cmd, path="/usr/bin:/bin")
            if real:
                (dst / cmd).symlink_to(real)
        return dst

    def test_install_sh_all_paths(self):
        with tempfile.TemporaryDirectory(prefix="k-test-shfix-") as td:
            tpath = Path(td)
            fix = tpath / "fix"

            # 1. --help + argument parsing options & error cases
            r = self._run_install_sh(["--help"], env={})
            self.assertEqual(r.returncode, 0)
            self.assertIn("K programming language", r.stdout)

            for bad_args in (["-v"], ["-p"], ["-d"], ["--base-url"], ["--bogus"]):
                r = self._run_install_sh(bad_args, env={})
                self.assertEqual(r.returncode, 1)

            # 2. Platform & arch error paths (MINGW, unknown OS, bad KLANG_ARCH, bad uname -m)
            for uname_s, uname_m, extra_env in [
                ("MINGW64_NT", "x86_64", {}),
                ("FreeBSD", "x86_64", {}),
                ("Darwin", "riscv64", {}),
                ("Darwin", "x86_64", {"KLANG_ARCH": "mips"}),
            ]:
                r = self._run_install_sh(["-v", "v0.2.0"], env=extra_env,
                                         shims={"uname": self._uname_shim(uname_s, uname_m)})
                self.assertEqual(r.returncode, 1)

            # 3. Profile/asset selection: all valid & invalid combinations
            for uname_s, uname_m, prof, extra_env, asset in [
                ("Darwin", "arm64", "default", {}, "klang-v0.2.0-macos-arm64.tar.gz"),
                ("Darwin", "arm64", "core", {}, "klang-v0.2.0-macos-arm64-core.tar.gz"),
                ("Darwin", "x86_64", "default", {"KLANG_ARCH": "x64"}, "klang-v0.2.0-macos-x64.tar.gz"),
                ("Linux", "x86_64", "default", {}, "klang-v0.2.0-linux-x64.tar.gz"),
                ("Linux", "aarch64", "default", {}, "klang-v0.2.0-linux-arm64.tar.gz"),
            ]:
                self._build_release_fixture(fix, asset)
                inst = tpath / f"inst_{uname_s}_{uname_m}_{prof}"
                r = self._run_install_sh(
                    [f"--version=v0.2.0", f"--profile={prof}", f"--dir={inst}", "--no-modify-path"],
                    env=extra_env,
                    shims={
                        "uname": self._uname_shim(uname_s, uname_m),
                        "curl": self._curl_shim(fix),
                    },
                )
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertTrue((inst / "k").is_file())

            # Unsupported profile + invalid profile
            r = self._run_install_sh(["-v", "v0.2.0", "-p", "core"], env={},
                                     shims={"uname": self._uname_shim("Linux", "aarch64")})
            self.assertEqual(r.returncode, 1)
            r = self._run_install_sh(["-v", "v0.2.0", "-p", "bogus"], env={},
                                     shims={"uname": self._uname_shim("Darwin", "arm64")})
            self.assertEqual(r.returncode, 1)

            # 4. Rosetta detection on macOS x86_64 -> arm64 + http:// base-url + pre-existing install dir backup
            self._build_release_fixture(fix, "klang-v0.2.0-macos-arm64.tar.gz")
            inst_rosetta = tpath / "inst_rosetta"
            inst_rosetta.mkdir()
            (inst_rosetta / "old").write_text("old", encoding="utf-8")
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(inst_rosetta), "--base-url", "http://mirror.local/dl", "--no-modify-path"],
                env={},
                shims={
                    "uname": self._uname_shim("Darwin", "x86_64"),
                    "sysctl": "#!/bin/sh\necho 1\n",
                    "curl": self._curl_shim(fix),
                },
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertFalse((inst_rosetta / "old").exists())

            # 5. Resolve version via curl: stable + GITHUB_TOKEN, prerelease fallback, --prerelease, api fail, empty tag
            r = self._run_install_sh(
                ["-d", str(tpath / "inst_api1"), "--base-url=https://mirror.local/dl", "--no-modify-path"],
                env={"GITHUB_TOKEN": "tok123"},
                shims={
                    "uname": self._uname_shim("Darwin", "arm64"),
                    "curl": self._curl_shim(fix, latest_json='{"tag_name":"v0.2.0","draft":false}'),
                },
            )
            self.assertEqual(r.returncode, 0, r.stderr)

            # Prerelease fallback (latest fails -> releases list succeeds)
            r = self._run_install_sh(
                ["-d", str(tpath / "inst_api2"), "--no-modify-path"],
                env={},
                shims={
                    "uname": self._uname_shim("Darwin", "arm64"),
                    "curl": self._curl_shim(fix, latest_json=None, releases_json='[{"tag_name":"v0.2.0","draft":false}]'),
                },
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("No stable release found", r.stdout)

            # --prerelease + awk fallback (no python3, no curl, uses wget with and without GITHUB_TOKEN)
            minbin = self._minimal_bin(tpath / "minbin", exclude={"curl", "python3", "shasum", "openssl"})
            # Use wget + sha256sum shim (no python3, so awk JSON extractor runs!)
            sha_shim = f"#!{sys.executable}\nimport hashlib, sys\nprint(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest(), sys.argv[1])\n"
            r = self._run_install_sh(
                ["--prerelease", "-d", str(tpath / "inst_wget1"), "--no-modify-path"],
                env={"GITHUB_TOKEN": "tok"},
                shims={
                    "uname": self._uname_shim("Darwin", "arm64"),
                    "wget": self._wget_shim(fix, releases_json='[{"tag_name":"v0.0.1","draft":true},{"tag_name":"v0.2.0","draft":false}]'),
                    "sha256sum": sha_shim,
                },
                extra_dir=minbin,
                include_sys_bin=False,
            )
            self.assertEqual(r.returncode, 0, r.stderr)

            # shasum fallback (no sha256sum, so shasum -a 256 runs on Linux too)
            minbin_shasum = self._minimal_bin(tpath / "minbin_shasum", exclude={"curl", "python3", "sha256sum", "openssl"})
            shasum_shim = f"#!{sys.executable}\nimport hashlib, sys\nprint(hashlib.sha256(open(sys.argv[-1],'rb').read()).hexdigest(), sys.argv[-1])\n"
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(tpath / "inst_shasum"), "--no-modify-path"],
                env={},
                shims={
                    "uname": self._uname_shim("Darwin", "arm64"),
                    "wget": self._wget_shim(fix),
                    "shasum": shasum_shim,
                },
                extra_dir=minbin_shasum,
                include_sys_bin=False,
            )
            self.assertEqual(r.returncode, 0, r.stderr)

            # wget without GITHUB_TOKEN + openssl sha256 fallback
            openssl_shim = f"#!{sys.executable}\nimport hashlib, sys\nprint('SHA256(f)=', hashlib.sha256(open(sys.argv[-1],'rb').read()).hexdigest())\n"
            r = self._run_install_sh(
                ["-d", str(tpath / "inst_wget2"), "--no-modify-path"],
                env={},
                shims={
                    "uname": self._uname_shim("Darwin", "arm64"),
                    "wget": self._wget_shim(fix, latest_json='{"tag_name":"v0.2.0","draft":false}'),
                    "openssl": openssl_shim,
                },
                extra_dir=minbin,
                include_sys_bin=False,
            )
            self.assertEqual(r.returncode, 0, r.stderr)

            # Neither curl nor wget error
            r = self._run_install_sh(
                ["-v", "v0.2.0"],
                env={},
                shims={"uname": self._uname_shim("Darwin", "arm64")},
                extra_dir=minbin,
                include_sys_bin=False,
            )
            self.assertEqual(r.returncode, 1)
            self.assertIn("curl or wget", r.stderr)

            # No sha256 tool error
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(tpath / "inst_nosha"), "--no-modify-path"],
                env={},
                shims={"uname": self._uname_shim("Darwin", "arm64"), "wget": self._wget_shim(fix)},
                extra_dir=minbin,
                include_sys_bin=False,
            )
            self.assertEqual(r.returncode, 1)
            self.assertIn("sha256sum, shasum, or openssl", r.stderr)

            # API failure & empty tag failure
            r = self._run_install_sh(
                ["-d", str(tpath / "inst_apifail")],
                env={},
                shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix, latest_json=None, releases_json=None)},
            )
            self.assertEqual(r.returncode, 1)
            r = self._run_install_sh(
                ["-d", str(tpath / "inst_emptytag")],
                env={},
                shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix, latest_json="{}", releases_json="[]")},
            )
            self.assertEqual(r.returncode, 1)

            # 6. Checksum missing, checksum mismatch, archive download fail, missing k, k version fail
            fix_bad = tpath / "fix_bad"
            self._build_release_fixture(fix_bad, "klang-v0.2.0-macos-arm64.tar.gz", missing_sum=True)
            r = self._run_install_sh(["-v", "v0.2.0"], env={}, shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix_bad)})
            self.assertEqual(r.returncode, 1)

            self._build_release_fixture(fix_bad, "klang-v0.2.0-macos-arm64.tar.gz", corrupt_sum=True)
            r = self._run_install_sh(["-v", "v0.2.0"], env={}, shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix_bad)})
            self.assertEqual(r.returncode, 1)

            self._build_release_fixture(fix_bad, "klang-v0.2.0-macos-arm64.tar.gz", include_k=False)
            r = self._run_install_sh(["-v", "v0.2.0"], env={}, shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix_bad)})
            self.assertEqual(r.returncode, 1)

            self._build_release_fixture(fix_bad, "klang-v0.2.0-macos-arm64.tar.gz", include_k=True, k_works=False)
            r = self._run_install_sh(["-v", "v0.2.0"], env={}, shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix_bad)})
            self.assertEqual(r.returncode, 1)

            r = self._run_install_sh(["-v", "v0.2.0"], env={}, shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix, fail_urls=("SHA256SUMS",))})
            self.assertEqual(r.returncode, 1)
            r = self._run_install_sh(["-v", "v0.2.0"], env={}, shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix, fail_urls=(".tar.gz",))})
            self.assertEqual(r.returncode, 1)

            # 7. install_payload rollback when second mv fails
            inst_rb = tpath / "inst_rollback"
            inst_rb.mkdir()
            (inst_rb / "keep.txt").write_text("keep", encoding="utf-8")
            mv_count = tpath / "mv_count"
            mv_shim = textwrap.dedent(f"""\
                #!/bin/sh
                n=0
                [ -f "{mv_count}" ] && n="$(cat "{mv_count}")"
                n=$((n + 1))
                echo "$n" > "{mv_count}"
                if [ "$n" = "2" ]; then exit 1; fi
                exec /bin/mv "$@"
            """)
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(inst_rb), "--no-modify-path"],
                env={},
                shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix), "mv": mv_shim},
            )
            self.assertEqual(r.returncode, 1)
            self.assertTrue((inst_rb / "keep.txt").is_file())

            # 8. configure_path across zsh (idempotent + non-empty), bash (existing .bashrc & .bash_profile,
            #    fresh macOS -> .bash_profile, fresh Linux -> .bashrc), fish, sh (.profile), and already-in-PATH
            home_zsh = tpath / "home_zsh"
            home_zsh.mkdir()
            (home_zsh / ".zshrc").write_text("# existing\n", encoding="utf-8")
            inst_p = tpath / "inst_path"
            for _ in range(2):  # second run hits idempotency guard
                r = self._run_install_sh(
                    ["-v", "v0.2.0", "-d", str(inst_p)],
                    env={"HOME": str(home_zsh), "SHELL": "/bin/zsh"},
                    shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix)},
                )
                self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("# K programming language (klang)", (home_zsh / ".zshrc").read_text(encoding="utf-8"))

            # Already in PATH
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(inst_p)],
                env={"HOME": str(home_zsh), "SHELL": "/bin/zsh"},
                shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix)},
                extra_dir=inst_p,
            )
            self.assertEqual(r.returncode, 0, r.stderr)

            # bash with both .bashrc and .bash_profile
            home_b1 = tpath / "home_b1"
            home_b1.mkdir()
            (home_b1 / ".bashrc").write_text("", encoding="utf-8")
            (home_b1 / ".bash_profile").write_text("", encoding="utf-8")
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(tpath / "inst_b1")],
                env={"HOME": str(home_b1), "SHELL": "/bin/bash"},
                shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix)},
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("PATH", (home_b1 / ".bashrc").read_text(encoding="utf-8"))
            self.assertIn("PATH", (home_b1 / ".bash_profile").read_text(encoding="utf-8"))

            # bash fresh macOS -> .bash_profile
            home_b2 = tpath / "home_b2"
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(tpath / "inst_b2")],
                env={"HOME": str(home_b2), "SHELL": "/bin/bash"},
                shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix)},
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertTrue((home_b2 / ".bash_profile").is_file())

            # bash fresh Linux -> .bashrc
            fix_lin = tpath / "fix_lin"
            self._build_release_fixture(fix_lin, "klang-v0.2.0-linux-x64.tar.gz")
            home_b3 = tpath / "home_b3"
            r = self._run_install_sh(
                ["-v", "v0.2.0", "-d", str(tpath / "inst_b3")],
                env={"HOME": str(home_b3), "SHELL": "/bin/bash"},
                shims={"uname": self._uname_shim("Linux", "x86_64"), "curl": self._curl_shim(fix_lin)},
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertTrue((home_b3 / ".bashrc").is_file())

            # fish & sh
            for sh_path, expected_file in [("/usr/bin/fish", ".config/fish/config.fish"), ("/bin/sh", ".profile")]:
                h = tpath / f"home_{Path(sh_path).name}"
                r = self._run_install_sh(
                    ["-v", "v0.2.0", "-d", str(tpath / f"inst_{Path(sh_path).name}")],
                    env={"HOME": str(h), "SHELL": sh_path},
                    shims={"uname": self._uname_shim("Darwin", "arm64"), "curl": self._curl_shim(fix)},
                )
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertTrue((h / expected_file).is_file())


# ---------------------------------------------------------------------------
# Entrypoint
# ---------------------------------------------------------------------------

def main() -> int:
    # Re-exec with Python 3.12+ if running under an older Python (reproduce_core.py
    # uses hashlib.file_digest / tarfile filter="data" from 3.12, and sys.monitoring
    # gives fast exact line tracing).
    if sys.version_info < (3, 12) and not os.environ.get("K_SCRIPTS_TEST_NO_REEXEC"):
        for candidate in (shutil.which("python3.12"), "/opt/homebrew/bin/python3.12", "/usr/local/bin/python3.12"):
            if candidate and Path(candidate).is_file():
                os.execv(candidate, [candidate, __file__, *sys.argv[1:]])

    ap = argparse.ArgumentParser(description="S8 scripts test suite and line-coverage gate.")
    ap.add_argument("--enforce-min", type=float, default=0.0,
                    help="Fail if overall or per-script line coverage is below this percentage")
    ap.add_argument("--verbose", "-v", action="store_true", help="Print uncovered lines per script")
    ap.add_argument("--json-out", type=Path, help="Write machine-readable JSON coverage summary")
    args = ap.parse_args()

    cov = PythonLineCoverage(PY_SCRIPTS)
    cov.start()
    try:
        for script in PY_SCRIPTS:
            MODS[script.stem] = load_script_module(script, script.stem)

        suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
        runner = unittest.TextTestRunner(verbosity=2 if args.verbose else 1)
        result = runner.run(suite)
    finally:
        cov.stop()

    if not result.wasSuccessful():
        return 1

    # Compute exact line coverage per script
    rows = []
    tot_cov = 0
    tot_exec = 0
    for script in PY_SCRIPTS:
        exec_lines = python_executable_lines(script)
        hit_lines = cov.hits[str(script.resolve())] & exec_lines
        missed = sorted(exec_lines - hit_lines)
        pct = (len(hit_lines) / len(exec_lines) * 100.0) if exec_lines else 100.0
        tot_cov += len(hit_lines)
        tot_exec += len(exec_lines)
        rows.append({
            "file": f"scripts/{script.name}",
            "covered": len(hit_lines),
            "total": len(exec_lines),
            "percent": pct,
            "missed": missed,
        })

    if os.name != "nt" and Path("/bin/bash").is_file():
        sh_exec, sh_spans = shell_executable_lines(SH_SCRIPT)
        sh_hit = set(SH_HITS & sh_exec)
        for s_ln, e_ln in sh_spans:
            if any(ln in SH_HITS for ln in range(s_ln, e_ln + 1)):
                sh_hit.add(s_ln)
        sh_missed = sorted(sh_exec - sh_hit)
        sh_pct = (len(sh_hit) / len(sh_exec) * 100.0) if sh_exec else 100.0
        tot_cov += len(sh_hit)
        tot_exec += len(sh_exec)
        rows.append({
            "file": f"scripts/{SH_SCRIPT.name}",
            "covered": len(sh_hit),
            "total": len(sh_exec),
            "percent": sh_pct,
            "missed": sh_missed,
        })

    overall = (tot_cov / tot_exec * 100.0) if tot_exec else 100.0
    print("\n=== S8:scripts Line Coverage ===")
    print(f"{'Script':32s} {'Lines':>11s}  {'Line %':>7s}")
    print("-" * 54)
    for r in rows:
        print(f"{r['file']:32s} {r['covered']:5d}/{r['total']:<5d}  {r['percent']:6.2f}%")
        if args.verbose and r["missed"]:
            print(f"    missed: {r['missed'][:30]}")
    print("-" * 54)
    print(f"{'TOTAL (S8:scripts)':32s} {tot_cov:5d}/{tot_exec:<5d}  {overall:6.2f}%")

    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps({
            "overall_line_percent": round(overall, 2),
            "covered": tot_cov,
            "total": tot_exec,
            "files": rows,
        }, indent=2) + "\n", encoding="utf-8")

    failed = False
    if args.enforce_min > 0:
        if overall < args.enforce_min:
            print(f"ERROR: S8 overall line coverage {overall:.2f}% < {args.enforce_min:.2f}%", file=sys.stderr)
            failed = True
        for r in rows:
            if r["percent"] < args.enforce_min:
                print(f"ERROR: {r['file']} line coverage {r['percent']:.2f}% < {args.enforce_min:.2f}%",
                      file=sys.stderr)
                failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
