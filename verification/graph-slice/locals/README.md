# CSR 行边界与队尾计数

保留 [row64](row64.k) 作为复测候选。它将同一行的两个边界绑定到局部变量，继续使用 u32 in out 和 i64 队尾。Linux 生成代码中，两个整批路径的 lo+1 都不再调用 K_IDX，余边切片也省去顺序检查。尾批仍检查切片。原始 [graph_slice](../../../bench/klang/graph_slice.k) 使用重复的字段读取，编译器保留了这些检查。

[rawe32](rawe32.k) 另从原版出发，使用普通 u32 行界和 u32 队尾，每层将队尾转回 i64 计算距离。转换时的索引检查改在数组访问时进行。两种方案均保留 V+1 个队列槽、末尾哨兵、完整行序及检查开关。

## 三平台结果

50 万个顶点，400 万条边，四个起点。下表为毫秒中位数。每个候选独立固定，按轮配对重采样 2000 次，每次在四个 Rust 构建中重选最快者。

|平台|原 K|row64|rawe32|最快 Rust|Rust/row64 与 95% 区间|Rust/rawe32 与 95% 区间|
|---|---:|---:|---:|---|---|---|
|macOS ARM64|33.479|33.397|33.056|Fat rows8 33.619|1.007 (0.995–1.016)|1.017 (1.006–1.025)|
|Linux ARM64|36.526|36.296|36.825|Fat rows8 36.789|1.014 (0.988–1.037)|0.999 (0.968–1.022)|
|Windows x64|157.258|156.286|155.718|Thin rslice 158.008|1.011 (0.996–1.018)|1.015 (0.998–1.025)|

row64 三项 Rust/K 比值跨度约 0.69%，但所有区间均跨 1。rawe32 在 Linux 的中位数落后。原 K 在本批对照中也有三项中位数领先，均不能据此更新[完整名单结论](../../graph-51/retest/README.md)。

两种候选与 rng.k 同目录，使用 -O3 --cpu=native --lto 和 2147483648 字节栈预留。其他程序使用[原矩阵](../../platforms/6d57c58/README.md)二进制。在独立目录按 check.k 中的顺序向[计时器](../../particles-screen/compare.k)传入七个路径，外层限制总运行时间。预热七轮，正式轮换 35 轮，逐次核对退出码与两行完整输出。macOS 与 Linux 在同一台主机先后运行，Windows 直接通过 SSH 在 4090 主机运行。Windows 控制台输出转换为 LF。CSV 不含构建摘要和输出内容。

重放依次报告 rawe32、row64 和原 K。JIT 与原生重放一致，缺行、替换程序、重复位置或零耗时均被拒绝。原六程序名单的重放结果保持不变。

```sh
d=verification/graph-slice/locals
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

## 已冻结规则的复核

核对了 [G2/G3](../../graph-layers/rules.md)、[行记录](../rules.md)及[索引范围](../../graph-index/rules.md)冻结摘要。重跑 graph-layers/bounds.smt2、graph-slice/batches.smt2、graph-slice/rows.smt2 和 graph-index/index.smt2。前述模型给出合法的队列步进和行边界约束。[narrow.smt2](narrow.smt2) 在这些前提下比较 32 位加法再零扩展与 64 位运算，覆盖队尾、行界和非空行的首边后继。执行 `z3 verification/graph-slice/locals/narrow.smt2` 得到 unsat、sat、sat。后两项覆盖最大规模末行只有一条边且队列已满或刚满。改为 16 位时首项出现反例。模型不覆盖编译器内部实现。

下方 macOS 原生差分将原始 BFS 放入各自候选的类型环境，四个起点逐次比较距离和与全部队列槽。另用独立 graph_csr 程序比较完整输出。九个规模均通过。普通 u32 版本的拼接参考函数有冗余类型转换警告。

```sh
set -eu
d=verification/graph-slice/locals
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for n in 1 2 127 128 129 257 500000 1000000 2000000; do
    sed "s/^let V = .*;/let V = $n;/" bench/klang/graph_csr.k >"$tmp/csr.k"
    k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/csr" "$tmp/csr.k"
    "$tmp/csr" >"$tmp/expected"
    for kind in rawe32 row64; do
        {
            sed '/^fn main()/,$d' "$d/$kind.k"
            sed -n '/^fn bfs(/,/^}/p' bench/klang/graph_slice.k | sed 's/fn bfs(/fn reference(/'
            sed -n '/^fn main()/,/total += bfs/p' "$d/$kind.k" |
                sed 's/var seed: u64/var other: Vertex[>..<] = []; for j in V + 1 { other.push(zero); } var seed: u64/;s/total += bfs/let actual = bfs/'
            cat "$d/../fixed/diff.k"
        } | sed "s/let V = 500000;/let V = $n;/" >"$tmp/test.k"
        k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/test" "$tmp/test.k"
        "$tmp/test" >"$tmp/actual"
        diff "$tmp/expected" "$tmp/actual"
    done
done
```
