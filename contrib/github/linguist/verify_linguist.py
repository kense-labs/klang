#!/usr/bin/env python3
"""Validates the github-linguist/linguist PR kit locally:
1. Checks grammar-repo package.json, LICENSE, and TextMate JSON validity + scopeName.
2. Checks languages.yml.snippet and heuristics.yml.snippet structure.
3. Compiles & runs all samples/K/*.k with `build/k` (when available).
4. Verifies .k disambiguation heuristics against K samples and (optionally)
   upstream KCL / KFramework sample fixtures.
"""
import json
import pathlib
import re
import subprocess
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent
REPO_ROOT = ROOT.parents[2]

KFRAMEWORK_PATTERNS = [
    r'^requires\s+"[^"]+"$',
    r'^syntax\s+\w+\s+::=.*',
    r'^endmodule$',
]
K_PATTERNS = [
    r'^\s*(?:(?:export|extern|async|pure|checkfree|inline|simd|recursive|deprecated(?:\s+"[^"]*")?)\s+)*(?:fn|thread_fn)\s+(?:::)?(?:[A-Za-z_]\w*::)*[A-Za-z_]\w*\s*(?:<[^>]+>)?\s*\(',
    r'^\s*(?:root\s+)?(?:struct|enum)\s+[A-Za-z_]\w*\s*(?:<[^>]+>)?\s*\{',
    r'^\s*namespace\s+[A-Za-z_]\w*(?:\s*=\s*[A-Za-z_]\w*)?\s*;',
    r'^\s*import\s+[A-Za-z_.][\w.]*\s*;',
]
KCL_PATTERNS = [
    r'^schema [A-Za-z0-9_-]+',
    r'^\}$',
    r'\s*\}\s*',
]


def classify_k(text: str) -> str:
    for p in KFRAMEWORK_PATTERNS:
        if re.search(p, text, re.M):
            return "KFramework"
    for p in K_PATTERNS:
        if re.search(p, text, re.M):
            return "K"
    for p in KCL_PATTERNS:
        if re.search(p, text, re.M):
            return "KCL"
    return "Bayesian"


def main() -> int:
    # 1. Grammar repo checks
    gr = ROOT / "grammar-repo"
    assert (gr / "LICENSE").is_file(), "missing grammar-repo/LICENSE"
    pkg = json.loads((gr / "package.json").read_text(encoding="utf-8"))
    assert pkg["license"] == "Apache-2.0"
    grammars = pkg["contributes"]["grammars"]
    assert len(grammars) == 1 and grammars[0]["scopeName"] == "source.klang"
    tm_path = gr / grammars[0]["path"]
    assert tm_path.is_file(), f"missing grammar file {tm_path}"
    tm = json.loads(tm_path.read_text(encoding="utf-8"))
    assert tm.get("scopeName") == "source.klang"

    # Keep grammar-repo synced with vscode/syntaxes/klang.tmLanguage.json
    vs_tm = REPO_ROOT / "vscode" / "syntaxes" / "klang.tmLanguage.json"
    if vs_tm.is_file():
        assert tm_path.read_bytes() == vs_tm.read_bytes(), (
            "grammar-repo/syntaxes/klang.tmLanguage.json is out of sync with vscode/syntaxes/klang.tmLanguage.json"
        )

    # 2. Snippets sanity
    lang_snip = (ROOT / "languages.yml.snippet").read_text(encoding="utf-8")
    assert 'color: "#394DF2"' in lang_snip
    assert 'tm_scope: source.klang' in lang_snip
    assert '"language_id"' not in lang_snip and "language_id:" not in lang_snip

    heur_snip = (ROOT / "heuristics.yml.snippet").read_text(encoding="utf-8")
    for p in K_PATTERNS:
        assert p in heur_snip, f"missing K heuristic pattern in snippet: {p}"

    # 3. Samples: classify + compile/run with build/k
    samples = sorted((ROOT / "samples" / "K").glob("*.k"))
    assert len(samples) >= 2, f"Linguist requires >= 2 samples for shared extensions, got {len(samples)}"
    exe = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else (REPO_ROOT / "build" / "k")
    for s in samples:
        txt = s.read_text(encoding="utf-8")
        assert classify_k(txt) == "K", f"heuristic misclassified {s.name} as {classify_k(txt)}"
        if exe.is_file():
            is_module = bool(re.search(r"^\s*namespace\s+", txt, re.M))
            verb = "check" if is_module else "run"
            r = subprocess.run([str(exe), verb, str(s)], capture_output=True, text=True, timeout=30)
            assert r.returncode == 0, f"{s.name} failed `k {verb}`:\n{r.stdout}\n{r.stderr}"

    # 3b. Verify real-world stdlib/*.k and src/k/*.k files also classify cleanly as K
    stdlib_checked = 0
    for rel_dir in ("stdlib", "src/k"):
        d = REPO_ROOT / rel_dir
        if d.is_dir():
            for s in sorted(d.glob("*.k")):
                txt = s.read_text(encoding="utf-8")
                got = classify_k(txt)
                assert got == "K", f"heuristic misclassified {rel_dir}/{s.name} as {got}"
                stdlib_checked += 1

    # 4. Upstream KCL & KFramework samples (best-effort online verification when --online)
    online_checked = 0
    if "--online" in sys.argv:
        for lang, fname in [
            ("KCL", "complex.k"), ("KCL", "simple.k"),
            ("KFramework", "sample1.k"), ("KFramework", "sample2.k"),
        ]:
            url = f"https://raw.githubusercontent.com/github-linguist/linguist/main/samples/{lang}/{fname}"
            txt = urllib.request.urlopen(url, timeout=15).read().decode("utf-8", errors="replace")
            got = classify_k(txt)
            assert got == lang, f"upstream {lang}/{fname} misclassified as {got}"
            online_checked += 1

    print(
        f"github-linguist/linguist check OK: {len(samples)} K samples verified"
        + (f", {stdlib_checked} stdlib/*.k verified" if stdlib_checked else "")
        + (f", ran with {exe.name}" if exe.is_file() else "")
        + (f", {online_checked} upstream KCL/KFramework samples matched" if online_checked else "")
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
