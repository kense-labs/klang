# Optional blocking wait

Run `build/k --jit --stdlib stdlib verification/medium-blocking/check.k` from the repository root. The [model](check.k) enumerates 1024 assignments of two options, five stage failure flags and three digest mismatch flags. Only two assignments publish results. Each stage represents the conjunction of its child successes. Warmup and measurement both use phase 3. The [frozen rule](rules.md) assumes an external deadline.

An equivalent external CBMC 6.11.0 harness with nondeterministic booleans, unwind 6 and unwinding assertions passed all three checks. The dmoka bmc-run witness pass reached all four cases (default success, blocking success, late blocking failure and check-only success). These models cover control flow. They do not verify OS scheduling, file I/O or the K compiler.

On Linux ARM64, check-only with blocking produced neither wait-mode.txt nor partial.csv. A substitute sum program returned correct output once, then either exited 7 or emitted wrong output. Both runs stopped after preflight with the mode marker and no partial.csv. Default sum completed 90 records without a marker.

Blocking samples used the [ffd7a64 profile](../../bench/diagnostics/linux-ffd7a64.md), GCC 15.2 and rustc 1.100.1 with a 240 s outer timeout per case. Replay from the root with the same verifier on Linux or macOS ARM64.

```sh
for case_name in sum blur; do
    build/k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- "verification/medium-blocking/$case_name.csv" --linux-ffd7a64 --only "$case_name"
done
```

| Case | Rows | K median ms | Rust median ms | Rust / K |
|---|---:|---:|---:|---:|
| sum | 90 | 31.946 | 33.529 | 1.050 |
| blur | 324 | 14.567 | 13.662 | 0.938 |

These separate runs include process launch overhead. They cannot establish the effect of changing wait mode or replace the full suite.
