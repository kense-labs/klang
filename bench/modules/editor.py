"""Time VS Code in a disposable profile with the real language extensions."""
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
app, compiler, rust_analyzer, extensions, mode, count = sys.argv[1:]
# macOS AF_UNIX socket paths are limited to 103 bytes.
with tempfile.TemporaryDirectory(prefix="k-editor-", dir="/tmp") as tmp:
    root = Path(tmp)
    work = root / "klang-extension-fixture"
    work.mkdir()
    settings = work / ".vscode"
    settings.mkdir()
    env = {**os.environ, "K_TEST_COMPILER": compiler, "K_PERF_EDITOR_LANGUAGE": mode,
           "K_PERF_EDITOR_REPLIES": count}
    if mode == "rust":
        (work / "src").mkdir()
        (work / "src/main.rs").write_text(
            'fn target(x: i64) -> i64 { x * 2 + 1 }\nfn main() { println!("{}", target(7)); }\n')
        (work / "Cargo.toml").write_text(
            '[package]\nname="editor-perf"\nversion="0.0.0"\nedition="2024"\n[workspace]\n')
        config = {"rust-analyzer.server.path": rust_analyzer, "rust-analyzer.checkOnSave": False}
        development = root / "test-extension"
        development.mkdir()
        (development / "package.json").write_text(json.dumps({
            "name": "klang-perf-host", "publisher": "klang-perf", "version": "0.0.0",
            "engines": {"vscode": "^1.90.0"}, "main": "./extension.js",
        }))
        (development / "extension.js").write_text("exports.activate = () => {};\n")
    else:
        (work / "main.k").write_text(
            'fn target(x: i64) -> i64 { x * 2 + 1 }\nfn main() { print(target(7)); }\n')
        config = {"klang.compilerPath": compiler, "klang.entryFile": "main.k",
                  "klang.useLanguageServer": True, "klang.checkOnSave": False}
        development = ROOT / "vscode"
    (settings / "settings.json").write_text(json.dumps(config))
    tests = ROOT / "vscode/test/extension-host.js" if mode == "contract" else Path(__file__).with_name("editor_probe.js")
    log = root / "editor.log"
    argv = [app, "--disable-workspace-trust", "--skip-welcome", "--skip-release-notes",
            "--disable-telemetry", "--disable-updates", "--disable-gpu",
            f"--user-data-dir={root / 'user-data'}", f"--extensions-dir={extensions}",
            f"--extensionDevelopmentPath={development}", f"--extensionTestsPath={tests}", str(work)]
    with log.open("wb") as stream:
        proc = subprocess.Popen(argv, cwd=work, env=env, stdout=stream, stderr=stream, start_new_session=True)
        try:
            code = proc.wait(timeout=85)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait(timeout=5)
            code = -1
    text = log.read_text(encoding="utf-8", errors="replace")
    expected = (
        "the code lenses listed instantiations and ran their file"
        if mode == "contract" else f"MODULE_PERF_EDITOR_OK {count}"
    )
    if code or expected not in text:
        raise RuntimeError(f"VS Code exit {code}; expected {expected!r}\n{text[-6500:]}")
    print(count if mode != "contract" else "verified")
