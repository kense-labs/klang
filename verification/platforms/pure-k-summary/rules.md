# Candidate Rules: Unified 16-Benchmark Pure-K Consolidation Verifier (Exploratory / Not Approved by Human)

1. **No Aggregate Compensation (`verification/platforms/rules.md`)**:
   A workload passes the unified 3-platform gate if and only if ALL THREE platforms satisfy `Rust/K >= 1.0`, none of the three 95% paired bootstrap intervals contains `1.0` (`lower95 > 1.0`), AND `max(Rust/K) / min(Rust/K) <= 1.10`. Overall pass holds if and only if all 16 workloads pass; no faster workload can compensate for any failed workload.

2. **Exact Raw Sample Preservation & Fail-Closed Exit Codes**:
   All underlying CSV files are replayed directly from raw nanosecond/millisecond samples with zero outlier removal and zero fixed-latency deduction. Any malformed row, deleted row, slot mismatch, zero/non-positive timing, unknown program name, or duplicate platform file exits with error (`exit 2`). Any workload failing `Rust/K < 1.0` or `spread > 10%` produces a non-zero exit (`exit 1`); a clean pass with any interval containing `1.0` exits `3` (retest required).

3. **Explicit Attribution Without Threshold Relaxation**:
   External blockers (Windows 4090 ZeroTrust EDR `+75/+475/+2000 ms` startup/exit buckets; Linux GCC 15 vs Clang 21; Windows C runtime `K_COMMIT_CHUNK` 1 MB VEH lazy commit on `push`) are documented separately and never subtracted from formal timings or used to override a fail verdict.
