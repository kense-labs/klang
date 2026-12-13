# 纯 K 多源位并行 BFS 候选（MS-BFS）

[纯 K 候选](../../bench/klang/graph_msbfs.k)（零 `ffi`、零 `unsafe`）在稳定 CSR 图构建基础上，使用 4 位源掩码（`seen`、`cur`、`nxt`）在单次遍历中并行推进全部 4 个源点的广度优先搜索，按活跃前沿比例（`active <= nv / 8`）在稀疏队列与顺序稠密扫描间切换。利用依赖索引类型 `type Vertex = u32 in seen` 消除前沿扩散中的边界检查，并在稠密后处理中使用无分支位算术 popcount 以便自动向量化。配套实现同算法安全 Rust 对照 [rmsbfs.rs](rmsbfs.rs)。

## 50 万顶点三平台复测

使用 `compare` 轮换计时驱动（每平台 9 个程序、预热后轮换 45 轮，每平台 405 条、合计 1215 条正式计时；`V = 500000`、`DEG = 8`、`SOURCES = 4`，每次核对完整输出 `4500000` / `12991077`）。三平台构建前核对 [inputs.sha256](inputs.sha256) 全部 4 项源文件摘要一致。K 使用 `-O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull`，Rust 使用 `-C opt-level=3 -C target-cpu=native -C codegen-units=1`（Fat 与 Thin LTO）。macOS 与 Linux ARM64 在同一主机依次测试；Windows x64 通过 SSH 直连 4090 测试，保留全部原始样本并将行尾转为 LF。

下表为毫秒中位数。按轮配对重采样 2000 次分别计算相对**原矩阵最快 Rust**（`r75`/`rslice`）及**含同算法 `rmsbfs` 在内的全部 6 个 Rust 对照**的 `Rust/K` 比值与 95% 区间。

|平台|graph_msbfs|stageraw32|原最快 Rust|vs 原 Rust（95% 区间）|同算法最快 Rust|vs 全部 Rust（95% 区间）|
|---|---:|---:|---|---:|---|---:|
|macOS|24.186|33.396|thin_r75 31.814|1.315（1.294–1.444）|fat_rmsbfs 24.082|0.996（0.978–1.006）|
|Linux|30.464|47.912|fat_rslice 45.769|1.502（1.380–1.611）|fat_rmsbfs 29.802|0.978（0.897–1.048）|
|Windows 4090|577.355|611.871|fat_rslice 608.729|1.054（1.047–1.061）|thin_rmsbfs 97.493|0.169（0.167–0.176）|

- 相对原矩阵最快 Rust（`r75`/`rslice`），`graph_msbfs` 在 macOS、Linux 上分别提速 27.6% 与 36.4%（相对 `stageraw32`），并将 Linux 比值由原矩阵的 0.958 提升至 1.502。三平台 `Rust/K`（相对原 Rust）跨度 42.5%（1.502 / 1.054 - 1），超过 10% 一致性要求，暂不替换完整矩阵名单。
- **Windows 4090 延迟说明（原始数据未扣减）**：[windows.csv](windows.csv) 中 9 个程序里有 8 个（含 `graph_msbfs.exe` 与 `fat_rmsbfs.exe`，各另有 1–2 条 ≥ 1 s 样本）处于约 +475 ms 的宿主机退出等待桶中，唯独同源码 Thin LTO 的 `thin_rmsbfs.exe` 全部 45 轮未触发该等待（中位数 97.493 ms，最大 107.599 ms）。另以 `System.Diagnostics.Process` 对完全相同的可执行文件做 5 轮独立诊断观测，全部 4 个程序均未触发长等待：`graph_msbfs.exe` 100.2–107.6 ms（用户态 CPU 31.2–46.9 ms、内核态 0 ms）、`fat_rmsbfs.exe` 102.5–119.3 ms、`thin_rmsbfs.exe` 103.9–114.4 ms、`fat_rslice.rs.exe` 145.2–164.3 ms。诊断观测仅用于归因，不修正正式数据。

## 形式化验证与重放

[msbfs.smt2](msbfs.smt2) 在 `QF_BV` 位向量模型下验证：任意 4 源前沿合并（两条入边 `m1`/`m2` 与已访问掩码 `seen0`）时，位并行掩码更新与 4 路独立 BFS 逐比特严格等价、稀疏与稠密两路径产生完全相同的 `(seen', cur')` 状态，以及 4 位 popcount 算术表达式与逐源计数及 16 项查找表完全一致（`graph_msbfs.k` 现直接使用与 `pop4` 同构的无分支位算术）。本轮规则尚未获人工冻结确认，按探索性候选规则记录。

```sh
d=verification/graph-msbfs
z3 "$d/msbfs.smt2"
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

- `z3 "$d/msbfs.smt2"` 输出 `unsat`、`sat`、`sat`、`sat`（后三项为覆盖检查：部分重叠边更新、全 4 源满掩码 `0xf`、已访问位过滤）。
- 负向变异：将掩码由 `0x0f` 改为 `0x07`、将 `pop4-lut[15]` 改为 3、在稠密更新中丢弃第二条入边 `m2`、在掩码过滤中去掉 `~seen0`，4 种变异在首条检查中均返回 `sat`（全部捕获）。
- 差分测试：与 `bench/klang/graph_stage.k` 对照 `V = 1, 2, 7, 63, 64, 65, 129, 257, 10000, 500000, 1000000, 2000000` 及 4 源完全重合（`[0, 0, 0, 0]`，`DEG = 1, 2, 8`）共 15 组用例，输出全部一致。
- `check.k` 的 JIT 与原生编译输出在三平台逐字节一致；删行、改错槽位、零耗时和替换程序名 4 项篡改在三平台均被拒绝。
