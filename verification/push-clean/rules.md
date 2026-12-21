# Candidate Rules: Pure-K Full-Batch `push_block` & 3-Platform Verification (Exploratory / Not Approved by Human)

1. **Exact Sequence Equivalence (`batches.smt2`)**:
   For every `N >= 0` and every element index `i` in `0..N`, splitting `N` into `full = N / 64` full 64-item batches plus one tail `rem = N - full * 64`, advancing `base` by `(base + 64) mod 97` per batch, and splitting each batch at `stop = min(count, 97 - base)` produces the exact same `(i % 97)` upper 7-bit field, the exact same `marks` pointers at indices `0, 64, 128, ...`, and the exact same `(items.len, marks.len, total, mt)` outputs as `bench/klang/push.k`.

2. **Three-Platform Benchmark Discipline**:
   30 formal rotated rounds across macOS ARM64, Linux ARM64 (GCC 15.2), and Windows x64 (4090 Clang 22) at `N = 16,000,000` against both original Rust (`push.rs`) and matched safe Rust controls (`prstop.rs`, `plocal.rs`) with Fat and Thin LTO (`-C opt-level=3 -C target-cpu=native -C codegen-units=1 -C panic=abort`). Zero outlier deletion, zero fixed-latency subtraction, SHA-256 input verification before building.

3. **Fail-Closed Checker**:
   `check.k` must produce byte-identical output under JIT and native `-O3` compilation and reject deleted rows, wrong slots, zero/non-positive durations, and renamed programs with exit code 2.
