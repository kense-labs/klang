#!/usr/bin/env python3
"""End-to-end test: pure-core `k` + standalone `extensions/cordis` (`k-cordis` + explicit import)."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def main() -> int:
    if len(sys.argv) != 7:
        sys.stderr.write(
            "usage: cordis_pure_core_interop.py <k> <k-cordis> <cordis-pkg-dir> "
            "<libk_cordis_application> <provider-a> <policy-a>\n"
        )
        return 2
    compiler, cli, pkg_dir, app_lib, provider_a, policy_a = (
        Path(arg).resolve() for arg in sys.argv[1:]
    )
    ext = ".dll" if os.name == "nt" else ".dylib" if sys.platform == "darwin" else ".so"
    prefix = "" if os.name == "nt" else "lib"
    with tempfile.TemporaryDirectory(prefix="k-cordis-pure-core-") as tmp:
        root = Path(tmp).resolve()
        lib = root / "lib"
        lib.mkdir()
        shutil.copyfile(app_lib, lib / f"{prefix}k_cordis_application{ext}")
        shutil.copyfile(provider_a, root / f"a{ext}")
        shutil.copyfile(policy_a, root / f"policy-a{ext}")

        manifest = root / "cordis.json"
        manifest.write_text(
            json.dumps(
                {
                    "version": 2,
                    "selections": {"tcp.stream": "a"},
                    "providers": {
                        "a": {
                            "service": "tcp.stream",
                            "version": 1,
                            "library": f"a{ext}",
                            "requires": {"tcp.policy": {"minVersion": 1, "maxVersion": 1}},
                        },
                        "policy-a": {
                            "service": "tcp.policy",
                            "version": 1,
                            "library": f"policy-a{ext}",
                        },
                    },
                },
                indent=2,
            ),
            encoding="utf-8",
        )

        # Resolve lock exclusively via standalone `k-cordis` (no `k cordis` required).
        res = subprocess.run(
            [str(cli), "resolve", "tcp.stream", "--manifest", str(manifest)],
            cwd=root,
            capture_output=True,
            text=True,
            timeout=30,
        )
        assert res.returncode == 0, f"k-cordis resolve failed:\n{res.stdout}\n{res.stderr}"
        lock = root / "cordis.lock"
        lock.write_text(res.stdout, encoding="utf-8")
        expected_graph = json.loads(res.stdout)

        # Program uses explicit `import cordis from "<path>/extensions/cordis/pkg";`
        # so it compiles with a 100% pure-core `k` (K_ENABLE_CORDIS=OFF).
        pkg_posix = pkg_dir.as_posix()
        prog = root / "interop.k"
        prog.write_text(
            f'import cordis from "{pkg_posix}";\n'
            "\n"
            "fn main() {\n"
            '    let host = cordis::open("cordis.json", "cordis.lock");\n'
            "    defer cordis::close(host);\n"
            "    assert(cordis::valid(host) != 0);\n"
            "    var out: u8[8192] = [0; 8192];\n"
            "    let n = cordis::active_graph(host, out[..]);\n"
            "    assert(n > 0 && n <= out.len);\n"
            "    print(out[..n]);\n"
            "}\n",
            encoding="utf-8",
        )

        log = root / "events.log"
        env = {
            **os.environ,
            "K_HOME": str(root / "home"),
            "K_TEST_CORDIS_APPLICATION_LOG": str(log),
        }

        # 1. TinyCC JIT execution with pure core `k`.
        jit = subprocess.run(
            [str(compiler), "run", "--offline", str(prog)],
            cwd=root,
            env=env,
            capture_output=True,
            text=True,
            timeout=45,
        )
        assert jit.returncode == 0, f"JIT run failed:\n{jit.stdout}\n{jit.stderr}"
        assert json.loads(jit.stdout.strip()) == expected_graph, jit.stdout

        # 2. Native AOT build & execution with pure core `k`.
        binary = root / ("interop.exe" if os.name == "nt" else "interop")
        build = subprocess.run(
            [str(compiler), "build", "--offline", "-o", str(binary), str(prog)],
            cwd=root,
            env=env,
            capture_output=True,
            text=True,
            timeout=60,
        )
        assert build.returncode == 0, f"native build failed:\n{build.stdout}\n{build.stderr}"
        nat = subprocess.run(
            [str(binary)],
            cwd=root,
            env=env,
            capture_output=True,
            text=True,
            timeout=45,
        )
        assert nat.returncode == 0, f"native run failed:\n{nat.stdout}\n{nat.stderr}"
        assert json.loads(nat.stdout.strip()) == expected_graph, nat.stdout

    print("Pure-core k + standalone extensions/cordis (explicit import + k-cordis) passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
