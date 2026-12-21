# Medium benchmark rotations

[Rule](rules.md) and [exhaustive K check](check.k) cover all 48 roster sizes. Run `build/k --jit --stdlib stdlib verification/medium-rotation/check.k` from the repository root. Expected output is 48202 recorded positions. Swapping elements in Fisher–Yates preserves the permutation. Every fixed permutation therefore inherits the index schedule's per-round and per-slot uniqueness.

At count 2, round −3 and slot 0, the prior numerator was negative. Adding two more multiples of count makes it nonnegative without changing the rotation for count ≥ 3. At count 29, 58 rounds are needed. The earlier verifier limit was 56. The 16 measured workloads had neither size. The full measurement ran with the prior offset formula. The exhaustive check confirms identical indices for every roster used. The revised runner also passed a 90-row sum run.

An external CBMC 6.11.0 model used symbolic 32-bit counts 1 through 48, arbitrary distinct slots or rounds within one rotation, and arbitrary iterations including the three warmups. With signed and unsigned overflow checks, 29 checks passed. A separate witness run under dmoka bmc-run.sh reached count 2 at the first warmup, the final iteration at 58 rounds and the final rotation position at count 48.

Negative tests rejected the earlier 4703-row file under the expanded profile, simultaneous historical and expanded flags, a changed rslice.rs and a missing revlink.rs. Linux ARM64 and macOS ARM64 replays matched for the historical and expanded results. Roster validation does not authenticate timing values or establish hardware provenance.
