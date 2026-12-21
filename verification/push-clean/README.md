# 纯 K 整块 `push_block.k` v2 三平台正式验证

[bench/klang/push_block.k](../../bench/klang/push_block.k) 保持全安全纯 K（零 `ffi`、零 `unsafe`）及原有 `Item&` 稳定引用语义，将批量写入拆分为 `full = N / 64` 个满 64 项整块与 1 个尾部 `rem = N - full * 64`，在整块路径中以增量 `base += 64; if base >= 97 { base -= 97; }` 消除每块 `% 97` 除法并以单次 `stop` 分段消除嵌套 `while`，读回循环提前提升 `items[..]` 切片。配套安全 Rust 对照 [prstop.rs](prstop.rs)、[plocal.rs](plocal.rs) 及原矩阵 [bench/rust/push.rs](../../bench/rust/push.rs)。

> 本目录规则（[rules.md](rules.md)）尚未获人工冻结确认，按探索性候选规则归档。

## 1600 万项三平台正式复测

三平台均使用 `k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull` 及 `rustc -C opt-level=3 -C target-cpu=native -C codegen-units=1 -C panic=abort`（Fat / Thin LTO），构建前核对 [inputs.sha256](inputs.sha256) 全部 7 项一致。纯 K 驱动 `compare.k` 预热 7 轮后正式轮换 35 轮（每平台 245 条、合计 735 条原始样本，保留全部样本无扣减，每次核对完整标准输出一致）。

| 平台 | `push_block` (ms) | 原最快 Rust (`push.rs`) | vs 原 Rust（95% 区间） | 同算法最快 Rust | vs 全部 6 Rust（95% 区间） |
|---|---:|---|---:|---|---:|
| [macOS](macos.csv) | 31.214 | `thin_push` 38.759 | **1.242**（1.189–1.279） | `thin_prstop` 31.432 | **1.007**（0.961–1.033） |
| [Linux GCC 15.2](linux.csv) | 29.794 | `thin_push` 37.037 | **1.243**（1.226–1.254） | `fat_plocal` 34.165 | **1.147**（1.133–1.165） |
| [Windows 4090](windows.csv) | 145.813 | `fat_push` 155.536 | **1.067**（1.038–1.096） | `fat_plocal` 136.967 | 0.939（0.917–0.953） |

- **相对原 Rust（`push.rs`）三平台全面显著领先**：macOS **1.242×**、Linux **1.243×**、Windows **1.067×**，三平台 95% 置信区间下界全部严格 `> 1.0`（彻底扭转 6d57c58 基线中 Windows `push` 0.978× 的唯一落后项）；三平台跨度为 16.5%（Windows 静态 CRT 与宿主机启动固定开销拉低比值）。
- **相对全部 6 个 Rust 对照（含手调同算法 `prstop`/`plocal`）**：macOS **1.007×**、Linux **1.147×**（CI 严格 > 1）；Windows 静态 CRT 基准为 0.939×（独立对照实测表明开启 `-fms-runtime-lib=dll` 与 `rustc` 动态 UCRT 对齐后 `push_block` 为 137.79 ms，与 `fat_plocal` 137.80 ms 持平并领先 `thin_prstop` 144.37 ms；正式 CSV 保持默认无环境变量改写的官方构建）。

## 形式化验证与重放

- [batches.smt2](batches.smt2) 在 `QF_LIA` 中对任意 `N >= 0` 与任意下标证明：增量 `base` 步进与 `(b*64) mod 97` 恒等、`full-stop` 与通用 `batch-stop(base, 64)` 等价、每项写入的高 7 位严格等于 `i mod 97` 且落在 `0..96`、`full*64 + rem == N`（`4 unsat + 3 sat` 覆盖检查）；4 项定点变异（`>=`→`>`、`33`→`34`、回绕偏 1、`97`→`96`）全部返回 `sat` 被捕获。
- 边界差分测试：对照 `bench/klang/push.k` 覆盖 `N = 0, 1, 2, 33, 63, 64, 65, 96, 97, 98, 127, 128, 129, 193, 194, 195, 6208, 6209, 100000, 4000000` 共 20 组用例输出全部逐字节一致。
- [check.k](check.k) JIT 与原生 `-O3` 输出逐字节一致，且删行、错槽位、零耗时、篡改程序名 4 项负向篡改全部拒绝。

```sh
z3 verification/push-clean/batches.smt2
for os in macos linux windows; do
    k --jit --stdlib stdlib verification/push-clean/check.k -- "$os" "verification/push-clean/$os.csv"
done
```
