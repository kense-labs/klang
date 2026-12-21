# Grouped append with stable references

The [pure K candidate](../../bench/klang/push_write.k) still pushes each record exactly once and retains a typed reference on each group's first push. It evaluates the remainder by 97 once per group and advances a counter for subsequent lanes. The original grouped reader remains unchanged.

Run `z3 verification/push-write/step.smt2`. Expected answers are unsat, unsat, unsat and sat. The last query reaches a wrap inside a short final group. The bounds cover 0 through 64 million items. Every group begins at the previous end, and each lane occupies one consecutive index. With the same initial seed and exactly one xs_next per lane, induction on those indices gives the same random state and hence the same key. This relies on successful appends preserving earlier references. See the [packing verification](../push/README.md).

A separate native K differential check compared every key, value, saved first value and final random state against scalar generation for lengths 0–513, 6207, 6208, 6209, one million, 16 million and 64 million. It passed on Apple M6. A screening run compared per-lane remainder, one conditional subtraction and the rolling counter. The counter had the lowest median. No existing candidate was removed.

## Reproduction

From the repository root, build the two programs as in [the medium runner guide](../../bench/diagnostics/run-medium.md). Supply the original local.rs, ppush.rs and plocal.rs comparison sources in RUST_DIR. The [manifest](../../bench/diagnostics/push-write-inputs.csv) pins each sized source. The runner checks all 12 binaries before timing 36 rounds.

```sh
"$dir/run" "$dir/write" "$k" --push-write "$RUST_DIR"
"$dir/check" "$dir/write/partial.csv" --push-write
```

On macOS ARM64 with Apple Clang 21 and rustc 1.100.0, [432 measurements](macos.csv) yielded medians of 37.029 ms for push_write.k, 42.267 ms for push_grouped.k and 41.368 ms for the fastest Rust candidate, fat/plocal.rs. Rust/K was 1.117 with paired interval [1.079, 1.186]. This run used --blocking with a 300 s outer timeout during Linux compilation. It is a separate comparison and does not replace any rows of the original 16-case suite.

| Platform | Fastest K ms | Fastest Rust ms | Rust/K | 95% interval |
|---|---:|---:|---:|---:|
| [macOS](macos.csv) | 37.029 | 41.368 | 1.117 | 1.079–1.186 |
| [Linux](linux.csv) | 27.904 | 32.610 | 1.169 | 1.146–1.176 |
| [Windows](windows.csv) | 131.473 | 126.470 | 0.962 | 0.933–0.997 |

In all three 36-round runs the fastest K program was push_write.k and the fastest Rust program was fat/plocal.rs. Windows used Clang 22 with LLD and the default wait. Linux used GCC 15.2 and --blocking. These separate trials use the toolchains of the [three-platform comparison](../platforms/688aff5/README.md). The relative spread is 21.5%. Keep the implementation as a candidate. The Windows result and spread fail acceptance.
