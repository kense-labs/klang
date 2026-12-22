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
        run = subprocess.run(cmd, cwd=root, env=env, capture_output=True, text=True, timeout=30)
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
print("PASS scoped verification, native cache reuse, bypass, corruption and imported spec invalidation")
