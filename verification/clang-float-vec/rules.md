# Candidate Rules: Remove Blanket `#pragma clang loop vectorize(disable)` on Float-Zero Comparisons (Exploratory / Not Approved by Human)

1. **Loop Header Emission Invariance (`src/k/compiler/cg_body.k:cg_begin_loop_header`)**:
   For every loop body (with or without a float comparison against `0.0`) and every loop header form (`forhead.len == 0` vs non-empty `forhead`), `cg_begin_loop_header` emits zero `#pragma clang loop vectorize(disable)` directives, preserves the exact loop header (`for (;;) {` when `forhead.len == 0`, else `forhead`), and increments indentation by 1.

2. **IEEE-754 Binary32 Zero-Comparison Equivalence (`fp-contract=off`)**:
   Under K's generated `#pragma clang fp contract(off)` (IEEE-754 round-to-nearest-even without FMA contraction), for every binary32 value `x` (including `+0.0`, `-0.0`, subnormals, `±Inf`, and `NaN`), `x < +0.0` is equivalent to `x < -0.0` (and `x <= +0.0` to `x <= -0.0`), and `-0.0 < 0.0` is false while negative subnormals satisfy `x < 0.0`.

3. **Independent-Lane Vectorization Bit-Equivalence**:
   For any independent SoA particle lanes `(y_k, v_k)` updated without cross-lane dependence under IEEE-754 RNE (`fp-contract=off`), evaluating `v' = v - 0.0625`, `y' = y + v'`, `bounce = y' < 0.0`, `y'' = if bounce { 0.0 - y' } else { y' }`, `v'' = if bounce { 0.0 - v' * 0.5 } else { v' }` lane-wise in SIMD produces bit-for-bit identical binary32 outputs to scalar sequential evaluation for all binary32 inputs.

4. **Known Scope Limits**:
   This model proves the loop-header emission change and IEEE-754 lane-level arithmetic equivalence; it does not formally verify Clang/LLVM's backend auto-vectorizer or GCC's backend optimizer. Non-particles codegen is separately checked via Stage-2==Stage-3 self-host byte identity, full CTest + `test/run_tests.py`, and binary SHA-256 comparison across unaffected matrix benchmarks.
