"""Exercise the optional Cordis source host across its native ABI and the K CLI."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


def check(driver, compiler, library, wrong_library, cordis_cli=None):
    resolve_cmd = [cordis_cli, "resolve"] if cordis_cli else [compiler, "cordis", "resolve"]
    with TemporaryDirectory(prefix="k-cordis-source-") as temp:
        root = Path(temp).resolve()
        manifest, lock, log = (root / name for name in ("providers.json", "cordis.lock", "provider.log"))
        source, helper, rules = (root / name for name in ("program.ext", "helper.src", "rules"))
        source.write_text('show\ntwice(21)\n', encoding="utf-8", newline="\n")
        helper.write_text('fn twice(v: i64) -> i64 { v * 2 }\n', encoding="utf-8", newline="\n")
        rules.write_bytes(b"normal")
        transform, wrong = [Path(shutil.copyfile(file, root / Path(file).name))
                            for file in (library, wrong_library)]
        config = {"version": 2, "selections": {"source-transform": "fixture"}, "providers": {
            "fixture": {"service": "source-transform", "version": 1,
                        "library": transform.name, "inputs": {"rules": rules.name}},
            "wrong": {"service": "source-transform", "version": 1, "library": wrong.name},
        }}
        inherited_home = root / "user-cache"
        env = {**os.environ, "K_CORDIS_SOURCE_TEST_LOG": str(log)}
        env.pop("K_CORDIS_SOURCE_TEST_CHANGE", None)
        env.pop("K_HOME", None)

        def reselect(provider="fixture"):
            config["selections"]["source-transform"] = provider
            manifest.write_text(json.dumps(config), encoding="utf-8")
            data = subprocess.check_output([*resolve_cmd, "source-transform",
                                            "--manifest", manifest], cwd=root, timeout=30)
            lock.write_bytes(data)
            return json.loads(data)

        def invoke(verb, *args, env_extra=None):
            run = subprocess.run([driver, verb, "--compiler", compiler, "--manifest", manifest, "--lock", lock,
                                  "--root", root, "--input", "helper.src", "program.ext", *args],
                                 cwd=root, env={**env, **(env_extra or {})}, capture_output=True, timeout=120)
            return run, json.loads(run.stdout)

        def events():
            return log.read_text().splitlines() if log.exists() else []

        def fail_graph(verb, code, *args, env_extra=None):
            run, result = invoke(verb, *args, env_extra=env_extra)
            assert run.returncode and result[0]["cordis"]["code"] == code, (run, result)
            return result[0]

        original_graph = reselect()
        assert not events()
        verify, diagnostics = invoke("check")
        assert verify.returncode == 0 and diagnostics == [], (verify, diagnostics)
        assert events() == ["start", "transform", "stop"], events()

        output = root / "release"
        build, diagnostics = invoke("build", "-o", output)
        assert build.returncode == 0 and diagnostics == [], (build, diagnostics)
        program = output / ("program.exe" if os.name == "nt" else "program")
        last_line = build.stderr.splitlines()[-1]
        assert last_line.startswith(b"built ") and Path(os.fsdecode(last_line[6:])).samefile(program), build
        assert subprocess.check_output([program], timeout=20).replace(b"\r\n", b"\n") == b"42\n"
        receipt = json.loads((output / "source-build.json").read_text())
        assert receipt["cordis"] == original_graph and receipt["entry"] == "main.k", receipt
        assert receipt["program_sha256"] == sha256(program.read_bytes()).hexdigest()
        assert receipt["inputs"][source.name] == sha256(source.read_bytes()).hexdigest()
        assert receipt["modules"]["main.k"] == sha256((output / "source/main.k").read_bytes()).hexdigest()
        asset = output / "assets/guest/data.bin"
        assert asset.read_bytes() == b"\x00\x02\xff"
        assert receipt["artifacts"]["guest/data.bin"] == sha256(asset.read_bytes()).hexdigest()
        assert receipt["spans"][1]["source"] == source.name
        assert not inherited_home.exists() and not (output / "cache").exists()
        shared, diagnostics = invoke("build", "-o", root / "shared-home-bundle",
                                     env_extra={"K_HOME": inherited_home.name})
        assert shared.returncode == 0 and diagnostics == [] and (inherited_home / "build").is_dir(), shared
        overlap = root / "overlap"
        failed, diagnostics = invoke("build", "-o", overlap, env_extra={"K_HOME": str(overlap / "cache")})
        assert failed.returncode and "outside the output bundle" in diagnostics[0]["message"], failed
        assert not overlap.exists()

        before = program.read_bytes()
        duplicate, diagnostics = invoke("build", "-o", output)
        assert duplicate.returncode and "output already exists" in diagnostics[0]["message"], duplicate
        assert program.read_bytes() == before
        contest = root / "concurrent"
        with ThreadPoolExecutor(max_workers=2) as threads:
            pair = [threads.submit(invoke, "build", "-o", contest) for _ in range(2)]
            assert sorted(call.result()[0].returncode for call in pair) == [0, 1]
        assert subprocess.check_output([contest / program.name], timeout=20).replace(b"\r\n", b"\n") == b"42\n"

        source.write_text('show\n"你好" + unknown_value\n', encoding="utf-8", newline="\n")
        invalid = root / "no-invalid-bundle"
        failed, diagnostics = invoke("build", "-o", invalid)
        assert failed.returncode and not invalid.exists(), failed
        issue = next(d for d in diagnostics if "unknown_value" in d["message"])
        expected_col = len('"你好" + '.encode("utf-8")) + 1
        assert (Path(issue["file"]), issue["line"], issue["col"]) == (source, 2, expected_col), issue

        source.write_text('show\ntwice(21)\n', encoding="utf-8", newline="\n")
        helper.write_bytes(b'fn twice(v: i64) -> i64 { bad_helper }\n')
        failed, diagnostics = invoke("check")
        assert failed.returncode and any(Path(d.get("file", "")) == helper and "bad_helper" in d["message"]
                                         for d in diagnostics), (failed, diagnostics)
        helper.write_bytes(b'fn twice(v: i64) -> i64 { v * 2 }\n')

        for bad, detail in [
            (b"escape", "invalid relative"),
            (b"bad-map", "source span"),
            (b"dup-mod", "duplicate output path"),
            (b"non-k", "must be a K module"),
            (b"no-entry", "did not emit the entry module"),
            (b"overlap", "overlapping source spans"),
            (b"null-emit", "expected one result"),
            (b"null-mods", "missing output files"),
            (b"null-spans", "missing source spans"),
            (b"bad-slice", "invalid source transform byte slice"),
            (b"bad-entry", "invalid relative"),
            (b"fail-status", "failed with status 7"),
        ]:
            rules.write_bytes(bad)
            last = len(events())
            fail_graph("check", "stale_lock")
            assert len(events()) == last
            reselect()
            issue = fail_graph("build", "source_transform_failed", "-o", invalid)
            assert detail in issue["message"] and not invalid.exists(), issue
            assert not (root / "escape.bin").exists()

        rules.write_bytes(b"diag-end")
        reselect()
        r_de, d_de = invoke("check", env_extra={"K_CORDIS_SOURCE_TEST_DIAG_END": "1"})
        assert r_de.returncode != 0 and d_de[0].get("endLine") == 1 and d_de[0].get("endCol") == 4, (r_de, d_de)

        rules.write_bytes(b"normal")
        reselect()
        fail_graph("build", "changed_input", "-o", invalid,
                   env_extra={"K_CORDIS_SOURCE_TEST_CHANGE": str(rules)})
        assert not invalid.exists()
        # Restore rules after previous change test, then mutate entry source during transform (L469)
        rules.write_bytes(b"normal")
        reselect()
        orig_src = source.read_bytes()
        r_chg, d_chg = invoke("check", env_extra={"K_CORDIS_SOURCE_TEST_CHANGE": str(source)})
        assert r_chg.returncode != 0 and "changed after capture" in d_chg[0]["message"], (r_chg, d_chg)
        source.write_bytes(orig_src)
        # Multi-provider source-transform graph -> unsupported_service (L246-247)
        multi_cfg = {
            "version": 2,
            "selections": {"source-transform": "fixture"},
            "providers": {
                "fixture": {"service": "source-transform", "version": 1, "library": transform.name,
                            "requires": {"helper-svc": {"minVersion": 1, "maxVersion": 1}}},
                "h": {"service": "helper-svc", "version": 1, "library": wrong.name},
            },
        }
        multi_man = root / "multi.json"
        multi_lock = root / "multi.lock"
        multi_man.write_text(json.dumps(multi_cfg), encoding="utf-8")
        multi_lock.write_bytes(subprocess.check_output([*resolve_cmd, "source-transform", "--manifest", multi_man],
                                                       cwd=root, timeout=30))
        r_mul = subprocess.run([driver, "check", "--compiler", compiler, "--manifest", multi_man, "--lock", multi_lock,
                                "--root", root, "--input", "helper.src", source.name],
                               cwd=root, env=env, capture_output=True, text=True, timeout=15)
        assert r_mul.returncode != 0 and "unsupported_service" in r_mul.stdout, r_mul
        reselect("wrong")
        fail_graph("check", "incompatible_abi")

        # Additional CLI & driver edge cases (help, bad flags, missing/dup/outside inputs, compiler errors, Remap/WriteJson)
        rh = subprocess.run([driver, "--help"], capture_output=True, text=True, timeout=15)
        assert rh.returncode == 0 and "usage:" in rh.stdout, rh
        for bad_cli in (["--bogus-flag"], ["check", "--input"], ["check", "--root", ".", "--root", "."],
                        ["check", "--manifest", str(manifest), "--lock", str(lock), source.name, "extra.ext"],
                        ["check", "--manifest", str(manifest), "--lock", str(lock), "-o", "x", source.name],
                        ["build", "--manifest", str(manifest), "--lock", str(lock), source.name]):
            rb = subprocess.run([driver, *bad_cli], capture_output=True, text=True, timeout=15)
            assert rb.returncode != 0, (bad_cli, rb)
        r_no_comp = subprocess.run([driver, "check", "--compiler", str(root / "no_such_k"),
                                    "--manifest", manifest, "--lock", lock, "--root", root, source.name],
                                   cwd=root, env=env, capture_output=True, text=True, timeout=15)
        assert r_no_comp.returncode != 0 and "cannot find the K compiler" in r_no_comp.stdout, r_no_comp
        r_bad_root = subprocess.run([driver, "check", "--compiler", compiler, "--manifest", manifest,
                                     "--lock", lock, "--root", str(root / "no_such_root"), source.name],
                                    cwd=root, env=env, capture_output=True, text=True, timeout=15)
        assert r_bad_root.returncode != 0, r_bad_root
        rmiss = subprocess.run([driver, "check", "--compiler", compiler, "--manifest", manifest, "--lock", lock,
                                "--root", root, "no_such_input.ext"],
                               cwd=root, env=env, capture_output=True, text=True, timeout=15)
        assert rmiss.returncode != 0, rmiss
        sub_dir = root / "adir"
        sub_dir.mkdir()
        rdir = subprocess.run([driver, "check", "--compiler", compiler, "--manifest", manifest, "--lock", lock,
                               "--root", root, "adir"],
                              cwd=root, env=env, capture_output=True, text=True, timeout=15)
        assert rdir.returncode != 0 and "cannot read input" in rdir.stdout, rdir
        reselect("fixture")
        rdup = subprocess.run([driver, "check", "--compiler", compiler, "--manifest", manifest, "--lock", lock,
                               "--root", root, "--input", "helper.src", "--input", "helper.src", source.name],
                              cwd=root, env=env, capture_output=True, text=True, timeout=15)
        assert rdup.returncode != 0 and "duplicate source input" in rdup.stdout, rdup
        rbad_nm = subprocess.run([driver, "check", "--compiler", compiler, "--manifest", manifest, "--lock", lock,
                                  "--root", root, "--input", "../bad.src", source.name],
                                 cwd=root, env=env, capture_output=True, text=True, timeout=15)
        assert rbad_nm.returncode != 0 and "invalid relative" in rbad_nm.stdout, rbad_nm
        if os.name == "posix":
            outside = root.parent / f"outside_{os.getpid()}.src"
            outside.write_text("x", encoding="utf-8")
            link_out = root / "outlink.src"
            link_out.symlink_to(outside)
            try:
                rout = subprocess.run([driver, "check", "--compiler", compiler, "--manifest", manifest, "--lock", lock,
                                       "--root", root, "--input", "outlink.src", source.name],
                                      cwd=root, env=env, capture_output=True, text=True, timeout=15)
                assert rout.returncode != 0 and "outside the project" in rout.stdout, rout
            finally:
                link_out.unlink(missing_ok=True)
                outside.unlink(missing_ok=True)
        if os.name == "posix" and os.geteuid() != 0:
            unreadable_k = root / "unreadable_k"
            unreadable_k.write_bytes(b"#!/bin/sh\nexit 0\n")
            unreadable_k.chmod(0o111)
            try:
                # check runs compiler directly -> status 126 with no diagnostics
                rcomp_c = subprocess.run([driver, "check", "--compiler", str(unreadable_k), "--manifest", manifest,
                                          "--lock", lock, "--root", root, "--input", "helper.src", source.name],
                                         cwd=root, env=env, capture_output=True, text=True, timeout=15)
                assert rcomp_c.returncode != 0 and "returned no diagnostics" in rcomp_c.stdout, rcomp_c
                # build hashes compiler -> cannot read the K compiler
                rcomp_b = subprocess.run([driver, "build", "--compiler", str(unreadable_k), "--manifest", manifest,
                                          "--lock", lock, "--root", root, "-o", str(root / "unr_out"),
                                          "--input", "helper.src", source.name],
                                         cwd=root, env=env, capture_output=True, text=True, timeout=15)
                assert rcomp_b.returncode != 0 and "cannot read the K compiler" in rcomp_b.stdout, rcomp_b
            finally:
                unreadable_k.chmod(0o600)
            # Fake compiler stubs exercising non-array JSON, missing native program, WriteJson float/bool/null, and Remap edge cases
            fake_k = root / "fake_k.sh"
            fake_k.write_text("#!/bin/sh\necho '{}'\nexit 1\n", encoding="utf-8")
            fake_k.chmod(0o755)
            rf1 = subprocess.run([driver, "check", "--compiler", str(fake_k), "--manifest", manifest, "--lock", lock,
                                  "--root", root, "--input", "helper.src", source.name],
                                 cwd=root, env=env, capture_output=True, text=True, timeout=15)
            assert rf1.returncode != 0 and "expected a JSON diagnostic array" in rf1.stdout, rf1
            fake_k.write_text("#!/bin/sh\necho '[]'\nexit 0\n", encoding="utf-8")
            rf2 = subprocess.run([driver, "build", "--compiler", str(fake_k), "--manifest", manifest, "--lock", lock,
                                  "--root", root, "-o", str(root / "no_prog") + "/", "--input", "helper.src", source.name],
                                 cwd=root, env=env, capture_output=True, text=True, timeout=15)
            assert rf2.returncode != 0 and "did not produce a native program" in rf2.stdout, rf2
            fake_k.write_text(
                "#!/bin/sh\n"
                'mf="main.k"\n'
                'for a in "$@"; do case "$a" in *main.k) mf="$a";; esac; done\n'
                'rp="$(pwd -P)"\n'
                'rp2="${rp#/private}"\n'
                'printf \'[42,{"file":"","msg":"nofile"},{"file":"other.k","line":1,"col":1},'
                '{"file":"%s","line":1,"col":1},{"file":"%s/main.k","line":1.0,"col":1.0},{"file":"%s","line":1,"col":1},'
                '{"file":"%s/main.k","line":1.0,"col":1.0},{"file":"%s","line":1,"col":1},'
                '{"file":"main.k","line":99,"col":1,"num":1.5,"num2":2.0,"ok":true,"empty":null,'
                '"nested":[1,2],"obj":{"a":1,"b":2},'
                '"related":[{"file":"main.k","line":1,"col":999},{"file":"main.k"}]}]\\n\' "$mf" "$rp" "$rp" "$rp2" "$rp2"\n'
                "exit 1\n",
                encoding="utf-8",
            )
            rf3 = subprocess.run([driver, "check", "--compiler", str(fake_k), "--manifest", manifest, "--lock", lock,
                                  "--root", root, "--input", "helper.src", source.name],
                                 cwd=root, env=env, capture_output=True, text=True, timeout=15)
            assert rf3.returncode != 0 and "1.5" in rf3.stdout and "true" in rf3.stdout and "null" in rf3.stdout, rf3
            # PATH lookup for bare compiler name (exercises find_in_path) + missing compiler
            path_env = dict(env, PATH=f"{root}{os.pathsep}{env.get('PATH', '')}")
            rf_path = subprocess.run([driver, "check", "--compiler", fake_k.name, "--manifest", manifest, "--lock", lock,
                                      "--root", root, "--input", "helper.src", source.name],
                                     cwd=root, env=path_env, capture_output=True, text=True, timeout=15)
            assert rf_path.returncode != 0 and "nested" in rf_path.stdout, rf_path
            rf_miss = subprocess.run([driver, "check", "--compiler", "k_no_such_compiler_999", "--manifest", manifest, "--lock", lock,
                                      "--root", root, "--input", "helper.src", source.name],
                                     cwd=root, env=env, capture_output=True, text=True, timeout=15)
            assert rf_miss.returncode != 0, rf_miss
        cc_bin = shutil.which("clang") or "clang"
        rcc, diags_cc = invoke("build", "-o", str(root / "cc-bundle") + "/", "--cc", cc_bin)
        assert rcc.returncode == 0 and diags_cc == [], (rcc, diags_cc)
        # Destination occupied by a regular file exercises rename failure path (source_driver.k L1282)
        block_out = root / "occupied_out"
        block_out.write_text("occupied", encoding="utf-8")
        rocc, docc = invoke("build", "-o", str(block_out))
        assert rocc.returncode != 0 and "output already exists" in json.dumps(docc), (rocc, docc)

        # On Windows, exercise find_on_path `.exe` suffix fallback and native_display_path in build.
        if os.name == "nt":
            comp_p = Path(compiler)
            comp_stem = comp_p.stem
            win_path_env = dict(env, PATH=f"{comp_p.parent}{os.pathsep}{env.get('PATH', '')}")
            rwin = subprocess.run([driver, "check", "--compiler", comp_stem, "--manifest", manifest, "--lock", lock,
                                   "--root", root, "--input", "helper.src", source.name],
                                  cwd=root, env=win_path_env, capture_output=True, text=True, timeout=120)
            assert rwin.returncode == 0, rwin

        # Deterministic fault-injection recovery tests (active in coverage builds; harmless no-op otherwise)
        for tag, want in [
            ("cordis.source.artifact_changed", "changed_input"),
            ("cordis.source.input_changed", "tracked input changed"),
            ("cordis.source.stage_perm", "cannot protect"),
            ("cordis.source.stage_create", "cannot create a private"),
        ]:
            rf, df = invoke("check", env_extra={"K_TEST_FAULT_INJECT": tag})
            if rf.returncode != 0:
                assert want in json.dumps(df), (tag, df)
        for tag, want, bname in [
            ("cordis.source.rcpt_fail", "cannot write", "fi-rcpt-bundle"),
            ("cordis.source.rename_fail", "cannot move output bundle", "fi-rename-bundle"),
        ]:
            rf, df = invoke("build", "-o", str(root / bname), env_extra={"K_TEST_FAULT_INJECT": tag})
            if rf.returncode != 0:
                assert want in json.dumps(df), (tag, df)

        assert not any(root.glob(".k-source-*")), "private workspace leaked"


if __name__ == "__main__":
    check(*(str(Path(arg).resolve()) for arg in sys.argv[1:]))
