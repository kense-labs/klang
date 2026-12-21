# Windows Clang LTO

Clang 22.1.8 on Windows x64 rejected the original native link with "LTO requires -fuse-ld=lld". With clang and lld-link on PATH and K_CC=clang, this command now selects LLD once without environment overrides to the Clang driver.

```bat
k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto -v -o sum.exe bench\klang\sum.k
sum.exe
```

The executable printed 4000000 and 15987891712. The driver emitted -O3 -flto -march=native and -fuse-ld=lld. Discovery still depends on PATH. Explicit extra flags supplied by callers are outside the automatic selection model.

* Run `z3 verification/windows-lto/link.smt2`. The Boolean model checks the new probe and linker decision against the previous coverage and instrumentation behavior plus effective native Clang LTO. Expected answers are unsat and sat.
* Run `k --jit --stdlib stdlib verification/windows-lto/check.k`. The real K argument builder passed 4608 combinations on Windows x64 and macOS ARM64. This covers both optimization levels 2 and 3, all 256 flag masks, three host IDs and three compiler configurations. It counts automatic linker flags and checks incremental link policy. It does not invoke a linker for every combination.

## Windows x64 observations

The d9c19d1 Release core passed 6/6 CTest cases. The standalone Debug Cordis test tree passed 8/8 against that core. A separate mock DAP test had passed before the centralized argument change. Real LLDB launch remains unresolved as described in [Windows tools](../windows-tools/README.md).

Windows 11 x64, Xeon w5-2445, Clang 22.1.8 with LLD and rustc 1.98.1. Both single-case portable blur runs have 7 programs and 35 measured rounds. K and Rust medians below include process launch. The portable roster does not contain the extra Rust four-row candidate.

| Run | K blur_four ms | Rust fat blur_index ms | Rust/K | Paired interval |
|---|---:|---:|---:|---:|
| Earlier compiler with manual LLD and concurrent builds | 2122.357 | 2120.578 | 0.999 | 0.995–1.002 |
| d9c19d1 automatic LLD after builds | 92.054 | 93.416 | 1.015 | 0.978–1.028 |

The difference between runs is unexplained. Host load and invocation environments differed. Neither interval establishes a winner. The first run used the pre-centralization compiler and a process-local Clang driver override adding -fuse-ld=lld. Both CSV files passed replay on Windows x64 and macOS ARM64.

```sh
for name in blur blur-override; do
    build/k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- "verification/windows-lto/$name.csv" --portable --only blur
done
```
