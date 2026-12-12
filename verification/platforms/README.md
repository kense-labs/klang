# Three-platform acceptance

Use the same expanded roster on native macOS, Linux and Windows. Compare the generated inputs.csv byte for byte and record toolchains, hardware, load and process wait mode. The profile name --linux-ffd7a64 identifies the frozen roster, not a platform detector.

```sh
build/k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --platforms mac.csv linux.csv windows.csv
```

Each input is a complete 5880-row CSV, including the exact rotation, candidate names, sizes and expected output digests. The verifier rejects duplicate files and computes the fastest median for each language independently on each platform. All candidates share each paired resampling draw. Each replay starts with seed 3419, as in single-platform mode.

* A ratio below one on any platform fails the workload.
* Spread is max(Rust/K) divided by min(Rust/K), minus one. The comparison uses the quotient before subtraction, with 1.10 included. This is relative spread, not a difference in percentage points. A spread above the limit fails even if K is faster on all platforms.
* A 95% paired interval touching or crossing one flags a retest, including when the workload fails another condition. Counts can overlap.
* Exit 0 requires all 16 cases to pass without retests. Exit 3 means only retests remain. A failing comparison or invalid measurement returns 1. Unreadable or duplicate inputs return 2. The CSV cannot authenticate the machine that produced it.

Run `z3 verification/platforms/check.smt2` for unsat, sat, sat. The real-number model checks equivalence to all six directed pairwise comparisons, reachability at the boundary and spread failure without a median loss. It excludes floating-point rounding and the statistical validity of the sampling method.

Synthetic replays preserved the historical roster and set each language's times to constants. With (K,Rust) pairs (10,20), (20,42), (10,22), the checker returned 0. Replacing the last pair with (10,23) failed all cases. Pairs (10,10), (100,107), (100,101) requested 16 retests. Replacing (10,10) with (100,99) failed all cases. Duplicate files and a changed output digest were rejected.
