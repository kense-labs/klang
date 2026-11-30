#!/usr/bin/env python3
"""End-to-end test suite for K CLI commands:
  - k init / k new (binary & --lib scaffolding, formatting, doc, test)
  - k test (discovery, sync/async fn test_*, fn main(), --filter, --list, --build, --fail-fast, --json, -v)
  - k doc (text, markdown, json, --symbol, -o, directory scan, errors)
  - k doctor (text & --json, stdlib/tcclib/cc/wasi/k_home diagnostics)
  - k update (--check, local HTTP & file:// mirrors, prerelease fallback, SHA-256 verification,
              corrupt/missing checksum rejection, atomic upgrade & CMake build-dir safety guard)
  - k cache clean [--all] [--json]
  - help, manpage (groff), shell completions (bash/zsh/fish/powershell), typo suggestions
"""

from __future__ import annotations

import hashlib
import http.server
import json
import os
import platform
import shutil
import socketserver
import subprocess
import sys
import tarfile
import tempfile
import textwrap
import threading
import zipfile
from pathlib import Path

K_EXE = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path("build/k").resolve()
IS_WIN = os.name == "nt"


def run_k(args: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
          exe: Path = K_EXE, timeout: int = 120) -> subprocess.CompletedProcess:
    full_env = os.environ.copy()
    if env is not None:
        for k, v in env.items():
            if v is None:
                full_env.pop(k, None)
            else:
                full_env[k] = v
    return subprocess.run(
        [str(exe), *args],
        cwd=str(cwd) if cwd else None,
        env=full_env,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
    )


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def host_platform_asset(version: str, profile: str = "default") -> tuple[str, str]:
    mach = platform.machine().lower()
    if sys.platform == "darwin":
        arch = "arm64" if mach in ("arm64", "aarch64") else "x64"
        plat = f"macos-{arch}"
        if plat == "macos-arm64" and profile == "core":
            return plat, f"klang-{version}-macos-arm64-core.tar.gz"
        return plat, f"klang-{version}-{plat}.tar.gz"
    if sys.platform.startswith("linux"):
        arch = "arm64" if mach in ("arm64", "aarch64") else "x64"
        plat = f"linux-{arch}"
        if arch == "arm64" or profile == "cloud":
            return plat, f"klang-{version}-{plat}-cloud.tar.gz"
        return plat, f"klang-{version}-{plat}.tar.gz"
    return "windows-x64", f"klang-{version}-windows-x64.zip"


def build_mock_release_archive(dest_dir: Path, asset: str, version: str, *,
                               include_k: bool = True, k_works: bool = True,
                               corrupt_sha: bool = False, omit_sha: bool = False) -> Path:
    dest_dir.mkdir(parents=True, exist_ok=True)
    stage = dest_dir / f"stage_{asset}"
    if stage.exists():
        shutil.rmtree(stage)
    payload = stage / "klang-release"
    (payload / "stdlib").mkdir(parents=True)
    (payload / "stdlib" / "std.k").write_text("// mock stdlib\n", encoding="utf-8")
    (payload / "RELEASE_MARKER.txt").write_text(f"version={version}\n", encoding="utf-8")

    if include_k:
        if IS_WIN:
            k_bin = payload / "k.exe"
            # On Windows, copy the real k.exe for valid execution or write an invalid binary for failure.
            if k_works:
                shutil.copy2(K_EXE, k_bin)
            else:
                k_bin.write_bytes(b"not-a-pe")
        else:
            k_bin = payload / "k"
            body = f"#!/bin/sh\necho 'k {version} (runtime deadbeef0000)'\n" if k_works else "#!/bin/sh\nexit 1\n"
            k_bin.write_text(body, encoding="utf-8", newline="\n")
            k_bin.chmod(0o755)

    arc = dest_dir / asset
    if asset.endswith(".zip"):
        with zipfile.ZipFile(arc, "w") as zf:
            for p in sorted(payload.rglob("*")):
                if p.is_file():
                    zf.write(p, f"klang-release/{p.relative_to(payload).as_posix()}")
    else:
        with tarfile.open(arc, "w:gz") as tf:
            tf.add(payload, arcname="klang-release")

    sha = hashlib.sha256(arc.read_bytes()).hexdigest()
    if corrupt_sha:
        sha = "0" * 64
    sums = dest_dir / "SHA256SUMS"
    if omit_sha:
        sums.write_text("# empty checksums\n", encoding="utf-8")
    else:
        sums.write_text(f"# Release checksums\n{sha}  *{asset}\n", encoding="utf-8")
    return arc


def test_help_completions_and_typos(td: Path) -> None:
    new_cmds = ["init", "new", "test", "doc", "doctor", "update"]
    r = run_k(["--help"])
    require(r.returncode == 0, r.stderr)
    for cmd in new_cmds:
        require(f"  {cmd} " in r.stdout, f"--help missing {cmd}")
        rh = run_k([cmd, "--help"])
        require(rh.returncode == 0 and rh.stdout.startswith(f"usage: k {cmd}"),
                f"{cmd} --help failed: {rh.stdout}{rh.stderr}")
        rh2 = run_k(["help", cmd])
        require(rh2.returncode == 0 and rh2.stdout == rh.stdout, f"help {cmd} mismatch")

    # Manpage contains every new command and passes groff -man -ww -z with zero warnings
    rm = run_k(["help", "--man"])
    require(rm.returncode == 0 and rm.stdout.startswith(".TH K 1"), rm.stderr)
    for cmd in new_cmds:
        require(f".SS {cmd}\n" in rm.stdout, f"manpage missing .SS {cmd}")
    if not IS_WIN and shutil.which("groff"):
        man_file = td / "k.1"
        man_file.write_text(rm.stdout, encoding="utf-8")
        gr = subprocess.run(["groff", "-man", "-ww", "-z", str(man_file)], capture_output=True, text=True)
        require(gr.returncode == 0 and not gr.stderr, f"groff warnings:\n{gr.stderr}")

    # Completions include every new command and parse cleanly
    for shell in ("bash", "zsh", "fish", "powershell"):
        rc = run_k(["completion", shell])
        require(rc.returncode == 0, f"completion {shell} failed: {rc.stderr}")
        for cmd in new_cmds:
            require(cmd in rc.stdout, f"completion {shell} missing {cmd}")

    # Typo suggestions
    for bad, expected in [("updte", "update"), ("doctr", "doctor"), ("tset", "test")]:
        rt = run_k([bad], cwd=td)
        require(rt.returncode == 1 and f"did you mean {expected}?" in rt.stderr,
                f"typo {bad} -> {rt.stderr}")


def test_init_and_new(td: Path) -> None:
    # 1. k new binary project + full lifecycle (format --check, run, test, doc)
    app = td / "hello_app"
    r = run_k(["new", str(app)])
    require(r.returncode == 0 and "Created K project 'hello_app'" in r.stdout, r.stdout + r.stderr)
    require((app / "main.k").is_file() and (app / "main_test.k").is_file() and (app / ".gitignore").is_file(),
            "missing scaffold files")

    rf = run_k(["format", "--check", str(app)])
    require(rf.returncode == 0, f"scaffold not formatted:\n{rf.stdout}{rf.stderr}")

    rr = run_k(["run", str(app / "main.k")])
    require(rr.returncode == 0 and "Hello, hello_app!" in rr.stdout, rr.stdout + rr.stderr)

    rt = run_k(["test", str(app)])
    require(rt.returncode == 0 and "1 passed; 0 failed" in rt.stdout, rt.stdout + rt.stderr)

    rd = run_k(["doc", str(app / "main.k")])
    require(rd.returncode == 0 and "fn greet" in rd.stdout and "Returns a greeting" in rd.stdout, rd.stdout + rd.stderr)

    # Refuse overwrite without --force, succeed with --force
    r_dup = run_k(["new", str(app)])
    require(r_dup.returncode == 1 and "already exists" in r_dup.stderr, r_dup.stderr)
    r_force = run_k(["new", str(app), "--force"])
    require(r_force.returncode == 0, r_force.stderr)

    # 2. k new --lib with hyphenated name -> sanitized identifier
    lib_dir = td / "my-math"
    r_lib = run_k(["new", str(lib_dir), "--lib"])
    require(r_lib.returncode == 0 and (lib_dir / "my_math.k").is_file() and (lib_dir / "my_math_test.k").is_file(),
            r_lib.stdout + r_lib.stderr)
    require(run_k(["format", "--check", str(lib_dir)]).returncode == 0, "lib scaffold not formatted")
    rt_lib = run_k(["test", str(lib_dir)])
    require(rt_lib.returncode == 0 and "my_math_test.k::test_add ... ok" in rt_lib.stdout, rt_lib.stdout + rt_lib.stderr)

    # 3. k init in current directory & explicit --name
    init_dir = td / "inited"
    init_dir.mkdir()
    ri = run_k(["init", "--name", "custom_mod", "--lib"], cwd=init_dir)
    require(ri.returncode == 0 and (init_dir / "custom_mod.k").is_file(), ri.stdout + ri.stderr)
    # Refuse overwrite without --force
    ri2 = run_k(["init", "--name", "custom_mod", "--lib"], cwd=init_dir)
    require(ri2.returncode == 1 and "file already exists" in ri2.stderr, ri2.stderr)
    ri3 = run_k(["init", "--name", "custom_mod", "--lib", "--force"], cwd=init_dir)
    require(ri3.returncode == 0, ri3.stderr)

    # 4. Error paths
    require(run_k(["new"]).returncode == 1, "k new without arg should fail")
    require(run_k(["new", str(td / "bad"), "--name", "123invalid"]).returncode == 1, "invalid ident should fail")
    require(run_k(["init", "--bogus"]).returncode == 1, "unknown option should fail")
    require(run_k(["new", "a", "b"], cwd=td).returncode == 1, "extra positional arg should fail")
    blocker = td / "blocker"
    blocker.write_text("x", encoding="utf-8")
    require(run_k(["init", str(blocker / "sub")]).returncode == 1, "uncreatable dir should fail")
    dir_as_file = td / "dir_as_maink"
    (dir_as_file / "main.k").mkdir(parents=True)
    require(run_k(["init", str(dir_as_file), "--force"]).returncode == 1, "writing over dir should fail")


def test_k_test_runner(td: Path) -> None:
    proj = td / "test_proj"
    (proj / ".hidden").mkdir(parents=True)
    (proj / "build").mkdir(parents=True)
    (proj / ".hidden" / "skip_test.k").write_text("fn test_skip() { assert(false); }\n", encoding="utf-8")
    (proj / "build" / "skip_test.k").write_text("fn test_skip() { assert(false); }\n", encoding="utf-8")
    (proj / "helper.k").write_text("namespace helper;\nfn sq(x: i64) -> i64 { x * x }\n", encoding="utf-8")

    # Sync + async test_* functions with relative import
    (proj / "math_test.k").write_text(textwrap.dedent("""\
        import std;
        import .helper;

        async fn compute(v: i64) -> i64 {
            await yield_now();
            helper::sq(v)
        }

        fn test_sync_sq() {
            print("sync-ok");
            assert(helper::sq(6) == 36);
        }

        async fn test_async_sq() {
            let r = await compute(7);
            assert(r == 49);
        }
    """), encoding="utf-8")

    # Namespaced test file
    (proj / "test_ns.k").write_text(textwrap.dedent("""\
        namespace ns_suite;
        fn test_in_ns() {
            assert(10 - 3 == 7);
        }
    """), encoding="utf-8")

    # File with explicit fn main()
    (proj / "main_style_test.k").write_text("fn main() { assert(3 * 3 == 9); }\n", encoding="utf-8")

    # 1. --list & --list --json
    rl = run_k(["test", "--list", str(proj)])
    require(rl.returncode == 0, rl.stderr)
    require("math_test.k::test_sync_sq" in rl.stdout and "math_test.k::test_async_sq" in rl.stdout
            and "test_ns.k::ns_suite::test_in_ns" in rl.stdout
            and "main_style_test.k" in rl.stdout
            and "skip_test.k" not in rl.stdout, rl.stdout)

    rlj = run_k(["test", "--list", "--json", str(proj)])
    require(rlj.returncode == 0, rlj.stderr)
    lj = json.loads(rlj.stdout)
    require(lj["count"] == 4, str(lj))

    # 2. Full run (TinyCC JIT) + -v + zero temp files left in proj
    before_files = sorted(p.relative_to(proj).as_posix() for p in proj.rglob("*"))
    rt = run_k(["test", "-v", "--debug", "-O0", "--offline", str(proj)])
    require(rt.returncode == 0 and "4 passed; 0 failed" in rt.stdout and "sync-ok" in rt.stdout,
            rt.stdout + rt.stderr)
    after_files = sorted(p.relative_to(proj).as_posix() for p in proj.rglob("*"))
    require(before_files == after_files, f"k test left files behind: {set(after_files) - set(before_files)}")

    # 3. --filter + --json
    rf = run_k(["test", "--filter", "async", "--json", str(proj)])
    require(rf.returncode == 0, rf.stderr)
    fj = json.loads(rf.stdout)
    require(fj["ok"] and fj["passed"] == 1 and fj["filtered_out"] == 3, str(fj))

    # 4. --build (native C compiler)
    rb = run_k(["test", "--build", "--filter", "test_sync_sq", str(proj)])
    require(rb.returncode == 0 and "1 passed; 0 failed" in rb.stdout, rb.stdout + rb.stderr)

    # 5. Failure isolation + --fail-fast + syntax-error test file
    bad_dir = td / "bad_tests"
    bad_dir.mkdir()
    (bad_dir / "a_fail_test.k").write_text(textwrap.dedent("""\
        fn test_1_boom() { assert(1 == 2); }
        fn test_2_ok() { assert(1 == 1); }
    """), encoding="utf-8")
    (bad_dir / "b_syntax_test.k").write_text("fn broken( {\n", encoding="utf-8")

    r_all = run_k(["test", str(bad_dir)])
    require(r_all.returncode == 1 and "1 passed; 2 failed; 0 skipped" in r_all.stdout, r_all.stdout + r_all.stderr)

    r_ff = run_k(["test", "--fail-fast", "--json", str(bad_dir)])
    require(r_ff.returncode == 1, r_ff.stdout)
    ffj = json.loads(r_ff.stdout)
    require(not ffj["ok"] and ffj["failed"] == 1 and ffj["skipped"] == 2, str(ffj))

    # 6. --build failure + lexer CompileError + unreadable file + error paths
    r_bf = run_k(["test", "--build", str(bad_dir / "b_syntax_test.k")])
    require(r_bf.returncode == 1 and "0 passed; 1 failed" in r_bf.stdout, r_bf.stdout + r_bf.stderr)
    lex_bad = bad_dir / "c_lex_test.k"
    lex_bad.write_text('fn main() { let s = "unterminated\n', encoding="utf-8")
    r_lex = run_k(["test", str(lex_bad)])
    require(r_lex.returncode == 1 and "0 passed; 1 failed" in r_lex.stdout, r_lex.stdout + r_lex.stderr)
    if not IS_WIN and os.geteuid() != 0:
        unreadable = bad_dir / "d_unreadable_test.k"
        unreadable.write_text("fn test_x() {}\n", encoding="utf-8")
        unreadable.chmod(0)
        try:
            r_unr = run_k(["test", str(unreadable)])
            require(r_unr.returncode == 1, r_unr.stdout + r_unr.stderr)
        finally:
            unreadable.chmod(0o644)
    require(run_k(["test", "--bogus"]).returncode == 1, "unknown option should fail")
    require(run_k(["test", str(td / "no_such_test_dir")]).returncode == 1, "missing path should fail")


def test_k_doc(td: Path) -> None:
    doc_dir = td / "doc_proj"
    doc_dir.mkdir()
    sample = doc_dir / "api.k"
    sample.write_text(textwrap.dedent("""\
        namespace api;

        // Maximum batch size.
        const MAX_ITEMS: i64 = 64;

        // Alias for an item identifier.
        type ItemId = i64;

        // 2D coordinate point.
        struct Point {
            // Horizontal position.
            x: i64,
            // Vertical position.
            y: i64,
        }

        // Tagged result shape.
        enum Shape {
            // Empty unit shape.
            Empty,
            // Circle with radius.
            Circle {
                r: f64,
            },
        }

        // Pure helper adding two integers.
        // Returns the sum of `a` and `b`.
        pure fn add(a: i64, b: i64) -> i64 {
            a + b
        }

        // Async worker function.
        async fn fetch_val(id: ItemId) -> i64 {
            await yield_now();
            id
        }
    """), encoding="utf-8")

    # Text format
    rt = run_k(["doc", str(sample)])
    require(rt.returncode == 0, rt.stderr)
    for needle in ("const api::MAX_ITEMS: i64", "type api::ItemId = i64",
                   "struct api::Point", "field x: i64", "enum api::Shape",
                   "variant Circle { r: f64 }", "pure fn api::add(a: i64, b: i64) -> i64",
                   "async fn api::fetch_val(id: ItemId) -> i64"):
        require(needle in rt.stdout, f"k doc text missing {needle!r}:\n{rt.stdout}")

    # Markdown format to file (-o)
    md_out = td / "api.md"
    rm = run_k(["doc", "--format", "markdown", "-o", str(md_out), str(doc_dir)])
    require(rm.returncode == 0 and md_out.is_file(), rm.stdout + rm.stderr)
    md_txt = md_out.read_text(encoding="utf-8")
    require("## `api::Point`" in md_txt and "```klang\npure fn api::add" in md_txt, md_txt)

    # JSON format + --symbol filter (leaf + namespace prefix)
    rj = run_k(["doc", "--format", "json", "--symbol", "Point", str(sample)])
    require(rj.returncode == 0, rj.stderr)
    dj = json.loads(rj.stdout)
    require(len(dj["files"]) == 1 and len(dj["files"][0]["items"]) == 1
            and dj["files"][0]["items"][0]["name"] == "api::Point"
            and len(dj["files"][0]["items"][0]["members"]) == 2, str(dj))

    rns = run_k(["doc", "--format", "json", "--symbol", "api", str(sample)])
    require(rns.returncode == 0 and len(json.loads(rns.stdout)["files"][0]["items"]) == 6, rns.stdout)

    # Error paths
    require(run_k(["doc", "--symbol", "DoesNotExist", str(sample)]).returncode == 1, "missing symbol")
    require(run_k(["doc", "--format", "xml", str(sample)]).returncode == 1, "bad format")
    require(run_k(["doc", "--bogus"]).returncode == 1, "bad opt")
    require(run_k(["doc", str(td / "missing.k")]).returncode == 1, "missing file")
    empty_dir = td / "empty_doc"
    empty_dir.mkdir()
    require(run_k(["doc", str(empty_dir)]).returncode == 1, "empty dir")
    bad_k = td / "bad_doc.k"
    bad_k.write_text("fn broken( {\n", encoding="utf-8")
    require(run_k(["doc", str(bad_k)]).returncode == 1, "syntax error file")
    lex_doc = td / "lex_doc.k"
    lex_doc.write_text('const S = "unterminated\n', encoding="utf-8")
    require(run_k(["doc", str(lex_doc)]).returncode == 1, "lexer error file")
    if not IS_WIN:
        require(run_k(["doc", "/dev/null"]).returncode == 1, "char device should fail")
        if os.geteuid() != 0:
            unr_doc = td / "unreadable_doc.k"
            unr_doc.write_text("fn f() {}\n", encoding="utf-8")
            unr_doc.chmod(0)
            try:
                require(run_k(["doc", str(unr_doc)]).returncode == 1, "unreadable doc file should fail")
            finally:
                unr_doc.chmod(0o644)
    blocker = td / "doc_blocker"
    blocker.write_text("x", encoding="utf-8")
    require(run_k(["doc", "-o", str(blocker / "out.md"), str(sample)]).returncode == 1, "unwritable -o")


def test_k_doctor(td: Path) -> None:
    r = run_k(["doctor"])
    require(r.returncode == 0 and "Summary:" in r.stdout and "[  ok] compiler" in r.stdout,
            r.stdout + r.stderr)

    rj = run_k(["doctor", "--json"])
    require(rj.returncode == 0, rj.stderr)
    dj = json.loads(rj.stdout)
    require(dj["ok"] is True and dj["failures"] == 0, str(dj))
    names = {c["name"] for c in dj["checks"]}
    require({"compiler", "stdlib", "jit_runtime", "c_compiler", "cmake", "git",
             "builtin_packages", "wasi", "debugger", "k_home"}.issubset(names), str(names))

    # Fake WASI_SDK_PATH with bin/clang -> wasi status becomes ok
    fake_wasi = td / "wasi-sdk"
    (fake_wasi / "bin").mkdir(parents=True)
    wasi_clang = fake_wasi / "bin" / ("clang.exe" if IS_WIN else "clang")
    wasi_clang.write_text("", encoding="utf-8")
    rw = run_k(["doctor", "--json"], env={"WASI_SDK_PATH": str(fake_wasi)})
    require(rw.returncode == 0, rw.stderr)
    w_chk = [c for c in json.loads(rw.stdout)["checks"] if c["name"] == "wasi"][0]
    require(w_chk["status"] == "ok", str(w_chk))

    # Bad --cc triggers failure exit 1
    rbcc = run_k(["doctor", "--cc", str(td / "no_such_cc_xyz"), "--json"])
    require(rbcc.returncode == 1 and json.loads(rbcc.stdout)["ok"] is False, rbcc.stdout + rbcc.stderr)

    # Bad --stdlib and K_TCCLIB trigger stdlib & jit_runtime failures
    rbs = run_k(["doctor", "--stdlib", str(td / "no_such_stdlib"), "--json"],
                env={"K_TCCLIB": str(td / "no_such_tcclib")})
    require(rbs.returncode == 1, rbs.stdout + rbs.stderr)
    bs_checks = {c["name"]: c["status"] for c in json.loads(rbs.stdout)["checks"]}
    require(bs_checks["stdlib"] == "fail" and bs_checks["jit_runtime"] == "fail", str(bs_checks))

    # Malformed K_HOME/config triggers CompileError catch -> c_compiler fail
    bad_cfg_home = td / "bad_cfg_home"
    bad_cfg_home.mkdir()
    (bad_cfg_home / "config").write_text('bad_key = "oops";\n', encoding="utf-8")
    rbc = run_k(["doctor", "--json"], env={"K_HOME": str(bad_cfg_home), "K_CC": None})
    require(rbc.returncode == 1, rbc.stdout + rbc.stderr)
    bc_checks = {c["name"]: c["status"] for c in json.loads(rbc.stdout)["checks"]}
    require(bc_checks["c_compiler"] == "fail", str(bc_checks))

    # Empty PATH (no cc/cmake/git) + missing explicit --lldb-dap -> graceful warnings, exit 0
    if not IS_WIN:
        clean_home = td / "empty_path_home"
        rnp = run_k(["doctor", "--lldb-dap", str(td / "no_such_lldb_dap"), "--json"], env={
            "PATH": str(td / "no_such_bin"),
            "K_HOME": str(clean_home),
            "K_CC": None,
            "K_LLDB_DAP": None,
            "WASI_SDK_PATH": None,
        })
        require(rnp.returncode == 0, rnp.stdout + rnp.stderr)
        np_checks = {c["name"]: c["status"] for c in json.loads(rnp.stdout)["checks"]}
        require(np_checks["c_compiler"] == "warn" and np_checks["cmake"] == "warn"
                and np_checks["git"] == "warn" and np_checks["debugger"] == "warn", str(np_checks))

    # Unwritable K_HOME triggers k_home fail
    blocker = td / "home_blocker"
    blocker.write_text("x", encoding="utf-8")
    rbh = run_k(["doctor", "--json"], env={"K_HOME": str(blocker / "sub")})
    require(rbh.returncode == 1, rbh.stdout + rbh.stderr)

    # Unknown option
    require(run_k(["doctor", "--bogus"]).returncode == 1, "unknown option")


def test_k_update_e2e(td: Path) -> None:
    # Determine current compiler version string
    cur_ver_out = run_k(["version"]).stdout.strip()
    cur_ver = cur_ver_out.split()[1]

    # Build real release fixtures for local HTTP server & file:// mirror
    new_ver = "v9.9.9"
    pre_ver = "v9.9.9-rc.1"
    plat, asset_new = host_platform_asset(new_ver, "default")
    _, asset_pre = host_platform_asset(pre_ver, "default")

    http_root = td / "http_mirror"
    build_mock_release_archive(http_root / "dl", asset_new, new_ver)
    build_mock_release_archive(http_root / "dl_pre", asset_pre, pre_ver)
    build_mock_release_archive(http_root / "dl_badsha", asset_new, new_ver, corrupt_sha=True)
    build_mock_release_archive(http_root / "dl_nosha", asset_new, new_ver, omit_sha=True)
    build_mock_release_archive(http_root / "dl_nok", asset_new, new_ver, include_k=False)
    build_mock_release_archive(http_root / "dl_brokenk", asset_new, new_ver, include_k=True, k_works=False)
    # Archive whose SHA-256 matches SHA256SUMS, but whose bytes are not a valid archive
    badarc_dir = http_root / "dl_badarc"
    badarc_dir.mkdir(parents=True, exist_ok=True)
    badarc_bytes = b"definitely-not-a-tar-or-zip-archive"
    (badarc_dir / asset_new).write_bytes(badarc_bytes)
    (badarc_dir / "SHA256SUMS").write_text(
        f"{hashlib.sha256(badarc_bytes).hexdigest()}  {asset_new}\n", encoding="utf-8"
    )
    # Mirror with archive present but SHA256SUMS missing (404)
    nosums_dir = http_root / "dl_missing_sums"
    build_mock_release_archive(nosums_dir, asset_new, new_ver)
    (nosums_dir / "SHA256SUMS").unlink()

    # Start local HTTP server serving GitHub-like Releases API + download endpoints
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt, *a):
            pass

        def do_GET(self):
            if self.path == "/api/releases/latest":
                body = json.dumps({"tag_name": new_ver, "draft": False}).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(body)
                return
            if self.path == "/api_pre/releases/latest":
                self.send_response(404)
                self.end_headers()
                return
            if self.path.startswith("/api_pre/releases"):
                body = json.dumps([
                    {"tag_name": "v9.9.8-draft", "draft": True},
                    {"tag_name": pre_ver, "draft": False},
                ]).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(body)
                return
            if self.path.startswith("/api_empty/releases"):
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"[]")
                return
            if self.path.startswith("/api_badjson/releases"):
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"{not valid json")
                return
            rel = self.path.lstrip("/")
            f = http_root / rel
            if f.is_file():
                data = f.read_bytes()
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            self.send_response(404)
            self.end_headers()

    class ReuseServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
        allow_reuse_address = True
        daemon_threads = True

    srv = ReuseServer(("127.0.0.1", 0), Handler)
    port = srv.server_address[1]
    thread = threading.Thread(target=srv.serve_forever, daemon=True)
    thread.start()
    try:
        base_http = f"http://127.0.0.1:{port}"

        # 1. --check against local HTTP API (JSON & text, plus GITHUB_TOKEN & KLANG_ARCH)
        rc = run_k(["update", "--check", "--api-url", f"{base_http}/api", "--json"],
                   env={"GITHUB_TOKEN": "test_token_123"})
        require(rc.returncode == 0, rc.stdout + rc.stderr)
        cj = json.loads(rc.stdout)
        require(cj["target_version"] == new_ver and cj["up_to_date"] is False
                and cj["updated"] is False and cj["platform"] == plat, str(cj))

        rc_arch = run_k(["update", "--check", "--version", new_ver, "--json"],
                        env={"KLANG_ARCH": "x64"})
        require(rc_arch.returncode == 0 and json.loads(rc_arch.stdout)["platform"].endswith("-x64"),
                rc_arch.stdout + rc_arch.stderr)

        rc_txt = run_k(["update", "--check", "--api-url", f"{base_http}/api"])
        require(rc_txt.returncode == 0 and f"Update available: {cur_ver} -> {new_ver}" in rc_txt.stdout,
                rc_txt.stdout + rc_txt.stderr)

        # 2. Already up-to-date short-circuit
        ru_same = run_k(["update", "--version", cur_ver])
        require(ru_same.returncode == 0 and "already up to date" in ru_same.stdout, ru_same.stdout + ru_same.stderr)

        # 3. Full E2E HTTP self-update into a fresh directory + verify upgraded binary runs!
        inst1 = td / "install_http"
        ru = run_k(["update", "--api-url", f"{base_http}/api", "--base-url", f"{base_http}/dl",
                    "--dir", str(inst1), "--json"])
        require(ru.returncode == 0, ru.stdout + ru.stderr)
        uj = json.loads(ru.stdout)
        require(uj["updated"] is True and uj["target_version"] == new_ver, str(uj))
        require((inst1 / "RELEASE_MARKER.txt").read_text(encoding="utf-8").strip() == f"version={new_ver}",
                "marker mismatch")
        if not IS_WIN:
            rv = subprocess.run([str(inst1 / "k"), "version"], capture_output=True, text=True)
            require(rv.returncode == 0 and new_ver in rv.stdout, rv.stdout + rv.stderr)

        # 4. Full E2E atomic upgrade replacing an EXISTING installation + prerelease fallback
        (inst1 / "STALE_OLD_FILE.txt").write_text("old", encoding="utf-8")
        ru_pre = run_k(["update", "--api-url", f"{base_http}/api_pre", "--base-url", f"{base_http}/dl_pre",
                        "--dir", str(inst1)])
        require(ru_pre.returncode == 0 and "No stable release found" in ru_pre.stdout
                and "Updated k:" in ru_pre.stdout, ru_pre.stdout + ru_pre.stderr)
        require(not (inst1 / "STALE_OLD_FILE.txt").exists(), "old install was not atomically replaced")
        require((inst1 / "RELEASE_MARKER.txt").read_text(encoding="utf-8").strip() == f"version={pre_ver}",
                "prerelease marker mismatch")

        # 5. Offline file:// mirror update + --force even when version matches current
        file_url = (http_root / "dl").resolve().as_uri()
        inst_file = td / "install_file"
        ru_f = run_k(["update", "--version", new_ver, "--base-url", file_url,
                      "--dir", str(inst_file), "--force"])
        require(ru_f.returncode == 0 and "Verified SHA-256 checksum" in ru_f.stdout, ru_f.stdout + ru_f.stderr)
        require((inst_file / "RELEASE_MARKER.txt").is_file(), "file:// mirror install missing")

        # 6. Security & error paths
        # Corrupt SHA-256
        r_bad = run_k(["update", "--version", new_ver, "--base-url", f"{base_http}/dl_badsha",
                       "--dir", str(td / "inst_bad1")])
        require(r_bad.returncode == 1 and "SHA-256 verification failed" in r_bad.stderr, r_bad.stderr)
        require(not (td / "inst_bad1").exists(), "corrupt install should not create dir")

        # Missing entry in SHA256SUMS
        r_nosha = run_k(["update", "--version", new_ver, "--base-url", f"{base_http}/dl_nosha",
                         "--dir", str(td / "inst_bad2")])
        require(r_nosha.returncode == 1 and "no checksum entry" in r_nosha.stderr, r_nosha.stderr)

        # Archive missing k executable
        r_nok = run_k(["update", "--version", new_ver, "--base-url", f"{base_http}/dl_nok",
                       "--dir", str(td / "inst_bad3")])
        require(r_nok.returncode == 1 and "did not contain a 'k' executable" in r_nok.stderr, r_nok.stderr)

        # Extracted k fails `k version`
        r_brk = run_k(["update", "--version", new_ver, "--base-url", f"{base_http}/dl_brokenk",
                       "--dir", str(td / "inst_bad4")])
        require(r_brk.returncode == 1 and "version' failed after extraction" in r_brk.stderr, r_brk.stderr)

        # 404 download failure & empty releases list
        r_404 = run_k(["update", "--version", new_ver, "--base-url", f"{base_http}/missing_dl",
                       "--dir", str(td / "inst_bad5")])
        require(r_404.returncode == 1 and "download failed" in r_404.stderr, r_404.stderr)

        r_emp = run_k(["update", "--api-url", f"{base_http}/api_empty"])
        require(r_emp.returncode == 1 and "could not determine latest release tag" in r_emp.stderr, r_emp.stderr)

        r_badj = run_k(["update", "--api-url", f"{base_http}/api_badjson"])
        require(r_badj.returncode == 1 and "could not determine latest release tag" in r_badj.stderr, r_badj.stderr)

        # Corrupt archive that passes SHA-256 -> fails extraction cleanly
        r_ba = run_k(["update", "--version", new_ver, "--base-url", f"{base_http}/dl_badarc",
                      "--dir", str(td / "inst_badarc")])
        require(r_ba.returncode == 1 and "failed to extract" in r_ba.stderr, r_ba.stderr)

        # Missing SHA256SUMS file (404)
        r_ms = run_k(["update", "--version", new_ver, "--base-url", f"{base_http}/dl_missing_sums",
                      "--dir", str(td / "inst_ms")])
        require(r_ms.returncode == 1 and "download failed" in r_ms.stderr, r_ms.stderr)

        # Missing file:// mirror file
        r_fm = run_k(["update", "--version", new_ver,
                      "--base-url", (td / "no_such_file_mirror").resolve().as_uri(),
                      "--dir", str(td / "inst_fm")])
        require(r_fm.returncode == 1 and "cannot copy" in r_fm.stderr, r_fm.stderr)

        # AtomicSwapInstallDir failure from RunUpdate (dest parent is a regular file)
        upd_blocker = td / "upd_blocker"
        upd_blocker.write_text("x", encoding="utf-8")
        r_swap_fail = run_k(["update", "--version", new_ver, "--base-url", file_url,
                             "--dir", str(upd_blocker / "current")])
        require(r_swap_fail.returncode == 1 and "cannot create parent directory" in r_swap_fail.stderr,
                r_swap_fail.stderr)

        # Unreachable https:// API exercises TLS flags & API failure message
        r_https = run_k(["update", "--check", "--api-url", "https://127.0.0.1:1"])
        require(r_https.returncode == 1 and "failed to query releases" in r_https.stderr, r_https.stderr)

        # Unavailable profile for host platform, invalid profile, invalid KLANG_ARCH, unknown option
        bad_plat_prof = "cloud" if (sys.platform == "darwin" or IS_WIN) else "core"
        r_unpub = run_k(["update", "--version", new_ver, "--profile", bad_plat_prof])
        require(r_unpub.returncode == 1 and "is not published for" in r_unpub.stderr, r_unpub.stderr)
        require(run_k(["update", "--version", new_ver, "--profile", "bogus"]).returncode == 1, "bad profile")
        require(run_k(["update", "--version", new_ver], env={"KLANG_ARCH": "mips"}).returncode == 1, "bad arch")
        require(run_k(["update", "--bogus"]).returncode == 1, "unknown option")

        # POSIX tool-fallback coverage: missing curl/wget, missing tar, and wget shim fallback
        if not IS_WIN:
            empty_bin = td / "empty_bin"
            empty_bin.mkdir()
            r_nodl = run_k(["update", "--check", "--api-url", f"{base_http}/api"],
                           env={"PATH": str(empty_bin)})
            require(r_nodl.returncode == 1 and "curl or wget is required" in r_nodl.stderr, r_nodl.stderr)

            r_notar = run_k(["update", "--version", new_ver, "--base-url", file_url,
                             "--dir", str(td / "inst_notar")],
                            env={"PATH": str(empty_bin)})
            require(r_notar.returncode == 1 and "tar is required" in r_notar.stderr, r_notar.stderr)

            real_curl = shutil.which("curl")
            if real_curl:
                wget_bin = td / "wget_only_bin"
                wget_bin.mkdir()
                wget_shim = wget_bin / "wget"
                wget_shim.write_text(
                    "#!/bin/sh\n"
                    "out=''\nurl=''\n"
                    "while [ $# -gt 0 ]; do\n"
                    "  case \"$1\" in\n"
                    "    -O) out=\"$2\"; shift 2 ;;\n"
                    "    -*) shift ;;\n"
                    "    *) url=\"$1\"; shift ;;\n"
                    "  esac\n"
                    "done\n"
                    f"exec \"{real_curl}\" -fLsS -o \"$out\" \"$url\"\n",
                    encoding="utf-8",
                    newline="\n",
                )
                wget_shim.chmod(0o755)
                r_wg_ok = run_k(["update", "--check", "--api-url", f"{base_http}/api", "--json"],
                                env={"PATH": str(wget_bin), "GITHUB_TOKEN": "tok_wget"})
                require(r_wg_ok.returncode == 0 and json.loads(r_wg_ok.stdout)["target_version"] == new_ver,
                        r_wg_ok.stdout + r_wg_ok.stderr)
                r_wg_fail = run_k(["update", "--check", "--api-url", f"{base_http}/missing_api"],
                                  env={"PATH": str(wget_bin)})
                require(r_wg_fail.returncode == 1 and "download failed" in r_wg_fail.stderr,
                        r_wg_fail.stderr)

        # Refusal to overwrite CMake build directory when --dir is omitted
        fake_cmake = td / "fake_build"
        (fake_cmake / "stdlib").mkdir(parents=True)
        (fake_cmake / "stdlib" / "std.k").write_text("", encoding="utf-8")
        (fake_cmake / "CMakeCache.txt").write_text("# cmake\n", encoding="utf-8")
        copied_k = fake_cmake / K_EXE.name
        shutil.copy2(K_EXE, copied_k)
        r_cm = run_k(["update", "--version", new_ver], exe=copied_k, env={"KLANG_INSTALL_DIR": None})
        require(r_cm.returncode == 1 and "refusing to overwrite CMake build directory" in r_cm.stderr,
                r_cm.stdout + r_cm.stderr)
    finally:
        srv.shutdown()
        srv.server_close()


def test_k_cache_clean(td: Path) -> None:
    khome = td / "khome_clean"
    managed = khome / "build" / "runtime" / ("v1-" + "a" * 64)
    managed.mkdir(parents=True)
    (managed / "k_runtime.o").write_bytes(b"X" * 2048)
    extra = khome / "build" / "scratch"
    extra.mkdir(parents=True)
    (extra / "temp.c").write_bytes(b"Y" * 1024)

    # k cache clean (reclaims managed artifacts)
    r1 = run_k(["cache", "clean", "--json"], env={"K_HOME": str(khome)})
    require(r1.returncode == 0, r1.stdout + r1.stderr)
    j1 = json.loads(r1.stdout)
    require(j1["budget_met"] is True and j1["reclaimed_bytes"] >= 2048, str(j1))

    # k cache clean --all (text + JSON)
    r2 = run_k(["cache", "clean", "--all", "--json"], env={"K_HOME": str(khome)})
    require(r2.returncode == 0, r2.stdout + r2.stderr)
    j2 = json.loads(r2.stdout)
    require(j2["all"] is True and j2["reclaimed_bytes"] >= 1024 and j2["remaining_bytes"] == 0, str(j2))

    # Text mode on empty build dir
    r3 = run_k(["cache", "clean", "--all"], env={"K_HOME": str(khome)})
    require(r3.returncode == 0 and "reclaimed 0 bytes" in r3.stdout, r3.stdout + r3.stderr)

    # Invalid cache action
    require(run_k(["cache", "bogus"]).returncode == 1, "bad cache action")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="k-cli-e2e-") as raw_td:
        td = Path(raw_td)
        test_help_completions_and_typos(td)
        test_init_and_new(td)
        test_k_test_runner(td)
        test_k_doc(td)
        test_k_doctor(td)
        test_k_update_e2e(td)
        test_k_cache_clean(td)
    print("cli_commands_test ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
