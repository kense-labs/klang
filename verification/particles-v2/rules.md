# Candidate Rules: `particles_vec.k` v2 (Slice BCE + Fused Checksum + `-fno-trapping-math`) (Exploratory / Not Approved by Human)

1. **Bit-Exact IEEE-754 & Fused-Sum Equivalence**:
   `bench/klang/particles_vec.k` must produce bit-identical particle positions, velocities, and checksums to `bench/klang/particles_scalar.k` across all tile-aligned and non-aligned lengths (`N = 0..65, 1000003`), backed by `verification/clang-float-vec/float_zero_vec.smt2` (IEEE-754 `QF_FPBV`) and `verification/clang-float-vec/fused_sum.smt2` (64-bit wrapping addition `QF_BV`).

2. **Three-Platform + Default Linux GCC Measurement**:
   30 formal rotated rounds at `N = 1,000,000` using `--offline --standalone -O3 --cpu=native --lto` on macOS Clang 21, Linux default GCC 15.2 (now auto-vectorized via `-fno-trapping-math`), Linux Clang 21, and Windows 4090 Clang 22 against both `particles_scalar.rs` and matched `rptabs32.rs` (Fat & Thin LTO). Zero sample deletion or latency adjustment.
