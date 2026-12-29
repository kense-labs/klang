"""Check both self-hosting transitions after a native CMake build of k."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SEED = ROOT / "bootstrap"
FILES = ["k_selfhost.h", "k_selfhost_common.h", *(f"k_selfhost_{i:02}.c" for i in range(8))]


def compare(label, left, right):
    different = [name for name in FILES if (left / name).read_bytes() != (right / name).read_bytes()]
    print(f"{label}: {len(FILES) - len(different)}/{len(FILES)} identical", *different)
    return not different


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path, help="CMake build directory")
    parser.add_argument("--exe", type=Path, help="compiler path for multi-configuration builds")
    parser.add_argument("--update", action="store_true", help="refresh the seed only after convergence")
    args = parser.parse_args()
    stage1 = args.build / "generated/stage1"
    compiler = (args.exe or args.build / "k").resolve()
    with tempfile.TemporaryDirectory() as tmp:
        stage2 = Path(tmp)
        subprocess.run([compiler, "-o", stage2 / "k_selfhost.c", "--split-c", "8",
                        "--standalone", "--header", stage2 / "k_selfhost.h",
                        "--stdlib", "stdlib", "-O2", "src/k/selfhost.k"], cwd=ROOT, check=True)
        stable = compare("stage1 -> stage2", stage1, stage2)
        if stable and args.update:
            for name in FILES:
                if (SEED / name).read_bytes() != (stage1 / name).read_bytes():
                    shutil.copyfile(stage1 / name, SEED / name)
        current = compare("seed -> stage1", SEED, stage1)
        return 0 if stable and current else 1


if __name__ == "__main__":
    raise SystemExit(main())
