# CSR 边数组的分块初始化

[候选](out64.k)与 [graph_slice](../../../bench/klang/graph_slice.k) 同取 500000 个顶点，将边数组逐项填零改为每组追加 64 个零号顶点，尾部逐项追加。保留末尾哨兵。调用前已建立顶点数组，零号顶点存在。索引类型和访问检查未改动。初始化后计数、回填和 BFS 源码相同。

## 复测

使用 [compare.k](../../particles-screen/compare.k) 在独立临时目录运行。两种 K 程序加上原 51 项矩阵中各平台曾经最快的 r75、rows8、rinner 三种 Rust 实现的 Fat 和 Thin LTO，共八个程序。按 check.k 中的顺序传入程序，预热八轮后轮换 40 轮。每次检查退出码和完整输出。四列为程序路径、轮次、位置和耗时纳秒。原程序与 Rust 对照使用原矩阵的二进制文件。Windows 在 4090 主机实测，Linux 和 macOS 在 ARM64 主机上先后运行。

表中为毫秒中位数。固定候选，每次按轮配对抽样并重新选择最快 Rust。2000 次重采样得到 95% 区间。

|平台|原 K|分块 K|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---:|---:|---|
|macOS|65.941|64.409|68.931 thin rinner|1.070|1.016–1.104|
|Linux|92.058|91.426|83.549 fat rinner|0.914|0.863–0.993|
|Windows|163.938|164.113|166.314 fat rinner|1.013|0.979–1.035|

Linux 仍慢于最快 Rust。Windows 变化小且区间跨 1。只保留诊断候选，未替换原版。本轮只测了部分名单，不能用于更新完整矩阵。

```sh
d=verification/graph-slice/init
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

## 正确性

重新核对 graph-slice 与 graph-index 的规则摘要，重跑 batches.smt2、rows.smt2 和 index.smt2，结果与原记录一致。这些模型涉及初始化后的行记录、索引和遍历，不覆盖新的初始化步骤。

macOS 上从候选中抽取初始化代码。对 0 至 512、3999999 至 4000001、15999998 至 16000000 条边检查每项的值、哨兵可写性和长度。共 519 种长度，输出 ok。

```sh
set -eu
d=verification/graph-slice/init
tmp=$(mktemp -d)
{
    echo '    var seen: u8[>..] = [];'
    echo '    type Vertex = u32 in seen;'
    echo "fn check_size(ne: i64) {"
    echo '    var out: Vertex[>..] = [];'
    sed -n '/    let zero = 0 as Vertex;/,/    let no_edges =/p' "$d/out64.k" | sed '$d'
    cat "$d/lengths.k"
} >"$tmp/sizes.k"
k --jit --stdlib stdlib "$tmp/sizes.k"
```

以下九种规模逐项打印并比对回填后全部行界和边数组、每个起点的深度与访问边、队列有效前缀及最终输出。两版在 macOS JIT 下均逐字节一致。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for v in 1 7 8 9 127 128 129 4096 16384; do
    for f in bench/klang/graph_slice.k verification/graph-slice/init/out64.k; do
        name=$(basename "$f")
        sed -e "s/^let V = .*;/let V = $v;/" \
            -e '/let w = rows\[t\].first;/a\
                        print(depth, ",", w);
            /for w in out\[/a\
                        print(depth, ",", w);
            /    return total;/i\
    for i in tail { print(q[i]); }
            /    var q: Vertex/i\
    for v in start { print(v); }\
    for w in out { print(w); }
' "$f" >"$tmp/$name"
        k --jit --stdlib stdlib "$tmp/$name" >"$tmp/$name.log"
    done
    cmp "$tmp/graph_slice.k.log" "$tmp/out64.k.log"
    wc -l "$tmp/out64.k.log"
done
```
