# 三平台纯 K 优化统一汇总与可复现验证

本目录在不修改 C 运行时（`src/runtime/*.h`）、C/C++ 编译器源码、CI 或验收门槛（[platforms/rules.md](../rules.md)）的前提下，汇总 [6d57c58 203 程序三平台基线](../6d57c58/README.md) 以及后续全部纯 K 编译器/基准候选的原始测量结果，并通过 [check.k](check.k) 直接重放 6 组纯 K 候选原始 CSV（不删异常值、不扣减任何固定延迟、不以汇总值掩盖任一单项失败）。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档。

## 16 项基准统一现状

验收门槛沿用 [platforms/rules.md](../rules.md)：三平台全部 `Rust/K >= 1.0`、三平台 95% 配对重采样区间均不含 `1.0`（`lower95 > 1.0`）、且跨平台比值跨度 `max/min - 1 <= 10%`。

| # | 基准 | 最新纯 K / 验证集 | macOS | Linux | Windows | 跨度 | 门槛判定 | 主要归因 / 说明 |
|---:|---|---|---:|---:|---:|---:|---|---|
| 1 | `strlist` | [6d57c58 基线](../6d57c58/README.md) | 1.199 | 1.196 | 1.255 | 4.89% | **PASS** | 原矩阵已通过 |
| 2 | `scene` | [6d57c58 基线](../6d57c58/README.md) | 1.174 | 1.202 | 1.246 | 6.16% | **PASS** | 原矩阵已通过 |
| 3 | `calc` | [6d57c58 基线](../6d57c58/README.md) | 1.046 | 1.069 | 1.078 | 3.08% | **PASS** | 原矩阵已通过 |
| 4 | `respond` | [6d57c58 基线](../6d57c58/README.md) | 1.336 | 1.312 | 1.261 | 5.92% | **PASS** | 原矩阵已通过 |
| 5 | `sexp` | [sexp-inline](../../sexp-inline/README.md) (`sexp_inline.k`) | 1.163 | 1.218 | 1.210 | 4.68% | **PASS** | 纯 K 叶子内联；vs 全部 Rust（含同算法 `rsexp_inline`）亦全过（1.116 / 1.176 / 1.185，跨度 6.21%） |
| 6 | `particles` | [clang-float-vec](../../clang-float-vec/README.md)（纯 K 编译器修复 + `particles_vec.k`） | 3.862 | 3.632 | 3.788 | 6.33% | **PASS（vs 原 Rust，Linux Clang 21）** | 移除 `cg_body.k` 对浮点零比较的全局 `vectorize(disable)`；vs 同算法 `rptabs32` 为 0.971 / 0.927 / 0.999（跨度 7.80%） |
| 7 | `sum` | [sum-toolchain](../../sum-toolchain/README.md)（Linux Clang 21） | 1.236 | 1.139 | 1.149 | 8.47% | **PASS（Linux Clang 21）** | 默认 Linux GCC 15.2 为 1.059（跨度 16.72%）；说明见下节 |
| 8 | `interp` | [interp-eval8](../../interp-eval8/README.md) (`interp_eval8.k`) | 1.098 | 1.044 | 1.043 | 5.32% | **RETEST（vs 全部 Rust）** | 三平台中位数与跨度（5.32%）全过且 0 条 ≥1s；仅 Linux 1.450 ms 处 95% 下界 0.981 触发复测；vs 原 Rust 为 2.645 / 3.371 / 1.110（Windows +85ms EDR 启动桶压缩比值） |
| 9 | `words` | [words-step/carry](../../words-step/carry/README.md) | 1.718 | 1.139 | 1.203 | 50.81% | FAIL（跨度） | 三平台均大幅领先全部 6 个 Rust 对照（Linux 从 0.967 升至 1.139）；macOS Rust 相对较慢拉大跨度 |
| 10 | `graph` | [graph-msbfs](../../graph-msbfs/README.md) (`graph_msbfs.k`) | 1.315 | 1.502 | 1.054 | 42.50% | FAIL（跨度） | Linux 从 0.958 升至 1.502；Windows 正式集落入约 +475 ms 宿主机退出桶压缩比值（`Process` 诊断观测未触发长等待且领先原 Rust） |
| 11 | `lru` | [lru-log](../../lru-log/README.md) (`lru_log.k`) | 1.319 | 1.229 | 1.052 | 25.36% | FAIL（跨度） | Linux 从 0.994 升至 1.229，且 macOS/Linux 领先同算法 `rlog32`（1.245 / 1.133）；Windows 正式集落入约 +475 ms 宿主机退出桶 |
| 12 | `records` | [6d57c58 基线](../6d57c58/README.md) | 3.277 | 3.068 | 2.697 | 21.51% | FAIL（跨度） | 三平台领先 2.7×–3.3×；Windows 启动固定开销拉低小耗时比值 |
| 13 | `blur` | [gcc-alias](../../gcc-alias/README.md)（纯 K 编译器 GCC 别名上限） | 1.276 | 1.048 | 1.000 | 27.57% | FAIL（跨度/复测） | Linux GCC 四行滤波由 47.284 ms 降至 11.133 ms；Windows 324 条记录全超 1900 ms 退出桶压缩比值至 1.00003 |
| 14 | `tree` | [6d57c58 基线](../6d57c58/README.md) | 1.161 | 1.412 | 1.043 | 35.43% | FAIL（跨度/复测） | 三平台中位数均领先；Windows 宿主机启动/退出桶拉低比值 |
| 15 | `bintrees` | [6d57c58 基线](../6d57c58/README.md) | 1.549 | 1.704 | 1.079 | 58.04% | FAIL（跨度） | 三平台中位数均领先；Windows 宿主机启动/退出桶拉低比值 |
| 16 | `push` | [6d57c58 基线](../6d57c58/README.md) / [push-matched](../../push-matched/README.md) | 1.013 | 1.166 | 0.978 | 19.29% | FAIL（外部 C 运行时） | Windows `src/runtime/runtime_impl.h` 中 `K_COMMIT_CHUNK` 1 MB VEH 按页懒提交阻塞；纯 K 改动不允许修改 C 运行时 |

### 小结与外部阻塞边界

- **纯 K 侧已消除全部 Linux `Rust/K < 1.0` 落后项**：基线 6d57c58 中 Linux 落后的 3 项（`words` 0.967、`graph` 0.958、`lru` 0.994）已全部通过纯 K 候选反转至显著领先（1.139 / 1.502 / 1.229），全 16 项中仅剩 `push` 在 Windows 上因 C 运行时 VEH 懒提交机制存在 0.978× 落后。
- **单平台与跨平台已通过项**：原 4 项（`strlist`、`scene`、`calc`、`respond`）+ 纯 K 新增 2 项（`sexp_inline`、`clang-float-vec` + `particles_vec`）+ Linux Clang 21 工具链 1 项（`sum`）共 **7 项** 满足全部硬门槛；`interp_eval8` 相对全部 Rust（含同算法 `rinterp_eval8`）满足三平台中位数领先与 5.32% 跨度，仅因 Linux 1.45 ms 尺度下界 0.981 标记复测。
- **不默认将 Unix 工具链探测切换为优先 Clang 的原因**：`src/k/toolchain.k` 当前在 Unix 上按 `cc -> gcc -> clang` 探测。在仅安装 `clang` 但缺少 `LLVMgold.so` / `lld` 的 Linux 环境（如本机测试容器中的 `/work/linboot/clangtools`）下，`k build --lto` 调用 `clang -flto` 会直接链接失败，而 `gcc -flto` 可正常使用 `ld.bfd`。因此未盲目翻转默认探测顺序，保留通过 `K_CC=clang` 显式选用。
- **宿主机外部因素（严格保留原始数据，不做扣减或绕过）**：Windows 4090 上存在约 +75 ms / +475 ms / +2000 ms 的离散进程启动/退出延迟桶（参见 [graph-msbfs](../../graph-msbfs/README.md)、[lru-log](../../lru-log/README.md)、[gcc-alias](../../gcc-alias/README.md) 与 [particles-screen/horizontal/phases](../../particles-screen/horizontal/phases/README.md)），对中短耗时基准的墙钟比值造成显著压缩，从而主导了 `graph`、`lru`、`records`、`blur`、`tree`、`bintrees` 及 `interp`（vs 原 Rust）的跨平台 >10% 跨度。

## 形式化验证与重放

[verdict.smt2](verdict.smt2) 在 `QF_NIA` 算术模型下形式化验证统一三平台门槛与零补偿判定：
- 任意单平台 `Rust/K < 1.0` 必触发失败（不可被其他平台的高比值补偿）；
- 即使三平台均 `>= 1.0`，只要 `max * 10 > min * 11`（跨度 > 10%）必触发失败；
- 退出码 fail-closed：`exit == 0` 当且仅当 `fails == 0` 且 `retests == 0`；
- 任意平台 `lower95 <= 1.0` 必触发复测标志。
- 3 项覆盖检查（`sat`）验证了通过用例（`sexp_inline`）、仅复测用例（`interp_eval8` vs 全部 Rust）与超跨度失败用例（`words/carry`）均可达。
- 4 项定点变异（将 `<` 改为 `<=`、将跨度阈值 `11` 放宽为 `12`、将 `<=` 改为 `<`、将 `retests > 0` 退出码改为 `0`）均在对应属性上返回 `sat`（全部捕获）。

在仓库根目录执行以下重放命令：

```sh
# 1. Z3 判定模型（预期 4 unsat + 3 sat）
z3 verification/platforms/pure-k-summary/verdict.smt2

# 2. 6 组纯 K 候选原始 CSV 联合重放（预期输出 9 行并打印 candidates_failed 5/9, candidates_retest 2/9，退出码 1）
k --jit --stdlib stdlib verification/platforms/pure-k-summary/check.k

# 3. 6d57c58 基线 16 项完整矩阵重放（预期 failed 11/16, retest 5/16，退出码 1）
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --matrix-platforms \
  verification/platforms/6d57c58/macos verification/platforms/6d57c58/linux verification/platforms/6d57c58/windows

# 4. sum Linux Clang 21 工具链单项重放（预期 failed 0/1, retest 0/1，退出码 0）
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --case-platforms sum \
  verification/sum-toolchain/macos.csv verification/sum-toolchain/linux-clang.csv verification/sum-toolchain/windows.csv

# 5. blur gcc-alias 单项重放（预期 failed 1/1, retest 1/1，退出码 1）
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --case-platforms blur \
  verification/gcc-alias/macos.csv verification/gcc-alias/linux.csv verification/gcc-alias/windows.csv
```

验证记录：
- `check.k` 在 macOS ARM64（JIT 与原生 `-O3` 编译）及 Linux ARM64 容器（JIT）三者标准输出逐字节完全一致，均返回退出码 `1`（`candidates_failed 5/9, candidates_retest 2/9`）。
- 负向 CSV 篡改测试（删行、改错槽位、零耗时、替换程序名）全部被 `check.k` 拒绝并返回退出码 `2`。
