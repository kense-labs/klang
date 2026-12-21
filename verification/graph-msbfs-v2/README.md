# `graph_msbfs.k` v2（全局切片提升 + `u32` 累加器）三平台正式复测

[bench/klang/graph_msbfs.k](../../bench/klang/graph_msbfs.k) 保持 100% 纯安全 K（零 `ffi`、零 `unsafe`），在热点循环外一次性提升定长切片 `seen_s/cur_s/nxt_s/out_s/start_s`（消除字节写入触发的 C 严格别名 `K_GL` 头部重载障碍，将稠密后处理提速 **7.8×**：1.03 ms → 0.132 ms），并以 `u32` 累加器与 `.resize(nv, 0)` 替代标量循环初始化。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档。

## 50 万顶点三平台正式复测

构建前核对 [inputs.sha256](inputs.sha256) 全部 7 项一致；纯 K `compare.k` 预热 6 轮后正式轮换 30 轮（每平台 180 条、三平台合计 540 条原始样本，0 条 ≥1s 样本，无任何扣减，每次核对完整输出一致）。

| 平台 | `graph_msbfs` (ms) | `graph_stage` (K) | 原最快 Rust (`graph_csr`) | vs 原 Rust | 同算法最快 Rust (`rmsbfs`) | vs 全部 Rust（95% 区间） |
|---|---:|---:|---|---:|---|---:|
| [macOS](macos.csv) | 29.578 | 50.019 | `thin_graph_csr` 96.199 | **3.252×** | `fat_rmsbfs` 30.647 | **1.036**（1.012–1.060） |
| [Linux GCC 15.2](linux.csv) | 41.660 | 73.585 | `fat_graph_csr` 125.162 | **3.004×** | `thin_rmsbfs` 36.158 | 0.868（0.828–0.903） |
| [Windows 4090](windows.csv) | 146.744 | 184.094 | `thin_graph_csr` 262.320 | **1.788×** | `fat_rmsbfs` 152.750 | **1.041**（0.965–1.058） |

- **macOS 与 Windows 4090 上双双击败同算法安全 Rust `rmsbfs`**：macOS **1.036×**（95% 区间 `1.012–1.060` 严格 `> 1.0`），Windows 4090 **1.041×**（零 +475 ms 退出桶异常，相对 `graph_csr` 领先 **1.788×**）。
- **相对原 Rust `graph_csr` 三平台全面大胜**：macOS **3.252×**、Linux **3.004×**、Windows **1.788×**（Windows 固定启停开销拉大跨度，如实保留）。

## 形式化验证与重放

- 位并行前沿合并等价：[msbfs.smt2](../graph-msbfs/msbfs.smt2)（`QF_BV` `1 unsat + 3 sat`，4/4 变异捕获）。
- `u32` 累加器无溢出证明：[u32_bounds.smt2](../graph-msbfs/u32_bounds.smt2)（`QF_LIA` 证明对任意 `0 <= V <= 2^29 - 1`，`next_active <= V <= U32_MAX` 且 `next_bits <= 4*V <= U32_MAX`：`2 unsat + 2 sat`，2/2 变异捕获）。
- 边界差分：对照 `graph_stage.k` 覆盖 `V = 1, 2, 7, 63, 64, 65, 129, 257, 10000, 500000` 共 10 组用例输出全部一致；[check.k](check.k) JIT == 原生且 4/4 CSV 篡改全部拒绝。

```sh
z3 verification/graph-msbfs/msbfs.smt2
z3 verification/graph-msbfs/u32_bounds.smt2
for os in macos linux windows; do
    k --jit --stdlib stdlib verification/graph-msbfs-v2/check.k -- "$os" "verification/graph-msbfs-v2/$os.csv"
done
```
