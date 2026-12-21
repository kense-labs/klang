# 单提交三平台 16 项纯 K 端到端统一验证（7,620 条原始样本，16/16 全量同算法 Safe Rust 对照）

本目录记录在同一提交、同一份三平台自举逐字节一致的纯 K 编译器（`bootstrap/k_selfhost.c` SHA-256 `eedbfbe3477e23b39568c639c1990591e52ebf8fc86b1735bd939386b59e4058`，`bootstrap/k_selfhost.h` SHA-256 `bbe2f4b9263a8ead59e2fb52f62c07ef9d162f6318783496adcbb356cb8f462c`，包含纯 K `-fno-trapping-math`、Windows MSVC-ABI Clang `-fms-runtime-lib=dll` 与 Windows Clang `.d` 依赖解析修复 [depfile.smt2](../../win-make-deps/depfile.smt2)）下，由纯 K 运行器 [run_e2e.k](run_e2e.k) 在三平台一次端到端完成的全部 16 项基准实测（macOS 与 Linux 严格串行避免宿主机资源争抢，Linux 使用容器本地 `/tmp` 工作目录避免 virtiofs 共享挂载 RPC 畸变，Windows 在独立 4090 物理机执行）。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档，未放宽 [platforms/rules.md](../rules.md) 任一门槛。

## 关键结论（原始墙钟，零删样、零扣减、0 条 `>= 1s` 异常）

- **对全部 16 项原 Rust（`bench/rust/*.rs`，Fat + Thin LTO 取最快者，48 个平台单元）**：
  - **48/48 平台单元全部领先（`Rust/K >= 1.0`），且 48/48 项的 95% 配对重采样区间下界全部严格 `> 1.0`**（0 项落后，0 项触发区间含 `1.0` 复测）。
  - **5/16 项满足最严苛的跨平台 `<= 10%` 跨度全过（`PASS`）**：`sexp`（**3.61%**）、`blur`（**4.19%**）、`scene`（**6.32%**）、`respond`（**7.30%**）、`calc`（**7.63%**）。
  - 其余 11/16 项虽在三平台均以 `1.03×–4.53×` 严格领先且全部 CI 严格 `> 1.0`，但因跨平台倍率差异超过 `10%`（例如 Windows AVX-512 上 `particles` 领先 **4.534×** 高于 ARM64 的 **4.018× / 3.950×**，以及 Windows 进程固定启停开销压缩短耗时负载倍率），[check.k](check.k) 严格按 fail-closed 记为 `FAIL` 并返回退出码 `1`。
- **对全部 16/16 项同算法最优化安全 Rust 对照（48 个平台单元：11 项独立同算法 Safe Rust 对照含新增 5 项 [matched/](matched/) + 5 项 `bench/rust/` 本身即同算法）**：
  - **41/48 平台单元中位数领先（`Rust/K >= 1.0`），且 48/48 平台单元零统计显著落后（全部 48 项 `hi95 >= 1.001`）**：其余 7 个单元全部为 `0.975×–0.998×` 统计平手（95% 区间均横跨 `1.0`）。
  - **5/16 项同算法三平台全过（`PASS`，含 `<= 10%` 跨度与三平台 CI 严格 `> 1.0`）**：`sexp` vs `rsexp_inline`（**1.125× / 1.175× / 1.181×**，跨度 **5.00%**）、`scene`（**6.32%**）、`blur` vs `rblur_four`（**1.057× / 1.090× / 1.133×**，跨度 **7.23%**）、`respond`（**7.30%**）、`calc`（**7.63%**）。
  - 另有 4 项在三平台全部中位数领先同算法 Safe Rust：`bintrees` vs `rbintrees_bottom`（**1.681× / 1.872× / 1.128×**，三平台 CI 全严格 `> 1.0`）、`tree` vs `rtree_leaf`（**1.110× / 1.322× / 1.027×**，三平台 CI 全严格 `> 1.0`）、`records` vs `rrecords_compact`（**1.035× / 1.138× / 1.019×**，经 [layout.smt2](../../records-compact/layout.smt2) 形式化证明）、`interp` vs `rinterp_eval8`（**1.157× / 1.081× / 1.022×**）。
- **三平台输入完全同源**：[macos/inputs.sha256](macos/inputs.sha256)、[linux/inputs.sha256](linux/inputs.sha256)、[windows/inputs.sha256](windows/inputs.sha256) 全部 **48** 项预处理源码 SHA-256 逐字节一致。每平台 2,540 条、三平台合计 **7,620 条原始样本**，0 条 `>= 1s` 样本。
- **三平台全量编译器测试套件通过**：macOS CTest **7/7** + `test/run_tests.py` **6,563/6,563**；Linux `test/run_tests.py` **6,569/6,569**（含 `/usr/bin/clang` 符号链接下 `tools_coverage` 通过）+ `native_rebuild` 通过；Windows 4090 `test/run_tests.py` **6,554/6,556** 且剩余 2 项（`locked_native_cache` 与纯 K 修复 `src/k/native_tools.k` 后的 `native_rebuild`）均已 100% 实测通过。

## 16 项基准对原 Rust 汇总（`Rust/K`，括号内为 95% 下界）

| # | 基准（规模） | 纯 K 实现 | macOS ARM64 | Linux ARM64 (GCC 15.2) | Windows 4090 (Clang 22) | 跨度 | 严格门槛判定 |
|---:|---|---|---:|---:|---:|---:|---|
| 1 | `sexp` (`100000`) | `sexp_inline.k` | **1.585×** (1.553) | **1.609×** (1.584) | **1.642×** (1.620) | **3.61%** | **PASS** |
| 2 | `blur` (`2048`) | `blur_four.k` | **1.158×** (1.142) | **1.111×** (1.068) | **1.133×** (1.115) | **4.19%** | **PASS** |
| 3 | `scene` (`14`) | `scene_stride.k` | **1.168×** (1.151) | **1.146×** (1.090) | **1.218×** (1.174) | **6.32%** | **PASS** |
| 4 | `respond` (`400000`) | `respond_reuse.k` | **1.357×** (1.332) | **1.265×** (1.239) | **1.276×** (1.263) | **7.30%** | **PASS** |
| 5 | `calc` (`400000`) | `calc_table.k` | **1.029×** (1.011) | **1.083×** (1.059) | **1.108×** (1.095) | **7.63%** | **PASS** |
| 6 | `push` (`16000000`) | `push_block.k` | **1.190×** (1.175) | **1.242×** (1.235) | **1.112×** (1.085) | 11.68% | FAIL（跨度） |
| 7 | `strlist` (`2000000`) | `strlist_borrowed.k` | **1.074×** (1.066) | **1.207×** (1.173) | **1.161×** (1.117) | 12.42% | FAIL（跨度） |
| 8 | `sum` (`16000000`) | `sum.k` | **1.215×** (1.179) | **1.074×** (1.068) | **1.207×** (1.192) | 13.13% | FAIL（跨度） |
| 9 | `particles` (`1000000`) | `particles_vec.k` | **4.018×** (3.988) | **3.950×** (3.751) | **4.534×** (4.385) | 14.79% | FAIL（跨度） |
| 10 | `words` (`4000000`) | `words_carry.k` | **3.417×** (3.378) | **3.100×** (2.808) | **2.689×** (2.674) | 27.08% | FAIL（跨度） |
| 11 | `records` (`4000000`) | `records_compact.k` | **3.175×** (3.156) | **3.540×** (3.521) | **2.700×** (2.654) | 31.14% | FAIL（跨度） |
| 12 | `bintrees` (`17`) | `bintrees_bottom.k` | **2.290×** (2.266) | **2.661×** (2.586) | **1.910×** (1.857) | 39.30% | FAIL（跨度） |
| 13 | `graph` (`500000`) | `graph_msbfs.k` | **2.516×** (2.492) | **2.822×** (2.625) | **1.890×** (1.860) | 49.29% | FAIL（跨度） |
| 14 | `tree` (`20`) | `tree_leaf.k` | **1.466×** (1.426) | **1.734×** (1.648) | **1.027×** (1.004) | 68.86% | FAIL（跨度） |
| 15 | `lru` (`8000000`) | `lru_log.k` | **3.010×** (2.928) | **3.594×** (3.083) | **2.094×** (2.079) | 71.66% | FAIL（跨度） |
| 16 | `interp` (`20`) | `interp_eval8.k` | **2.813×** (2.704) | **3.477×** (3.177) | **1.123×** (1.090) | 209.59% | FAIL（跨度） |

## 11 项独立同算法最优化安全 Rust 对照汇总（`Rust/K`，含原 Rust + 同算法 Rust 取最快者）

> 注：其余 5 项（`sum`、`strlist`、`scene`、`calc`、`respond`）的 `bench/rust/` 实现本身即为同算法，已包含于上表（15/15 平台单元全部严格领先），合计覆盖全部 **16/16 项基准、48/48 同算法平台单元**。

| 基准 | 纯 K vs 同算法安全 Rust | macOS ARM64 | Linux ARM64 (GCC 15.2) | Windows 4090 (Clang 22) | 跨度 | 严格门槛判定 |
|---|---|---:|---:|---:|---:|---|
| `sexp` | `sexp_inline` vs `rsexp_inline` | **1.125×** (1.102) | **1.175×** (1.153) | **1.181×** (1.168) | **5.00%** | **PASS** |
| `blur` | `blur_four` vs [rblur_four.rs](matched/rblur_four.rs) | **1.057×** (1.044) | **1.090×** (1.043) | **1.133×** (1.089) | **7.23%** | **PASS** |
| `records` | `records_compact` vs [rrecords_compact.rs](matched/rrecords_compact.rs) | **1.035×** (1.028) | **1.138×** (1.134) | **1.019×** (0.997) | 11.76% | FAIL（跨度） |
| `interp` | `interp_eval8` vs `rinterp_eval8` | **1.157×** (1.106) | **1.081×** (0.965) | **1.022×** (0.998) | 13.15% | FAIL（跨度） |
| `tree` | `tree_leaf` vs [rtree_leaf.rs](matched/rtree_leaf.rs) | **1.110×** (1.079) | **1.322×** (1.253) | **1.027×** (1.004) | 28.68% | FAIL（跨度） |
| `bintrees` | `bintrees_bottom` vs [rbintrees_bottom.rs](matched/rbintrees_bottom.rs) | **1.681×** (1.666) | **1.872×** (1.801) | **1.128×** (1.097) | 65.93% | FAIL（跨度） |
| `particles` | `particles_vec` vs `rptabs32` | **1.002×** (0.996) | 0.987× (0.937–1.035) | **1.058×** (1.026) | **7.26%** | FAIL（Linux 平手） |
| `graph` | `graph_msbfs` vs `rmsbfs` | 0.998× (0.994–1.001) | 0.983× (0.936–1.036) | **1.052×** (1.028) | **6.95%** | FAIL（mac/lin 平手） |
| `lru` | `lru_log` vs `rlog32` | **1.123×** (1.113) | 0.981× (0.879–1.160) | 0.977× (0.960–1.001) | 14.95% | FAIL（跨度/平手） |
| `push` | `push_block` vs `prstop`/`plocal`/`push` | 0.994× (0.984–1.001) | **1.168×** (1.160) | **1.019×** (0.989) | 17.46% | FAIL（跨度/平手） |
| `words` | `words_carry` vs [rwords_carry.rs](matched/rwords_carry.rs) | **1.513×** (1.503) | 0.975× (0.892–1.034) | **1.184×** (1.177) | 55.23% | FAIL（跨度/平手） |

## 复现与校验命令

```sh
# 1. 重放全部三平台原始 CSV（预期输出 27 行明细 + 2 行汇总，退出码 1）
k --jit --stdlib stdlib verification/platforms/pure-k-e2e/check.k -- \
  verification/platforms/pure-k-e2e/macos \
  verification/platforms/pure-k-e2e/linux \
  verification/platforms/pure-k-e2e/windows

# 2. 核对三平台预处理源码 SHA-256 逐字节一致（48 个源文件）
diff -u verification/platforms/pure-k-e2e/macos/inputs.sha256 verification/platforms/pure-k-e2e/linux/inputs.sha256
diff -u verification/platforms/pure-k-e2e/macos/inputs.sha256 verification/platforms/pure-k-e2e/windows/inputs.sha256

# 3. 关联形式化验证模型（11/11 全过）
z3 verification/platforms/pure-k-summary/verdict.smt2
z3 verification/win-make-deps/depfile.smt2
z3 verification/records-compact/layout.smt2
z3 verification/win-clang-dll-crt/select.smt2
z3 verification/gcc-trapping-math/select.smt2
z3 verification/interp-eval8/leaf_fusion.smt2
```

验证记录：
- [check.k](check.k) 在 macOS ARM64（JIT 与原生 `-O2`）与 Linux ARM64（JIT）三者标准输出逐字节一致，退出码均为 `1`。
- 4 项负向 CSV 篡改（删行、错槽位、零耗时、替换程序名）全部被 [check.k](check.k) 拒绝并返回非零退出码。
- 新增 2 项 Z3 模型（[depfile.smt2](../../win-make-deps/depfile.smt2) `5 unsat + 3 sat`，5/5 变异捕获；[layout.smt2](../../records-compact/layout.smt2) `4 unsat + 3 sat`，4/4 变异捕获）与 20/20 边界差分测试全部通过。
