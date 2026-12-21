# `particles_vec.k` v2 + 默认 Linux GCC 15.2 自动向量化三平台复测

[bench/klang/particles_vec.k](../../bench/klang/particles_vec.k) 在 `B = 32` 块状 SoA 基础上使用 `tile = ps[base..base + B]` 切片消除 600 万次读写 `K_IDX` 边界检查，并将检验和累加融合进每块写回循环（消除对 24 MB `ps` 数组的第三次遍历）；配合纯 K 编译器新增的 `-fno-trapping-math`（[gcc-trapping-math](../gcc-trapping-math/README.md)），**默认 Linux GCC 15.2 同样触发 16 字节 NEON 自动向量化**（由 162.8 ms 降至 40.667 ms，提速 4.0×）。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档。

## 100 万粒子三平台（含默认 Linux GCC 15.2）正式复测

构建前核对 [inputs.sha256](inputs.sha256) 全部 7 项一致；纯 K `compare.k` 预热 6 轮后正式轮换 30 轮（每批次 180 条、4 批合计 720 条原始样本，0 条删除、0 扣减，每次核对完整输出一致）。

| 平台 / 编译器 | `particles_vec` (ms) | `particles_scalar` (K) | 原最快 Rust | vs 原 Rust | 同算法最快 Rust (`rptabs32`) | vs 全部 Rust（95% 区间） |
|---|---:|---:|---|---:|---|---:|
| [macOS Clang 21](macos.csv) | 40.422 | 144.085 | `fat_particles_scalar` 164.434 | **4.068×** | `fat_rptabs32` 40.691 | **1.007**（0.982–1.044） |
| [Linux 默认 GCC 15.2](linux-gcc.csv) | 40.667 | 143.004 | `thin_particles_scalar` 161.324 | **3.967×** | `fat_rptabs32` 40.126 | 0.987（0.946–1.021） |
| [Linux Clang 21](linux-clang.csv) | 41.812 | 152.547 | `fat_particles_scalar` 174.274 | **4.168×** | `fat_rptabs32` 41.074 | 0.982（0.946–1.058） |
| [Windows 4090 Clang 22](windows.csv) | 130.222 | 255.271 | `fat_particles_scalar` 477.540 | **3.667×** | `fat_rptabs32` 124.772 | 0.958（0.933–0.986） |

- macOS 上 `particles_vec` v2 首次在正式 30 轮中同时领先 `fat_rptabs32` 与 `thin_rptabs32`（**1.007×**）；Linux 默认 GCC 15.2 下领先 `thin_rptabs32`（40.744 ms）并与 `fat_rptabs32`（40.126 ms）持平在 1.3% 内。
- 相对原 Rust，三平台全部领先 **3.67×–4.17×**；使用默认 Linux GCC 15.2 时三平台跨度为 10.93%（较原 `clang-float-vec` 批 6.33% 略受 Windows 4090 本次启动波动影响，原始数据完整保留不做筛选）。

## 形式化验证与重放

- IEEE-754 步进等价：[float_zero_vec.smt2](../clang-float-vec/float_zero_vec.smt2)（`QF_FPBV` `3 unsat + 3 sat`，5/5 变异捕获）。
- 融合累加等价：[fused_sum.smt2](../clang-float-vec/fused_sum.smt2)（`QF_BV` 64 位补码加法结合律与 `N = k*32 + rem` 完备覆盖：`2 unsat + 2 sat`，2/2 变异捕获）。
- 边界差分：对照 `particles_scalar.k` 覆盖 `N = 0, 1, 2, 31, 32, 33, 63, 64, 65, 1000003` 共 10 组用例严格逐字节一致；[check.k](check.k) JIT == 原生且 4/4 CSV 篡改全部拒绝。

```sh
z3 verification/clang-float-vec/float_zero_vec.smt2
z3 verification/clang-float-vec/fused_sum.smt2
for os in macos linux-gcc linux-clang windows; do
    k --jit --stdlib stdlib verification/particles-v2/check.k -- "$os" "verification/particles-v2/$os.csv"
done
```
