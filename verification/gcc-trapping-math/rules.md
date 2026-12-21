# Candidate Rules: Native `-O3` `-fno-trapping-math` Selection (Exploratory / Not Approved by Human)

1. **Exact Emission Gate (`src/k/build_flags.k`)**:
   `-fno-trapping-math` is emitted in `sh_build_cflags` if and only if `style != "msvc"`, `debug == false`, `coverage == false`, `wasi == false`, and `opt_level >= 3`. It is never emitted for MSVC, WASI, debug, coverage, or `-O0..-O2` builds.

2. **IEEE-754 Value Preservation**:
   `-fno-trapping-math` preserves exact IEEE-754 rounding, signed zero (`-0.0` vs `+0.0`), `Inf`, `-Inf`, `NaN`, and subnormal value semantics without enabling reassociation (`-ffast-math`) or finite-math assumptions. It aligns GCC `-O3` with Clang and `rustc` default non-trapping semantics so GCC auto-vectorizes float-compare loops.

3. **Zero Regression on Existing Flag Contracts**:
   Both `verification/gcc-alias/check.k` (6,144 cases) and `verification/windows-lto/check.k` (4,608 cases) must pass unmodified, and 3-platform self-host Stage-2 == Stage-3 bootstrap C/H artifacts must compare byte-for-byte identical.
