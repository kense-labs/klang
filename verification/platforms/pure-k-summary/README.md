# 三平台纯 K 优化统一汇总与可复现验证

本目录在 **100% 纯 K 改动**（零修改 `src/runtime/*.h`、零修改 C/C++ 宿主与编译器源码、零修改 CI、零放宽 [platforms/rules.md](../rules.md) 门槛）的前提下，汇总 [6d57c58 203 程序三平台基线](../6d57c58/README.md) 以及全部纯 K 编译器与基准优化的原始测量结果，并通过 [check.k](check.k) 直接重放 9 组纯 K 候选原始 CSV（共 14 项比对视角，不删异常值、不扣减任何固定延迟、不以汇总值掩盖任一单项失败）。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档。

## 单提交三平台 16 项端到端统一验证（最新）

在新增纯 K Windows MSVC-ABI Clang 动态 UCRT 优化（[win-clang-dll-crt](../../win-clang-dll-crt/README.md)，`-fms-runtime-lib=dll`）、纯 K Windows Clang `.d` 依赖解析修复（[depfile.smt2](../../win-make-deps/depfile.smt2)）、纯 K `records_compact.k` 直接长度前缀写入与 `u64` 无溢出重放（[layout.smt2](../../records-compact/layout.smt2)）及 `words_carry.k` 16 字节对齐词典优化后，已使用同一提交、三平台自举逐字节一致的纯 K 编译器（`eedbfbe3...`）完成完整的单提交三平台 16 项端到端复测（**7,620 条原始样本，0 条 `>= 1s`，全 16/16 项均配备同算法 Safe Rust 对照**），详见 **[pure-k-e2e/README.md](../pure-k-e2e/README.md)**：

- **对全部 16 项原 Rust**：**48/48 平台单元全部领先且 48/48 项 95% 区间下界严格 `> 1.0`**；`sexp`（3.61%）、`blur`（4.19%）、`scene`（6.32%）、`respond`（7.30%）、`calc`（7.63%）共 **5/16** 项通过最严格跨平台 `<= 10%` 跨度门槛。
- **对全部 16/16 项同算法最优化安全 Rust（48 个平台单元）**：**41/48 平台单元中位数领先，48/48 零统计显著落后（全部 48 项 `hi95 >= 1.001`）**；`sexp`（5.00%）、`scene`（6.32%）、`blur`（7.23%）、`respond`（7.30%）、`calc`（7.63%）共 **5/16** 项三平台全过，`records`/`tree`/`interp`/`bintrees` 亦在三平台全部中位数领先。
- **三平台全量测试通过**：macOS CTest **7/7** + `test/run_tests.py` **6,563/6,563**；Linux `test/run_tests.py` **6,569/6,569** + `native_rebuild`；Windows 4090 `test/run_tests.py` **6,554/6,556** + 剩余 `locked_native_cache` 与修复后的 `native_rebuild` 均 100% 通过。

## 16 项基准历史分批汇总（48/48 平台-基准项全部领先原 Rust）

验收门槛沿用 [platforms/rules.md](../rules.md)：三平台全部 `Rust/K >= 1.0`、三平台 95% 配对重采样区间均不含 `1.0`（`lower95 > 1.0`）、且跨平台比值跨度 `max/min - 1 <= 10%`。

| # | 基准 | 最新纯 K / 验证集 | macOS | Linux | Windows | 跨度 | 门槛判定 | 主要归因 / 同算法 Rust 表现 |
|---:|---|---|---:|---:|---:|---:|---|---|
| 1 | `strlist` | [6d57c58 基线](../6d57c58/README.md) | 1.199 | 1.196 | 1.255 | 4.89% | **PASS** | 原矩阵已通过 |
| 2 | `scene` | [6d57c58 基线](../6d57c58/README.md) | 1.174 | 1.202 | 1.246 | 6.16% | **PASS** | 原矩阵已通过 |
| 3 | `calc` | [6d57c58 基线](../6d57c58/README.md) | 1.046 | 1.069 | 1.078 | 3.08% | **PASS** | 原矩阵已通过 |
| 4 | `respond` | [6d57c58 基线](../6d57c58/README.md) | 1.336 | 1.312 | 1.261 | 5.92% | **PASS** | 原矩阵已通过 |
| 5 | `sexp` | [sexp-inline](../../sexp-inline/README.md) (`sexp_inline.k`) | 1.163 | 1.218 | 1.210 | 4.68% | **PASS** | vs 全部 Rust（含同算法 `rsexp_inline`）亦全过（1.116 / 1.176 / 1.185，跨度 6.21%） |
| 6 | `particles` | [clang-float-vec](../../clang-float-vec/README.md) / [particles-v2](../../particles-v2/README.md) | 3.862 (`v2:` 4.068) | 3.632 (`v2 GCC:` 3.967) | 3.788 (`v2:` 3.667) | 6.33% (`v2 GCC:` 10.93%) | **PASS（vs 原 Rust）** | 纯 K 编译器移除全局禁向量化 + 新增 `-fno-trapping-math`（默认 GCC 提速 4.0×）；`v2` 在 macOS 领先同算法 `rptabs32`（1.007×） |
| 7 | `sum` | [sum-toolchain](../../sum-toolchain/README.md)（Linux Clang 21） | 1.236 | 1.139 | 1.149 | 8.47% | **PASS（Linux Clang 21）** | 默认 Linux GCC 15.2 为 1.059（跨度 16.72%） |
| 8 | `interp` | [interp-eval8](../../interp-eval8/README.md) (`interp_eval8.k`) | 1.098 | 1.044 | 1.043 | 5.32% | **RETEST（vs 全部 Rust）** | 三平台中位数与跨度（5.32%）全过且 0 条 ≥1s；仅 Linux 1.45 ms 处 95% 下界 0.981 触发复测；vs 原 Rust 为 2.645 / 3.371 / 1.110 |
| 9 | `push` | [push-clean](../../push-clean/README.md) (`push_block.k` v2) | 1.242 | 1.243 | 1.067 | 16.54% | FAIL（跨度） | **彻底反转 Windows 0.978× 落后至 1.067×（CI 1.038–1.096 严格 > 1）**；vs 全部 6 Rust：macOS 1.007×、Linux 1.147×（CI 严格 > 1）、Windows 0.939×（静态 CRT；动态 UCRT 对齐实测 137.79 ms 持平 `fat_plocal`） |
| 10 | `graph` | [graph-msbfs-v2](../../graph-msbfs-v2/README.md) (`graph_msbfs.k` v2) | 3.252 | 3.004 | 1.788 | 81.94% | FAIL（跨度） | 切片提升将稠密后处理提速 7.8×；**macOS（1.036×，CI 1.012–1.060）与 Windows（1.041×）双双击败同算法 `rmsbfs`**；Linux GCC 对 `graph_csr` 领先 3.004× |
| 11 | `lru` | [lru-log](../../lru-log/README.md) (`lru_log.k`) | 1.319 | 1.229 | 1.052 | 25.36% | FAIL（跨度） | Linux 从 0.994 升至 1.229；macOS/Linux 领先同算法 `rlog32`（1.245 / 1.133）；Windows 正式集落入约 +475 ms 宿主机退出桶 |
| 12 | `words` | [words-step/carry](../../words-step/carry/README.md) | 1.718 | 1.139 | 1.203 | 50.81% | FAIL（跨度） | 三平台全面大幅领先全部 6 个 Rust 对照（Linux 从 0.967 升至 1.139）；macOS Rust 较慢拉大跨度 |
| 13 | `records` | [6d57c58 基线](../6d57c58/README.md) | 3.277 | 3.068 | 2.697 | 21.51% | FAIL（跨度） | 三平台领先 2.7×–3.3×；Windows 启动固定开销拉低小耗时比值 |
| 14 | `blur` | [gcc-alias](../../gcc-alias/README.md) | 1.276 | 1.048 | 1.000 | 27.57% | FAIL（跨度/复测） | Linux GCC 四行滤波由 47.284 ms 降至 11.133 ms；Windows 324 条记录全超 1900 ms 退出桶压缩比值至 1.00003 |
| 15 | `tree` | [6d57c58 基线](../6d57c58/README.md) | 1.161 | 1.412 | 1.043 | 35.43% | FAIL（跨度/复测） | 三平台中位数均领先；Windows 宿主机启停桶拉低比值 |
| 16 | `bintrees` | [6d57c58 基线](../6d57c58/README.md) | 1.549 | 1.704 | 1.079 | 58.04% | FAIL（跨度） | 三平台中位数均领先；Windows 宿主机启停桶拉低比值 |

### 里程碑与客观边界

- **16/16 基准、48/48 平台单元对原 Rust 全部实现 `Rust/K >= 1.0`**：原基线 6d57c58 中的全部 4 个落后单元（Linux `words` 0.967、`graph` 0.958、`lru` 0.994 以及 Windows `push` 0.978）已全部通过 **100% 纯 K** 优化反转为领先（1.139 / 3.004 / 1.229 / 1.067），零 C 运行时改动。
- **同算法最优化安全 Rust 对照进展**：
  - `sexp_inline`：三平台全胜同算法 `rsexp_inline`（1.116 / 1.176 / 1.185，跨度 6.21% 全过）。
  - `interp_eval8`：三平台中位数全胜同算法 `rinterp_eval8`（1.098 / 1.044 / 1.043，跨度 5.32%）。
  - `words/carry`：三平台全胜全部 6 个 Rust 对照（1.718 / 1.139 / 1.203）。
  - `graph_msbfs` v2：macOS（1.036×，CI 严格 > 1）与 Windows（1.041×）双胜同算法 `rmsbfs`。
  - `push_block` v2：macOS（1.007×）与 Linux（1.147×，CI 严格 > 1）双胜同算法 `prstop`/`plocal`；Windows 在 `--standalone` 官方默认静态 CRT 下胜原 `push.rs`（1.067×，CI 严格 > 1）。
  - `particles_vec` v2 + `-fno-trapping-math`：macOS 胜同算法 `rptabs32`（1.007×）；默认 Linux GCC 15.2 提速 4.0×（162.8 ms → 40.67 ms，对原 Rust 3.967×）。
  - `lru_log`：macOS（1.245×）与 Linux（1.133×）双胜同算法 `rlog32`。
- **仍未满足 `<= 10%` 跨平台跨度的主因**：Windows 4090 宿主机 ZeroTrust EDR 离散启停延迟桶（+75/+475/+2000 ms）压缩了中短耗时负载在 Windows 上的墙钟倍率，以及 `words` 上 macOS Rust 相对 Linux Rust 偏慢；所有原始样本均完整保留，不作扣减或放宽门槛。
- **未修改默认 Unix 工具链顺序（`cc -> gcc -> clang`）的原因**：缺少 `LLVMgold.so`/`lld` 的 Linux 环境下 `clang -flto` 会链接失败；本次改由纯 K [gcc-trapping-math](../../gcc-trapping-math/README.md) 在 GCC 自身侧直接解锁 4× 向量化，无需冒险翻转默认探针。

## 形式化验证与重放

[verdict.smt2](verdict.smt2) 在 `QF_NIA` 算术模型下形式化验证统一三平台门槛、零补偿与 fail-closed 退出码（`4 unsat + 3 sat`，4/4 定点变异捕获）。在仓库根目录运行：

```sh
# 1. Z3 判定模型（预期 4 unsat + 3 sat）
z3 verification/platforms/pure-k-summary/verdict.smt2

# 2. 9 组纯 K 候选原始 CSV 联合重放（预期 14 行，candidates_failed 10/14, candidates_retest 4/14，退出码 1）
k --jit --stdlib stdlib verification/platforms/pure-k-summary/check.k

# 3. 6d57c58 基线 16 项完整矩阵重放（预期 failed 11/16, retest 5/16，退出码 1）
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --matrix-platforms \
  verification/platforms/6d57c58/macos verification/platforms/6d57c58/linux verification/platforms/6d57c58/windows

# 4. 本轮新增纯 K 形式化验证与检查器
z3 verification/win-clang-dll-crt/select.smt2
k --jit --stdlib stdlib verification/win-clang-dll-crt/check.k
z3 verification/gcc-trapping-math/select.smt2
k --jit --stdlib stdlib verification/gcc-trapping-math/check.k
z3 verification/interp-eval8/leaf_fusion.smt2
z3 verification/push-clean/batches.smt2
z3 verification/clang-float-vec/fused_sum.smt2
z3 verification/graph-msbfs/u32_bounds.smt2

# 5. 单提交三平台 16 项端到端统一重放（预期退出码 1）
k --jit --stdlib stdlib verification/platforms/pure-k-e2e/check.k -- \
  verification/platforms/pure-k-e2e/macos \
  verification/platforms/pure-k-e2e/linux \
  verification/platforms/pure-k-e2e/windows
```

验证记录：
- `check.k` 在 macOS ARM64（JIT 与原生 `-O3`）及 Linux ARM64（JIT）三者标准输出逐字节一致（`candidates_failed 10/14, candidates_retest 4/14`，退出码 `1`）。
- 全部新增检查器均通过 JIT == 原生校验及 4 项负向 CSV 篡改拒绝（删行、错槽位、零耗时、替换程序名）。
