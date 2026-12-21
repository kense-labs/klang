#!/usr/bin/env python3
"""Spec coverage audit: which sections of the language specification are
exercised by at least one test, and which are not.

The audit is read-only and adds nothing to the tests. It reads the section
numbers from the headings of docs/zh/k_spec.md (or docs/k_spec.md), and the
`§N` / `§N.M` references that test sources already carry in their comments.
A section counts as covered when some test under test/ references it; a
reference to a subsection covers its parent section as well. The report
lists every section that no test references, so an omission is a visible
line rather than a silent blank, and every reference whose section does not
exist, so a renumbered specification cannot leave stale citations behind.

The audit measures *citation*, not *verification*: a cited section has a
test whose author says it exercises that section. It is the first-pass
inventory the testing guide asks for before a feature is called covered,
and it does not replace reading the test.

  python bench/coverage_audit.py                      # the report
  python bench/coverage_audit.py --spec docs/k_spec.md --tests test
  python bench/coverage_audit.py --missing-only       # exit 1 if any gap
  python bench/coverage_audit.py --json out.json      # machine-readable
"""

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# A heading: `## 5. Title` or `### 5.2. Title`, numbered sections only.
HEADING = re.compile(r"^(#{2,3})\s+(\d+(?:\.\d+)*)\.?\s+(.*)$")
# A citation anywhere in a line: `§5.2`, with optional trailing punctuation.
CITATION = re.compile(r"§\s*(\d+(?:\.\d+)*)")
# Citations explicitly qualified as referring to another document (RFC, design doc,
# implementation notes, or another markdown file) are not k_spec.md sections.
EXTERNAL_DOC_PREFIX = re.compile(
    r"(?:[\w./-]+\.md|RFC\s+\d+|implementation\s+notes)\s*(?:,\s*§\s*\d+(?:\.\d+)*\s*)*$"
)


def spec_sections(spec_path):
    """Numbered sections of the specification: number -> (level, title)."""
    sections = {}
    for line in spec_path.read_text(encoding="utf-8").splitlines():
        m = HEADING.match(line)
        if not m:
            continue
        level = len(m.group(1)) - 1           # ## -> 1, ### -> 2
        sections[m.group(2)] = (level, m.group(3).strip())
    return sections


def citations(tests_dir):
    """Every `§` citation under tests_dir: section -> [files]."""
    found = {}
    for path in sorted(tests_dir.rglob("*")):
        if path.suffix not in (".k", ".py", ".c", ".cpp") or not path.is_file():
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for m in CITATION.finditer(text):
            line_start = text.rfind("\n", 0, m.start()) + 1
            prefix = text[line_start:m.start()].rstrip()
            if EXTERNAL_DOC_PREFIX.search(prefix):
                continue
            found.setdefault(m.group(1), []).append(path)
    return found


def expand(section):
    """A section and each of its ancestors: 3.9.2 -> 3.9.2, 3.9, 3."""
    parts = section.split(".")
    return [".".join(parts[:i]) for i in range(len(parts), 0, -1)]


def audit(spec_path, tests_dir):
    sections = spec_sections(spec_path)
    cited = citations(tests_dir)
    covered = set()
    for section in cited:
        for ancestor in expand(section):
            covered.add(ancestor)
    missing = {s: t for s, t in sections.items() if s not in covered}
    stale = {s: files for s, files in cited.items() if s not in sections}
    return {
        "spec": str(spec_path),
        "tests": str(tests_dir),
        "sections": len(sections),
        "cited_sections": len([s for s in cited if s in sections]),
        "covered": len([s for s in sections if s in covered]),
        "missing": missing,
        "stale": stale,
        "citations": {s: len(f) for s, f in sorted(cited.items())},
    }


def print_report(result, missing_only=False):
    sections = result["sections"]
    covered = result["covered"]
    if not missing_only:
        print(f"spec: {result['spec']}  ({sections} numbered sections)")
        print(f"tests: {result['tests']}")
        print(f"covered by citation: {covered} / {sections}  "
              f"({100 * covered / sections:.1f}%)" if sections else "no sections")
        print()
    print(f"== sections no test cites ({len(result['missing'])}) ==")
    for s, (level, title) in sorted(result["missing"].items(),
                                    key=lambda kv: [int(p) for p in kv[0].split(".")]):
        indent = "  " if level == 2 else ""
        print(f"{indent}§{s}  {title}")
    print()
    print(f"== citations to sections that do not exist ({len(result['stale'])}) ==")
    for s, files in sorted(result["stale"].items()):
        shown = ", ".join(str(f.relative_to(ROOT)) if f.is_relative_to(ROOT) else str(f)
                          for f in files[:3])
        more = f" (+{len(files) - 3} more)" if len(files) > 3 else ""
        print(f"§{s}  <- {shown}{more}")


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--spec", type=Path, default=ROOT / "docs" / "zh" / "k_spec.md")
    parser.add_argument("--tests", type=Path, default=ROOT / "test")
    parser.add_argument("--missing-only", action="store_true",
                        help="print only the gaps; exit 1 when any section is uncited")
    parser.add_argument("--json", type=Path, help="also write the result as JSON")
    parser.add_argument("--stale-fails", action="store_true",
                        help="exit 1 when any citation names a missing section")
    args = parser.parse_args()
    if not args.spec.is_file():
        sys.exit(f"coverage audit: no specification at {args.spec}")
    if not args.tests.is_dir():
        sys.exit(f"coverage audit: no test directory at {args.tests}")
    result = audit(args.spec, args.tests)
    print_report(result, args.missing_only)
    if args.json:
        result_out = dict(result)
        result_out["missing"] = {s: t for s, t in result["missing"].items()}
        result_out["stale"] = {s: [str(f) for f in fs] for s, fs in result["stale"].items()}
        args.json.write_text(json.dumps(result_out, ensure_ascii=False, indent=1), encoding="utf-8")
    if args.missing_only and result["missing"]:
        sys.exit(1)
    if args.stale_fails and result["stale"]:
        sys.exit(1)


if __name__ == "__main__":
    main()
