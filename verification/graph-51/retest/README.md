# 51 项图算法名单的两次独立补测

[原始矩阵](../../platforms/6d57c58/README.md)中 Linux 图遍历中位数落后，95% 区间含 1。两次补测均使用原 11 个 K 程序和 20 个 Rust 程序的 Fat、Thin LTO 构建。每个平台每批预热三轮，正式轮换 51 轮，每轮每个程序一次，共新增 15606 条正式记录。输入为 50 万个顶点、400 万条有向边和四个起点。所有输出摘要、记录顺序、轮次和名单均通过检查。

**合并三批后 Linux 仍慢于最快 Rust，三平台比值跨度 12.13%，未通过。** Linux 最快 K 的中位数需要降低约 2.94 毫秒（4.70%）才能追平本次最快 Rust。若其余两个平台比值不变，追平后跨度会降至 6.86%。这只是对本次测量的计算，修改后仍需重新选择两边的最快程序并检查区间。

## 每批结果

各格为最快 Rust 与最快 K 的中位耗时比和 95% 配对区间。每轮重采样保留程序间配对，并重新选择两种语言各自的最快程序。合并时从三批分别抽取 51 轮，合计 153 轮，共 2000 次重采样。

|批次|macOS|Linux|Windows|跨度|
|---|---|---|---|---|
|原矩阵|1.067 (0.995–1.098)|0.958 (0.895–1.037)|1.049 (1.028–1.069)|11.41%|
|第一批|1.075 (0.998–1.133)|0.955 (0.882–0.983)|1.058 (1.040–1.070)|12.57%|
|第二批|0.997 (0.979–1.017)|0.920 (0.852–1.028)|1.038 (1.027–1.054)|12.86%|
|合并|1.069 (1.017–1.114)|0.953 (0.891–0.987)|1.039 (1.030–1.047)|12.13%|

|平台|合并最快 K|毫秒|合并最快 Rust|毫秒|
|---|---|---:|---|---:|
|macOS ARM64|graph_index|43.661|fat/rpre32|46.655|
|Linux ARM64|graph_slice|62.543|thin/rslice|59.604|
|Windows x64|graph_slice|159.431|fat/rslice|165.688|

Linux 三批的最快 Rust 分别为 fat/rows8、thin/rpre32 和 thin/rslice。仅选少量对照的初筛不适合验收。macOS 与 Linux 使用同一 ARM64 主机，按批次先后执行。Windows 通过 SSH 在 4090 主机运行。三批中超过一秒的样本分别有 21、97、99 条，全部保留。macOS 两批最快 K 中位数分别为 51.869 和 32.965 毫秒，Linux 分别为 64.745 和 76.268 毫秒。测量受环境变化影响，不能把跨批绝对时间差归因于代码改动。

两批分别重建。各平台的两批共 51 对程序逐一比较指令段，macOS 用 otool -t 去掉文件名行，Linux 用 objcopy 提取 .text，Windows 按 PE 节表提取 .text 的原始数据。各平台内部的指令段逐字节一致或 SHA-256 一致。macOS 和 Linux 的完整文件有差异。该检查未比较不同平台的机器码，也未证明整个运行环境相同。

## 重放

构建沿用[复测说明](../../../bench/diagnostics/run-medium.md)，调用运行器时使用 `--graph-stage RUST_DIR --blocking`。原 K 与外部 Rust 对照的输入清单见[上级目录](../inputs.csv)。两批均保留原始轮号，不拼接或重写原始时间。以下命令在仓库根目录执行，check 是从 bench/diagnostics/verify_0ac0f59.k 编译的检查器。

```sh
d=verification/graph-51/retest
for batch in first second; do
    for os in macos linux windows; do
        cmp verification/graph-51/inputs.csv "$d/$batch/$os/inputs.csv" || exit 2
        ./check "$d/$batch/$os/partial.csv" --graph-stage || exit 2
    done
    ./check --graph-platforms "$d/$batch/macos/partial.csv" "$d/$batch/linux/partial.csv" "$d/$batch/windows/partial.csv"
done
./check --matrix-retest graph verification/platforms/6d57c58 "$d/first" "$d/second"
```

两次平台判定和最终合并判定均返回 1。合并判定在 JIT 与原生模式下输出逐字节一致。另用合成输入验证重复整批、删除记录、改变轮换位置、输出摘要不符、等待模式不同和更改输入清单均被拒绝。

重跑[轮换模型](../rotation.smt2)得到三次 unsat 和一次 sat。复核 graph-layers 的冻结规则并重跑 replay.smt2、bounds.smt2 和 total.smt2，分别得到一次、两次和一次 unsat。模型覆盖轮换、边流重放和边界等局部性质，不证明计时结果或任意硬件上的性能。
