"""Run a locked multi-module project with the optional Cordis runtime."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


def check(runner, resolver, frontend, project, compiler):
    resolver = Path(resolver)
    resolve_cmd = ([resolver, "resolve"] if resolver.stem.startswith("k-cordis")
                   else [resolver, "cordis", "resolve"])
    with TemporaryDirectory(prefix="k-cordis-ts-project-") as tmp:
        env = {**os.environ, "PATH": str(Path(tmp) / "empty-path")}
        root = Path(tmp).resolve()
        app = root / "app"
        (app / "data").mkdir(parents=True)
        main = app / "main.ts"
        helper = app / "data/value.ts"
        frontend, project, compiler = [Path(shutil.copyfile(file, root / Path(file).name))
                                       for file in (frontend, project, compiler)]
        helper.write_text('export type Result = bigint;\nenum Part { Offset = 20 }\n'
                          'export const number: Result = BigInt(Part.Offset) + 1n;\n', encoding="utf-8")
        (app / "message.mjs").write_text('export const say = (value) => console.log("答案", value);\n', encoding="utf-8")
        manifest, lock = root / "cordis.json", root / "cordis.lock"
        graph = {"version": 2, "selections": {"typescript-project": "qjs", "typescript-frontend": "tsc"},
                 "providers": {"qjs": {"service": "typescript-project", "version": 1, "library": project.name,
                                       "requires": {"typescript-frontend": {"minVersion": 1, "maxVersion": 1}}},
                               "tsc": {"service": "typescript-frontend", "version": 1, "library": frontend.name,
                                       "inputs": {"compiler": compiler.name}}}}

        def relock():
            manifest.write_text(json.dumps(graph), encoding="utf-8")
            lock.write_bytes(subprocess.check_output([*resolve_cmd, "typescript-project",
                                                     "--manifest", manifest], env=env, timeout=30))

        def run(source, entry="main.ts"):
            main.write_text(source, encoding="utf-8")
            return subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, entry],
                                  capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=25)

        relock()
        program = '''import type { Result } from "./data/value.js";
import { number } from "./data/value.js";
import { say } from "./message.mjs";
const dynamic = await import("./data/../data/value.ts");
const result: Result = await Promise.resolve(number + dynamic.number);
say(result);
console.log(dynamic === (await import("./data/value.js")));
const handled = Promise.reject(new Error("caught later"));
await Promise.resolve();
handled.catch(() => console.error("handled"));
'''
        result = run(program)
        assert result.returncode == 0 and result.stdout == "答案 42\ntrue\n" and result.stderr == "handled\n", result

        helper.write_text('enum Mode { Fail = 1 }\nexport async function reject() {\n'
                          '  await Promise.resolve(Mode.Fail);\n  throw new Error("async dependency");\n}\n',
                          encoding="utf-8")
        result = run('import { reject } from "./data/value.js";\nawait reject();\n')
        assert result.returncode and 'async dependency' in result.stderr and 'data/value.ts:4)' in result.stderr, result

        bad = 'const word = "😀你好"; export const bad: bigint = ;'
        helper.write_text(bad, encoding="utf-8")
        result = run('import "./data/value.ts";\n')
        assert result.returncode and f'data/value.ts:1:{len(bad[:-1].encode("utf-8")) + 1}: TypeScript:' in result.stderr, result

        result = run('await new Promise(() => {});\n')
        assert result.returncode and "top-level await remains pending" in result.stderr, result
        result = run('Promise.reject(new Error("forgotten"));\n')
        assert result.returncode and "Unhandled promise rejection" in result.stderr and "forgotten" in result.stderr, result
        result = run('await import("node:fs");\n')
        assert result.returncode and "unsupported module specifier 'node:fs'" in result.stderr, result
        (root / "outside.ts").write_text('console.log("outside");\n', encoding="utf-8")
        result = run('import "../outside.ts";\n')
        assert result.returncode and not result.stdout and "leaves the project root" in result.stderr, result
        if os.name != "nt":
            (app / "outside.ts").symlink_to(root / "outside.ts")
            result = run('import "./outside.ts";\n')
            assert result.returncode and not result.stdout and "leaves the project root" in result.stderr, result

        with compiler.open("ab") as file:
            file.write(b"changed")
        result = run('console.log("stale lock must stop startup");\n')
        assert result.returncode and not result.stdout and "Cordis tracked input compiler differs" in result.stderr, result

        # Additional TS driver, frontend, project & sourcemap edge cases:
        # 1. --help, bogus option, invalid module path, wrong extension, missing entry
        rh = subprocess.run([runner, "--help"], capture_output=True, text=True, timeout=15)
        assert rh.returncode == 0 and "usage:" in rh.stdout, rh
        rb = subprocess.run([runner, "--bogus-ts-flag"], capture_output=True, text=True, timeout=15)
        assert rb.returncode != 0, rb
        # Restore compiler and relock
        compiler.write_bytes(compiler.read_bytes()[:-7])
        relock()
        r_bad_path = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "a\\b.ts"],
                                    capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_bad_path.returncode != 0 and ("invalid project module path" in r_bad_path.stderr or "cannot read" in r_bad_path.stderr), r_bad_path
        r_esc = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "../escape.ts"],
                               capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_esc.returncode != 0 and "leaves the project root" in r_esc.stderr, r_esc
        r_bad_ext = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "bad.txt"],
                                   capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_bad_ext.returncode != 0 and "expected a .ts" in r_bad_ext.stderr, r_bad_ext
        r_miss = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "missing.ts"],
                                capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_miss.returncode != 0 and "cannot load module" in r_miss.stderr, r_miss
        dir_ts = app / "dir_mod.ts"
        dir_ts.mkdir()
        r_dir_ts = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "dir_mod.ts"],
                                  capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_dir_ts.returncode != 0 and ("cannot read module" in r_dir_ts.stderr or "cannot load" in r_dir_ts.stderr), r_dir_ts

        # 2. Import attributes rejected (typescript_project.cpp L109-117)
        helper.write_text('export const v = 1;\n', encoding="utf-8")
        r_attr = run('import { v } from "./data/value.ts" with { type: "json" };\nconsole.log(v);\n')
        assert r_attr.returncode != 0 and "import attributes" in r_attr.stderr, r_attr

        # 3. Missing imported module (typescript_project.cpp L90-91 + typescript_driver.cpp L100-101)
        r_miss_imp = run('import "./data/does_not_exist.ts";\n')
        assert r_miss_imp.returncode != 0, r_miss_imp

        # 4. String literal containing //# sourceMappingURL= (typescript_sourcemap.h L62-64)
        r_sm = run('const marker = "//# sourceMappingURL=fake";\nconsole.log(marker.length);\n')
        assert r_sm.returncode == 0 and r_sm.stdout.strip() == str(len("//# sourceMappingURL=fake")), r_sm

        # 5. Bad TypeScript compiler JS input -> frontend init error (typescript_frontend.cpp L23-27,
        #    typescript_compiler.h L67, typescript_driver.cpp L150)
        bad_compiler = root / "bad_tsc.js"
        bad_compiler.write_text("{{{ syntax error", encoding="utf-8")
        graph["providers"]["tsc"]["inputs"]["compiler"] = bad_compiler.name
        relock()
        r_bad_tsc = run('console.log(1);\n')
        assert r_bad_tsc.returncode != 0, r_bad_tsc

        # 5b. Compiler JS that loads cleanly but throws inside ts.transpileModule -> CompileError in Compile()
        throw_compiler = root / "throw_tsc.js"
        throw_compiler.write_text(
            "var ts = { ScriptTarget: { ES2022: 9 }, ModuleKind: { ESNext: 99, CommonJS: 1 }, "
            "DiagnosticCategory: { Error: 1 }, transpileModule() { throw new Error('boom_fe'); } };\n",
            encoding="utf-8",
        )
        graph["providers"]["tsc"]["inputs"]["compiler"] = throw_compiler.name
        relock()
        r_throw_fe = run('console.log(1);\n')
        assert r_throw_fe.returncode != 0 and "boom_fe" in r_throw_fe.stderr, r_throw_fe

        # Restore working compiler for additional runtime/driver checks
        graph["providers"]["tsc"]["inputs"]["compiler"] = compiler.name
        relock()

        # 5c. Non-UTF-8 module (typescript_project.cpp L54)
        bad_utf8 = app / "bad_utf8.ts"
        bad_utf8.write_bytes(b"export const x = '\xff';\n")
        r_utf8 = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "bad_utf8.ts"],
                                capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_utf8.returncode != 0 and "not UTF-8" in r_utf8.stderr, r_utf8

        # 5d. Console multi-arg + toString exception + multiline syntax error + aliased/nested imports + bad JS syntax in .mjs
        r_c = run('console.log("a", "b");\nconsole.log({ toString() { throw new Error("strboom"); } });\n')
        assert r_c.returncode != 0 and "a b" in r_c.stdout and "strboom" in r_c.stderr, r_c
        r_ml_syn = run('const ok = 1;\nconst bad = ;\n')
        assert r_ml_syn.returncode != 0 and ":2:" in r_ml_syn.stderr, r_ml_syn
        sub_dir = app / "sub"
        sub_dir.mkdir(exist_ok=True)
        (sub_dir / "leaf.ts").write_text("export const n = 7;\n", encoding="utf-8")
        if os.name == "posix":
            sym_leaf = sub_dir / "alias_leaf.ts"
            sym_leaf.unlink(missing_ok=True)
            sym_leaf.symlink_to("leaf.ts")
            r_alias = run('import { n as a } from "./sub/leaf.ts";\nimport { n as b } from "./sub/alias_leaf.ts";\nconsole.log(a, b);\n')
        else:
            r_alias = run('import { n as a } from "./sub/leaf.ts";\nimport { n as b } from "./sub/./leaf.ts";\nconsole.log(a, b);\n')
        assert r_alias.returncode == 0 and r_alias.stdout.strip() == "7 7", r_alias
        # Subdir entry exercises parent_dir() in typescript_project.k
        (sub_dir / "entry.ts").write_text('import { n } from "./leaf.ts";\nconsole.log(n + 1);\n', encoding="utf-8")
        r_sub_e = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "sub/entry.ts"],
                                 capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=20)
        assert r_sub_e.returncode == 0 and r_sub_e.stdout.strip() == "8", r_sub_e
        # Self-importing entry re-registers source map for the same path (typescript_project.k:125-126)
        r_self_sm = run('import "./main.ts";\nconsole.log("self-sm");\n')
        assert r_self_sm.returncode == 0 and "self-sm" in r_self_sm.stdout, r_self_sm
        # Fault-injection recovery for typescript_driver.k OOM/ABI/verify paths
        for tag in ("cordis.ts_drv.dup_oom", "cordis.ts_drv.fe_abi", "cordis.ts_drv.fe_oom", "cordis.ts_drv.rt_oom", "cordis.ts_drv.verify_fail"):
            r_fi = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", app, "sub/entry.ts"],
                                  capture_output=True, cwd=root, env=dict(env, K_TEST_FAULT_INJECT=tag),
                                  encoding="utf-8", timeout=20)
            assert r_fi.returncode != 0, (tag, r_fi)
        (app / "bad.mjs").write_text("export const = ;", encoding="utf-8")
        r_bmjs = run('import "./bad.mjs";\n')
        assert r_bmjs.returncode != 0, r_bmjs

        # 5e. --root pointing to a file (L130), nonexistent --root (L178), missing required args (L45)
        r_file_root = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", str(main), "main.ts"],
                                     capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_file_root.returncode != 0 and "must be a directory" in r_file_root.stderr, r_file_root
        r_no_root = subprocess.run([runner, "--manifest", manifest, "--lock", lock, "--root", str(root / "no_dir"), "main.ts"],
                                   capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_no_root.returncode != 0, r_no_root
        r_no_args = subprocess.run([runner, "main.ts"], capture_output=True, cwd=root, env=env, encoding="utf-8", timeout=15)
        assert r_no_args.returncode != 0 and "usage:" in r_no_args.stderr, r_no_args

        # 5f. Missing tracked compiler input -> typescript_driver.cpp L139
        graph["providers"]["tsc"]["inputs"].pop("compiler", None)
        relock()
        r_no_comp = run('console.log(1);\n')
        assert r_no_comp.returncode != 0 and "tracked compiler input" in r_no_comp.stderr, r_no_comp

        # 6. Missing typescript-frontend dependency -> typescript_driver.cpp L136
        graph["selections"].pop("typescript-frontend", None)
        graph["providers"]["qjs"].pop("requires", None)
        relock()
        r_no_fe = run('console.log(1);\n')
        assert r_no_fe.returncode != 0 and "typescript-frontend dependency" in r_no_fe.stderr, r_no_fe


if __name__ == "__main__":
    check(*(str(Path(path).resolve()) for path in sys.argv[1:]))
