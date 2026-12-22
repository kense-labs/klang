# Independent verification of the K standard library

On 2026-12-22 a macOS arm64 Apple M6 host ran a Release build based on
ed27e19 with the batch verifier. Each invocation used a fresh K_HOME,
the builtin solver, the existing frozen locks and disabled proof caching.
Other tests ran on the same machine during these measurements.

| Mode | Processes running K | Median wall time | Median child CPU time |
| --- | ---: | ---: | ---: |
| Serial | 134 | 14,447.59 ms | 12,981.22 ms |
| Batch | 1 | 217.36 ms | 195.90 ms |

The [six samples](stdlib-macos-arm64.jsonl) are ordered by execution.
Wall time covers the Python driver and child processes using perf_counter.
CPU time sums user and system time from RUSAGE_CHILDREN deltas.
Run three pairs, reversing order on the second pair. Compare reports
separately to exclude the extra serial pass from timings.

```sh
python3 -B test/stdlib_verify_gate.py --serial build/k
python3 -B test/stdlib_verify_gate.py build/k
python3 -B test/stdlib_verify_gate.py --compare build/k
```

All 134 paired JSON reports matched, covering 468 obligations with zero
counterexamples, vacuous proofs, weak specifications or unknown results.
The measured speedup applies to this multi-prefix gate. Single-contract
cache hits, normal builds, TLC and Z3 have separate costs.
