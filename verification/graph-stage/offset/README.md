# 以 u32 保存 CSR 行边界和前缀和

[graph_offset.k](../../../bench/klang/graph_offset.k) 是独立候选，对照为 [graph_stage.k](../../../bench/klang/graph_stage.k)。Linux 的整程中位数从 107.844 降至 101.144 毫秒，降幅 6.21%。仍慢于最快 Rust 对照，跨平台比值跨度 15.46%，未通过。保留[完整 52 项名单](../../graph-52/README.md)不变。

## 改动

行计数、前缀和、回填游标、行界都使用普通 u32。顶点仍绑定到 seen，按 64 行预读，试写与入队保持原序。原来每次把游标转成 u32 in out 时检查范围，现在由 K 在实际访问 out 时检查。数组索引检查开关不变。仅适用于本基准的规模范围，未扩展到可能有超过 32 位边数的图。

Linux ARM64 上用 objdump 检查 GCC 15 的优化产物。原版回填在生成每对端点时有两条 udiv，新版本在同一循环中两次使用 umulh、右移和乘减计算常量余数。源码仍调用 xs_mod。这个现象受代码布局和工具链影响，无法把全部性能差异归因于某条指令。测试过的 GCC 全局选项未加入构建。

## 无插桩整程

规模为 50 万个顶点、400 万条边和四个起点。表中为毫秒中位数。固定 graph_offset 与六个 Rust 构建中最快者比较，按轮配对抽样 2000 次，每次重选 Rust。stageearly 仅将目标顶点的计算移到读取行游标之前。

|平台|graph_stage|graph_offset|stageearly|最快 Rust|Rust/graph_offset|95% 区间|
|---|---:|---:|---:|---|---:|---:|
|macOS ARM64|84.222|83.085|82.515|Fat rslice 95.094|1.145|1.094–1.183|
|Linux ARM64|107.844|101.144|104.935|Fat rslice 100.402|0.993|0.936–1.035|
|Windows x64|160.975|160.589|159.888|Fat rslice 159.183|0.991|0.981–1.007|

两个候选与原版分开计时。原版和 Rust 对照复用 52 项复测的二进制。将 graph_offset 的 BENCH_N 换成 500000，命名为 stageraw32.k，与 stageearly.k、rng.k 同目录，用 -O3 --cpu=native --lto 和 2147483648 字节栈预留构建。按 [check.k](check.k) 的顺序向[计时器](../../particles-screen/compare.k)传入九个程序路径。外层限制总运行时间，预热九轮，轮换 45 轮，逐次核对返回码与完整输出。每平台 405 条记录。macOS 和 Linux 在同一台机器先后执行。Windows 通过 SSH 在 4090 主机上运行，控制台记录转为 LF。CSV 不含输出摘要。只测三种 Rust 实现的 Fat 和 Thin LTO，不能代替全名单复测。

## Linux 分段诊断

使用[分段计时器](../../graph-phases/qtimer.k)和已有的 Thin rpre16 计时对照。去掉其四次读时钟和最后一行时间输出后，源文件与原 rpre16 逐字节一致。它和上轮最快的 Thin rpre32 构图相同，搜索批宽不同。计时对照的源文件仅在实验环境中，见[摘要](hashes.csv)。下表时间单位为毫秒，构图列对每次运行的前两段求和后再取中位数。

|批次|程序|开始至前缀和结束|至回填结束的增量|构图|队列准备与搜索|进程全程|
|---|---|---:|---:|---:|---:|---:|
|30 轮|graph_stage|9.066|24.024|33.086|57.900|94.029|
|30 轮|row64|9.630|26.039|34.791|59.450|98.285|
|30 轮|Thin rpre16|7.754|17.702|25.886|67.384|94.392|
|40 轮|graph_stage|10.055|26.341|36.197|62.653|102.997|
|40 轮|普通行界、i64 前缀和|8.272|25.315|34.035|61.014|95.860|
|40 轮|graph_offset|8.259|24.728|32.862|59.505|93.928|
|40 轮|Thin rpre16|7.556|19.355|26.826|75.176|103.052|

K 在第一段初始化边数组与标记，Rust 在第二段分配边数组，第三段分配标记。分段包含不同的分配成本。计时调用也可能改变代码生成。三平台比较只用无插桩结果。各批绝对时间受负载影响。

## 验证与重放

复核已冻结的 [graph-index](../../graph-index/rules.md)、[graph-layers](../../graph-layers/rules.md) 和 [graph-stage](../rules.md) 规则。复跑 graph-layers 的 bounds 和 replay、graph-index 的 index、graph-first 的 batches、graph-slice 的 rows 模型。新增 offset.smt2 在行界不超过 1600 万、已填数量不超过行长度的条件下，比较 32 位与 64 位的前缀和、计数与回填下标。预期 unsat、sat、sat，两个可达例分别为最大边数下的末尾空行和最后一条边。改成 16 位时首项出现反例。模型不证明编译器后端。

```sh
d=verification/graph-stage/offset
z3 "$d/offset.smt2"
k --jit --stdlib stdlib "$d/phases.k" -- base "$d/phase52.csv"
k --jit --stdlib stdlib "$d/phases.k" -- offset "$d/rawph.csv"
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

JIT 和原生报告逐字节相同。分段重放拒绝缺行、换名、错位、零耗时和分段之和大于全程。以下 macOS 差分在九种较小规模逐项比较行界、边、每次搜索后的全部队列槽、标记与累计距离，在三种大规模比较两个输出值。

```sh
set -eu
d=verification/graph-stage/offset
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for n in 1 2 7 63 64 65 129 257 10000 500000 1000000 2000000; do
    for f in bench/klang/graph_stage.k bench/klang/graph_offset.k "$d/stageearly.k"; do
        name=$(basename "$f" .k)
        sed "s/^let V = .*;/let V = $n;/" "$f" >"$tmp/sized"
        if [ "$n" -le 10000 ]; then
            sed '/^    var q: Vertex/i\
    for x in start { print(x); }\
    for x in out { print(x); }
 /total += bfs/a\
        for x in q { print(x); }\
        for x in seen { print(x); }\
        print(total);
' "$tmp/sized" >"$tmp/test.k"
            k --jit --stdlib stdlib "$tmp/test.k" >"$tmp/$name"
        else
            cp "$tmp/sized" "$tmp/test.k"
            k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/test" "$tmp/test.k"
            "$tmp/test" >"$tmp/$name"
        fi
        cmp "$tmp/graph_stage" "$tmp/$name"
    done
    echo "$n checked"
done
```
