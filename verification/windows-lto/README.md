# Windows Clang LTO

Clang 22.1.8 on Windows x64 rejected the original native link with "LTO requires -fuse-ld=lld". With clang and lld-link on PATH and K_CC=clang, this command now selects LLD once without environment overrides to the Clang driver.

```bat
k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto -v -o sum.exe bench\klang\sum.k
sum.exe
```

The executable printed 4000000 and 15987891712. The driver emitted -O3 -flto -march=native and -fuse-ld=lld. Discovery still depends on PATH. Explicit extra flags supplied by callers are outside the automatic selection model.

* Run `z3 verification/windows-lto/link.smt2`. The Boolean model checks the new probe and linker decision against the previous coverage and instrumentation behavior plus effective native Clang LTO. Expected answers are unsat and sat.
* Run `k --jit --stdlib stdlib verification/windows-lto/check.k`. The real K argument builder passed 4608 combinations on Windows x64 and macOS ARM64. This covers both optimization levels 2 and 3, all 256 flag masks, three host IDs and three compiler configurations. It counts automatic linker flags and checks incremental link policy. It does not invoke a linker for every combination.
