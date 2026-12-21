# 固定容量 BFS 队列

保留原实现。Linux 两次初筛中固定队列耗时较低，随后 30 轮三平台复测未重现收益。固定队列还需要在局部存储中容纳 V+1 个顶点。

[sliceq.k](sliceq.k) 使用 500000 个顶点，4000000 条边和四个起点。相对于相同规模的 [graph_slice.k](../../../bench/klang/graph_slice.k)，将队列声明和参数改为定长数组，用一次重复初始化取代逐项追加。顶点类型、边索引、128 行批次、试写策略和四次 BFS 间的队列复用均保持原样。

## 复测结果

各列为进程耗时中位数，单位毫秒。区间按轮配对抽样 2000 次，每次在四个 Rust 构建中重选中位数最低者，K 固定选候选。

|平台|原 K|固定队列|最快 Rust 对照|Rust/固定队列|95% 区间|
|---|---:|---:|---|---:|---:|
|macOS ARM64|58.956|64.133|Thin rslice 67.256|1.049|0.954–1.123|
|Linux ARM64|63.183|68.699|Thin rpre32 64.228|0.935|0.805–1.010|
|Windows x64 SSH 4090|161.187|163.160|Fat rslice 160.742|0.985|0.941–1.009|

对照采用[原矩阵](../../platforms/6d57c58/README.md)的二进制。候选与 rng.k 同目录，采用 -O3 --cpu=native --lto 和 2147483648 字节栈预留。用[顺序轮换计时器](../../particles-screen/compare.k)按 check.k 的顺序启动，外层设总超时。预热六轮，正式轮换三十轮，每次核对返回码和完整输出。Windows 控制台记录转为 LF。macOS 和 Linux 共用主机，先后执行。CSV 无输出摘要，此处仅筛选候选，不能代替 [51 项完整复测](../../graph-51/retest/README.md)。

```sh
d=verification/graph-slice/fixed
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

## 验证

核对了 [G2 队列规则](../../graph-layers/rules.md)及[行记录规则](../rules.md)的冻结摘要，重跑 graph-layers/bounds.smt2、graph-slice/batches.smt2 和 rows.smt2。新增的 prefix.smt2 细化 G2 的一步试写。假设两个队列初始有效前缀相同，满队列不会再发现新顶点。检查任意合法位置在更新后与仅发现新顶点才写入的参考一致，原有位置不变，写入下标不超过 V。首项由两边写入同一起点建立，后续由单步归纳。该模型不证明数组的实际分配或编译器实现。

运行 `z3 verification/graph-slice/fixed/prefix.smt2` 得到 unsat、sat、sat。后两项分别覆盖单顶点满队列试写和新顶点占用最后一个有效位置。将写入地址从 t 换成 t−1 时首项变为 sat。

macOS 原生程序对以下九个规模的每个起点比较距离和与全部 V+1 个槽，包含闲置区和前轮残留。两边均使用原试写策略，所以可以检查未使用的槽。完整负载返回 4500000 和 12991077。

```sh
set -eu
d=verification/graph-slice/fixed
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
{
    sed '/^fn main()/,$d' "$d/sliceq.k"
    sed -n '/^fn bfs(/,/^}/p' bench/klang/graph_slice.k | sed 's/fn bfs(/fn reference(/'
    sed -n '/^fn main()/,/total += bfs/p' "$d/sliceq.k" |
        sed 's/var seed: u64/var other: Vertex[>..<] = []; for j in V + 1 { other.push(zero); } var seed: u64/;s/total += bfs/let actual = bfs/'
    cat "$d/diff.k"
} >"$tmp/base"
for n in 1 2 127 128 129 257 500000 1000000 2000000; do
    sed "s/let V = 500000;/let V = $n;/" "$tmp/base" >"$tmp/test.k"
    k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/test" "$tmp/test.k"
    "$tmp/test"
done
```
