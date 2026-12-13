# 单提交三平台 16 项纯 K 端到端统一验证（6,495 条原始样本）

本目录记录在同一提交、同一份三平台自举逐字节一致的纯 K 编译器（`bootstrap/k_selfhost.c` SHA-256 `4cd378506d696afa925fc8b910a476c6481731de2d4c1f204a245e709f8debac`，包含纯 K `-fno-trapping-math` 与 Windows MSVC-ABI Clang `-fms-runtime-lib=dll`）下，由纯 K 运行器 [run_e2e.k](run_e2e.k) 在三平台一次端到端完成的全部 16 项基准实测（macOS 与 Linux 严格串行避免宿主机资源争抢，Linux 使用容器本地 `/tmp` 工作目录避免 virtiofs 共享挂载 RPC 畸变，Windows 在独立 4090 物理机执行）。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档，未放宽 [platforms/rules.md](../rules.md) 任一门槛。

## 关键结论（原始墙钟，零删样、零扣减、0 条 `>= 1s` 异常）

- **对全部 16 项原 Rust（`bench/rust/*.rs`，Fat + Thin LTO 取最快者）**：
  - **48/48 平台-基准项全部领先（`Rust/K >= 1.0`），且 48/48 项的 95% 配对重采样区间下界全部严格 `> 1.0`**（0 项落后，0 项触发区间含 `1.0` 复测）。
  - **6/16 项满足最严苛的跨平台 `<= 10%` 跨度全过（`PASS`）**：`blur`（**2.00%**）、`sexp`（**3.10%**）、`strlist`（**3.36%**）、`respond`（**5.85%**）、`scene`（**7.16%**）、`calc`（**7.83%**）。
  - 其余 10/16 项虽在三平台均以 `1.03×–4.45×` 严格领先，但因跨平台倍率差异超过 `10%`（例如 Windows AVX-512 上 `particles` 领先 **4.445×** 高于 ARM64 的 **3.868× / 4.035×**，以及 Windows 进程固定启停开销压缩短耗时负载倍率），[check.k](check.k) 严格按 fail-closed 记为 `FAIL` 并返回退出码 `1`。
- **对 6 项同算法最优化安全 Rust 对照（18 个平台单元）**：
  - **18/18 平台单元全部领先（三平台 100% 全胜）**：macOS **6/6**、Linux 默认 GCC 15.2 **6/6**、Windows 4090 **6/6**！
  - **2/6 项三平台全过（`PASS`，含 `<= 10%` 跨度与三平台 CI 严格 `> 1.0`）**：`particles_vec` vs `rptabs32`（**1.006× / 1.033× / 1.050×**，跨度 **4.37%**）、`sexp_inline` vs `rsexp_inline`（**1.127× / 1.201× / 1.193×**，跨度 **6.57%**）。
  - **2/6 项满足三平台领先与 `<= 10%` 跨度（仅单项 CI 下界贴近 `1.0` 触发 `RETEST`）**：`interp_eval8` vs `rinterp_eval8`（经纯 K 双向交换律叶节点融合与双重取反消除优化后升至 **1.090× / 1.137× / 1.048×**，跨度 **8.52%**，Linux 与 Windows CI 均严格 `> 1.0`，macOS 下界 `0.986`）、`graph_msbfs` vs `rmsbfs`（**1.010× / 1.019× / 1.086×**，跨度 **7.44%**，Linux 与 Windows CI 均严格 `> 1.0`）。
  - 另 `push_block` vs 全部 6 Rust（**1.003× / 1.186× / 1.032×**）与 `lru_log` vs `rlog32`（**1.165× / 1.013× / 1.003×**）三平台中位数全部领先。
- **三平台输入完全同源**：[macos/inputs.sha256](macos/inputs.sha256)、[linux/inputs.sha256](linux/inputs.sha256)、[windows/inputs.sha256](windows/inputs.sha256) 全部 43 项预处理源码 SHA-256 逐字节一致（4,542 字节）。每平台 2,165 条、三平台合计 **6,495 条原始样本**，0 条 `>= 1s` 样本。

## 16 项基准对原 Rust 汇总（`Rust/K`，括号内为 95% 下界）

| # | 基准（规模） | 纯 K 实现 | macOS ARM64 | Linux ARM64 (GCC 15.2) | Windows 4090 (Clang 22) | 跨度 | 严格门槛判定 |
|---:|---|---|---:|---:|---:|---:|---|
| 1 | `blur` (`2048`) | `blur_four.k` | **1.164×** (1.144) | **1.150×** (1.125) | **1.141×** (1.117) | **2.00%** | **PASS** |
| 2 | `sexp` (`100000`) | `sexp_inline.k` | **1.595×** (1.564) | **1.622×** (1.572) | **1.644×** (1.626) | **3.10%** | **PASS** |
| 3 | `strlist` (`2000000`) | `strlist_borrowed.k` | **1.219×** (1.182) | **1.181×** (1.176) | **1.179×** (1.149) | **3.36%** | **PASS** |
| 4 | `respond` (`400000`) | `respond_reuse.k` | **1.359×** (1.314) | **1.316×** (1.310) | **1.284×** (1.267) | **5.85%** | **PASS** |
| 5 | `scene` (`14`) | `scene_stride.k` | **1.171×** (1.159) | **1.209×** (1.180) | **1.255×** (1.217) | **7.16%** | **PASS** |
| 6 | `calc` (`400000`) | `calc_table.k` | **1.039×** (1.029) | **1.070×** (1.060) | **1.121×** (1.106) | **7.83%** | **PASS** |
| 7 | `push` (`16000000`) | `push_block.k` | **1.203×** (1.184) | **1.259×** (1.256) | **1.126×** (1.110) | 11.82% | FAIL（跨度） |
| 8 | `particles` (`1000000`) | `particles_vec.k` | **3.868×** (3.849) | **4.035×** (3.998) | **4.445×** (4.216) | 14.91% | FAIL（跨度） |
| 9 | `sum` (`16000000`) | `sum.k` | **1.170×** (1.127) | **1.056×** (1.049) | **1.215×** (1.200) | 15.10% | FAIL（跨度） |
| 10 | `records` (`4000000`) | `records_compact.k` | **3.307×** (3.208) | **2.962×** (2.954) | **2.691×** (2.647) | 22.87% | FAIL（跨度） |
| 11 | `words` (`4000000`) | `carry.k` | **3.298×** (3.247) | **2.804×** (2.703) | **2.588×** (2.555) | 27.42% | FAIL（跨度） |
| 12 | `bintrees` (`17`) | `bintrees_bottom.k` | **2.231×** (2.217) | **2.638×** (2.609) | **1.955×** (1.930) | 34.89% | FAIL（跨度） |
| 13 | `graph` (`500000`) | `graph_msbfs.k` | **2.908×** (2.730) | **2.484×** (2.467) | **1.967×** (1.902) | 47.82% | FAIL（跨度） |
| 14 | `lru` (`8000000`) | `lru_log.k` | **3.538×** (2.977) | **3.054×** (2.992) | **2.172×** (2.130) | 62.88% | FAIL（跨度） |
| 15 | `tree` (`20`) | `tree_leaf.k` | **1.457×** (1.389) | **1.837×** (1.815) | **1.030×** (1.013) | 78.36% | FAIL（跨度） |
| 16 | `interp` (`20`) | `interp_eval8.k` | **2.624×** (2.376) | **3.452×** (3.080) | **1.233×** (1.128) | 180.08% | FAIL（跨度） |

## 6 项同算法最优化安全 Rust 对照汇总（`Rust/K`，含原 Rust + 同算法 Rust 取最快者）

| 基准 | 纯 K vs 同算法 Rust | macOS ARM64 | Linux ARM64 (GCC 15.2) | Windows 4090 (Clang 22) | 跨度 | 严格门槛判定 |
|---|---|---:|---:|---:|---:|---|
| `particles` | `particles_vec` vs `rptabs32` | **1.006×** (1.001) | **1.033×** (1.025) | **1.050×** (1.001) | **4.37%** | **PASS** |
| `sexp` | `sexp_inline` vs `rsexp_inline` | **1.127×** (1.107) | **1.201×** (1.144) | **1.193×** (1.183) | **6.57%** | **PASS** |
| `interp` | `interp_eval8` vs `rinterp_eval8` | **1.090×** (0.986) | **1.137×** (1.013) | **1.048×** (1.008) | **8.52%** | RETEST（macOS 下界 0.986） |
| `graph` | `graph_msbfs` vs `rmsbfs` | **1.010×** (0.994) | **1.019×** (1.007) | **1.086×** (1.054) | **7.44%** | RETEST（macOS 下界 0.994） |
| `lru` | `lru_log` vs `rlog32` | **1.165×** (1.102) | **1.013×** (0.998) | **1.003×** (0.980) | 16.14% | FAIL（跨度） |
| `push` | `push_block` vs `prstop`/`plocal`/`push` | **1.003×** (0.992) | **1.186×** (1.184) | **1.032×** (1.019) | 18.34% | FAIL（跨度） |

## 复现与校验命令

```sh
# 1. 重放全部三平台原始 CSV（预期输出 22 行明细 + 2 行汇总，退出码 1）
k --jit --stdlib stdlib verification/platforms/pure-k-e2e/check.k -- \
  verification/platforms/pure-k-e2e/macos \
  verification/platforms/pure-k-e2e/linux \
  verification/platforms/pure-k-e2e/windows

# 2. 核对三平台预处理源码 SHA-256 逐字节一致
diff -u verification/platforms/pure-k-e2e/macos/inputs.sha256 verification/platforms/pure-k-e2e/linux/inputs.sha256
diff -u verification/platforms/pure-k-e2e/macos/inputs.sha256 verification/platforms/pure-k-e2e/windows/inputs.sha256

# 3. 关联形式化验证模型
z3 verification/platforms/pure-k-summary/verdict.smt2
z3 verification/win-clang-dll-crt/select.smt2
z3 verification/gcc-trapping-math/select.smt2
z3 verification/interp-eval8/leaf_fusion.smt2
```

验证记录：
- [check.k](check.k) 在 macOS ARM64（JIT 与原生 `-O3`）与 Linux ARM64（JIT）三者标准输出逐字节一致，退出码均为 `1`。
- 4 项负向 CSV 篡改（删行、错槽位、零耗时、替换程序名）全部被 [check.k](check.k) 拒绝并返回非零退出码。
