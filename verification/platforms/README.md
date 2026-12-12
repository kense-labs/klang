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

## Cross-run review

From the repository root run the following command to reproduce [the 16 historical rows](history.csv).

```sh
build/k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --history verification
```

The command uses a fixed choice of archived files, restarts paired resampling with seed 3419 for each platform and case, and selects the fastest K and Rust medians independently. It reuses the normal roster, rotation, output digest and threshold checks. Each of the 16 printed rows matched the previous verifier run separately for that workload. The original three-platform replay also produced byte-identical output. Duplicate platform samples and a changed output digest were rejected.

The archive contains different compiler builds, host loads and observation dates. Use this report to prioritize work. Release acceptance still requires measuring the current build with the same full roster and inputs on all three platforms. A timing CSV alone cannot attest to those conditions.

|Workload|Directory under verification|Selection|
|---|---|---|
|sum|sum-toolchain/repeat|Default GCC on Linux|
|push|push-matched|All three rebuilt files with the -repeat suffix, Windows dynamic runtime|
|strlist|strlist-offsets|Seven programs|
|records|records-layout|Compact candidate included|
|tree|tree-leaf|Matched Rust controls|
|interp|platforms/688aff5|Only interp rows of the original matrix|
|graph|graph-51|Default GCC on Linux|
|words|words-step|Both packed variants and matched Rust|
|particles|platforms/688aff5|Only particles rows of the original matrix|
|sexp|sexp-matched|Matched traversal order|
|lru|lru-window|Rolling window included|
|scene|scene|Both update candidates|
|calc|calc-table/repeat|Rebuild|
|bintrees|bintrees|Matched bottom expansion|
|respond|respond-reuse|Both streaming variants|
|blur|gcc-alias|Default GCC on Linux|

The snapshot returns exit code 1. Five workloads pass all three tests. Of the eleven failures, seven have at least one interval containing 1. The interp ratio is affected by Windows process delays. Short diagnostic runs without output digests, including newer graph, push and particle candidates, are excluded. For the two extracted cases the verifier checks the original header and file length and validates only the selected measurements. It cannot infer the state of any unrelated rows.

## Combined matrix

The [combined runner](../../bench/diagnostics/run-medium.md#三平台统一复测) uses the 16 rosters from the history table in one invocation per platform. It pins [133 source files](matrix-inputs.csv), including the two shared modules, after sizing. Run the checker with `--matrix-platforms MAC_DIR LINUX_DIR WINDOWS_DIR`. Each run has 203 builds and 7713 timed rows. The older `--platforms` command retains its 5880-row input format.

As a compatibility test, concatenating the existing historical rows by workload in roster order reproduced history.csv byte for byte. That test does not establish a common build or timing session. Synthetic inputs passed at exactly 10% spread and failed just above it. Three median ties with distinct timing rows triggered retest status. Missing rows, changed output hashes, wrong slots, a copied single workload, a changed source manifest and mixed wait modes were rejected.

The [first combined run](6d57c58/README.md) covers all 23,139 measurements and includes per-platform rankings and confidence intervals.
