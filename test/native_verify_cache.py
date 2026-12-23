"""Exercise the actual CLI with an isolated native proof cache."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

compiler = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    env = dict(os.environ, K_HOME=str(root / "home"))
    source = root / "case.k"
    spec = root / "policy.k"
    spec.write_text("namespace policy;\nspec fn expected(x:i64) -> i64 { return x + 1; }\n")
    source.write_text("""import policy;
fn inc(x:i64) -> i64
    requires 0 <= x && x <= 100
    ensures exact: result == policy::expected(x)
    ensures grows: result > x
{ return x + 1; }
fn plain(x:i64) -> i64 { return x; }
fn main() { assert(inc(plain(3)) == 4); }
""")

    def verify(*args, prefix="inc", ok=True):
        cmd = [compiler, "verify", source, "--solver", "builtin", "--stats", "--json",
               "--only", prefix, *args]
        run = subprocess.run(cmd, cwd=root, env=env, capture_output=True, text=True, encoding="utf-8", timeout=30)
        assert run.returncode == (0 if ok else 1), (run.stdout, run.stderr)
        report = json.loads(run.stdout)
        assert report["ok"] is ok and report["solver"] == "builtin", report
        return report

    # Bare check/build must remain independent of the proof cache.
    subprocess.run([compiler, "check", source], cwd=root, env=env, check=True, timeout=30)
    assert not (root / "home/verify-cache").exists()
    for prefix in ("missing", "plain"):
        lock = root / "empty.lock"
        empty = verify("--freeze", lock, prefix=prefix, ok=False)
        assert empty["summary"]["stats"]["total_obligations"] == 0
        assert "no proof obligations" in empty["error"] and not lock.exists()
    assert verify("--no-cache")["summary"]["cached_hits"] == 0
    assert verify()["summary"]["cached_hits"] == 0
    assert verify()["summary"]["cached_hits"] == 2
    assert verify("--no-cache")["summary"]["cached_hits"] == 0
    files = list((root / "home/verify-cache").glob("*.v2"))
    assert len(files) == 2
    files[0].write_bytes(files[0].read_bytes()[:-1])
    assert verify()["summary"]["cached_hits"] == 1
    assert verify()["summary"]["cached_hits"] == 2
    # Same file length, same caller and identical contract text. Only the
    # imported specification changes. Cached success must not hide the error.
    spec.write_text(spec.read_text().replace("+ 1", "+ 2"))
    failed = verify(ok=False)
    assert failed["summary"]["counterexamples"] == 1 and not failed["summary"]["cached_hits"]
    assert verify(ok=False)["summary"]["counterexamples"] == 1
    assert verify("--no-cache", ok=False)["summary"]["counterexamples"] == 1
    spec.write_text(spec.read_text().replace("+ 2", "+ 1"))
    assert verify()["summary"]["cached_hits"] == 2
    subprocess.run([compiler, "run", source], cwd=root, env=env, check=True, timeout=30)
    original = source.read_text()
    for changed, metric in (
        (original.replace("result > x", "result == result"), "weak_spec"),
        (original.replace("x <= 100", "x < 0"), "vacuous"),
    ):
        source.write_text(changed)
        result = verify(ok=False)
        assert result["summary"][metric] > 0 and result["summary"]["cached_hits"] == 0, result
    source.write_text(original)
    assert verify()["summary"]["cached_hits"] == 2

    manifest = root / "groups.txt"
    selector = "@" + str(manifest)

    def batch(text, *args, ok=True):
        manifest.write_bytes(text.encode())
        cmd = [compiler, "verify", source, "--solver", "builtin", "--stats", "--json",
               "--only", selector, *args]
        result = subprocess.run(cmd, cwd=root, env=env, capture_output=True, text=True, encoding="utf-8", timeout=30)
        assert result.returncode == (0 if ok else 1), (result.stdout, result.stderr)
        report = json.loads(result.stdout)
        assert report["ok"] is ok, report
        return report

    # Compare whole independent reports, including solver tiers and FFI.
    source.write_text(original.replace("fn plain", """fn copy(x:i64) -> i64
    ensures unchanged: result == x
{ return x; }
fn plain""").replace("inc(plain(3))", "inc(copy(plain(3)))"))
    groups = ("inc", "copy")
    args = ["--no-cache", "--check-freeze", root]
    expected = []
    for i, prefix in enumerate(groups):
        lock = root / f"mod_{i}.lock"
        verify("--no-cache", "--freeze", lock, prefix=prefix)
        result = verify("--no-cache", "--check-freeze", lock, prefix=prefix)
        expected.append(dict(prefix=prefix, result=result))
    assert batch("inc\r\ncopy", *args)["scopes"] == expected
    first_batch = batch("inc\ncopy\n", "--check-freeze", root)
    assert [s["result"]["summary"]["cached_hits"] for s in first_batch["scopes"]] == [2, 0]
    warm = batch("inc\ncopy\n", "--check-freeze", root)
    assert [s["result"]["summary"]["cached_hits"] for s in warm["scopes"]] == [2, 1]
    mixed = batch("inc\nmissing\ncopy", "--no-cache", ok=False)
    assert [s["result"]["ok"] for s in mixed["scopes"]] == [True, False, True]
    for invalid in ("", "inc\n\ncopy", "inc\n@nested", "inc\x00copy"):
        assert "error" in batch(invalid, ok=False)
    assert "error" in batch("inc", "--freeze", root / "blocked.lock", ok=False)
    assert not (root / "blocked.lock").exists()
    batch("copy\ninc", *args, ok=False)
    (root / "mod_1.lock").unlink()
    failed = batch("inc\ncopy", *args, ok=False)
    assert [s["result"]["summary"]["freeze_ok"] for s in failed["scopes"]] == [True, False]
print("PASS batch scope parity, isolation, missing locks and malformed input")
print("PASS scoped verification, native cache reuse, bypass, corruption and imported spec invalidation")
