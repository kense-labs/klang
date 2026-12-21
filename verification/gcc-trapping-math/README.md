# 原生 `-O3` 下 GCC 非陷阱浮点语义标志（`-fno-trapping-math`）

[参数生成器](../../src/k/build_flags.k)在非 MSVC、非 WASI、非调试/覆盖率的 `-O3` 构建中显式传递 `-fno-trapping-math`。该标志保留完整的 IEEE-754 舍入、有符号零（`±0.0`）、`±Inf`、`NaN` 及次正规数数值语义（不启用 `-ffast-math` 或重结合），仅与 Clang 和 `rustc` 的默认行为对齐，告知 GCC 浮点运算不触发用户可见的硬件陷阱异常，从而解除 GCC 15.2 在 Linux ARM64 上对浮点比较循环（如 `particles_vec.k` 的 `y[i] < 0.0`）的向量化阻断。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档。

## 正确性与回归验证

- **Z3 形式化模型**（[select.smt2](select.smt2)）：`QF_LIA` 验证 `-fno-trapping-math` 发射条件与规格严格等价且对 MSVC / WASI / debug / coverage / `-O0..-O2` 恒为假（`2 unsat + 3 sat` 覆盖检查）；4 项定点变异（放宽 `!wasi`、`opt >= 2`、MSVC 放行、忽略 coverage）全部返回 `sat` 被捕获。
- **穷举实现检查**（[check.k](check.k)）：遍历 4 类工具链 × 4 优化等级 × 512 标志掩码共 **8,192 例**，验证标志出现次数与紧邻 `-O3` 位置，JIT 与原生 `-O3` 输出逐字节一致。
- **既有契约零回归**：[gcc-alias/check.k](../gcc-alias/check.k)（6,144 例）与 [windows-lto/check.k](../windows-lto/check.k)（4,608 例）未作任何修改全部通过。
- **三平台自举逐字节一致**：macOS ARM64、Linux ARM64（GCC 15.2）、Windows 4090 x64 三平台 Stage-2 == Stage-3 自举产物逐字节相同：
  - `bootstrap/k_selfhost.c` SHA-256：`69a67c3341e6ad5e45f9520d435f9a76c98895f3caca6e473d0a5d66ff4b4f7a`
  - `bootstrap/k_selfhost.h` SHA-256：`bbe2f4b9263a8ead59e2fb52f62c07ef9d162f6318783496adcbb356cb8f462c`
- **全量回归与 IEEE-754 位级校验**：macOS CTest **7/7 通过**，全量 `test/run_tests.py`（6,563 项）全部通过；Linux GCC 15.2 下 8 组 IEEE-754 边界输入（`0.0`、`-0.0`、`±0.0625`、`±1e-38`、`±Inf`、`NaN`）在 TinyCC JIT、GCC `-O0` 与 GCC `-O3 --cpu=native --lto -fno-trapping-math` 下 32 位比特模式逐比特一致。
- **Linux GCC 15.2 向量化收益**：`particles_vec.k`（`N = 1,000,000`）在默认 Linux GCC 15.2 下由 162.8 ms 降至 **40.667 ms**（**4.0× 提速**，详见 [particles-v2](../particles-v2/README.md)），对原 Rust 领先 **3.967×**。

```sh
z3 verification/gcc-trapping-math/select.smt2
k --jit --stdlib stdlib verification/gcc-trapping-math/check.k
k --jit --stdlib stdlib verification/gcc-alias/check.k
k --jit --stdlib stdlib verification/windows-lto/check.k
```
