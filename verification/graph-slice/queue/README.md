# 按值遍历 CSR 行记录

[qcopy.k](qcopy.k) 使用与 [graph_slice.k](../../../bench/klang/graph_slice.k) 相同的 128 行分批方式。在完整批次内，直接遍历当前层的队列切片，以切片内的下标填写行记录。随后按值顺序读取每条记录。剩余边的切片、尾批、试写条件、队列和距离计算不变。

## 验证范围

沿用已冻结的[行记录和切片规则](../rules.md)。重跑上级目录的 batches.smt2、rows.smt2，结果与原记录一致。[iteration.smt2](iteration.smt2)细化了记录按顺序填充和读取的步骤。假定进入第 t 次写入时所有更早的记录正确，对任意 j ≤ t，检查写入后取出第 j 项的三个字段均对应队列第 head + j 个顶点。t 为 0 时没有已写前缀，归纳至 127 时覆盖整批。索引 t 对应的顶点和行界必须有效。队列扩展不改当前层、首边和其余边不漏不重的性质仍由原模型检查。

```sh
cd verification/graph-slice
shasum -a 256 -c rules.md.sha256
z3 batches.smt2
z3 rows.smt2
z3 queue/iteration.smt2
```

最后一项输出 unsat、sat、sat。两个可达性样例分别覆盖最后一槽读取空行哨兵、最后一次写入保留第一槽。将写入下标 t 改成 t+1 或把读取下标 j 改成 127−j，首项均变为 sat。模型假设 K 的切片按位置递增迭代，未验证编译器实现。

以下命令比较原版和候选的 CSR 行界、边数组、四个源点的逐边访问及深度、有效队列前缀和最终结果。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for v in 1 7 8 9 127 128 129 4096 16384; do
    for f in bench/klang/graph_slice.k verification/graph-slice/queue/qcopy.k; do
        name=$(basename "$f")
        sed -e "s/^let V = .*;/let V = $v;/" \
            -e '/let w = .*first;/a\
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
    cmp "$tmp/graph_slice.k.log" "$tmp/qcopy.k.log"
    wc -l "$tmp/qcopy.k.log"
done
```

macOS JIT 的九个规模均逐字节相同。最大测试规模为 16384 个顶点，比对了 736976 行。

## 性能

沿用[初始化实验的复测方法](../init/README.md)，候选换成 qcopy，其余七个程序保持不变。各平台 500000 个顶点，八轮预热后正式轮换 40 轮，共 960 条正式记录。原始 CSV 为路径、轮次、位置和耗时纳秒。macOS 与 Linux 共用 ARM64 主机，先后运行。Windows 在 4090 主机上直接运行。每次执行均核对输出和退出码。

|平台|原 K 毫秒|按值遍历毫秒|最快 Rust 毫秒|Rust/K|95% 区间|
|---|---:|---:|---:|---:|---|
|macOS|75.457|74.070|81.002 fat rinner|1.094|1.031–1.149|
|Linux|94.377|98.451|90.993 fat rinner|0.924|0.894–0.953|
|Windows|165.097|170.879|170.809 thin rinner|1.000|0.969–1.039|

Windows 的未舍入比值为 0.999596。两项比值低于 1，Linux 与 Windows 均慢于现有 K，保留原版。此表只用于筛选，不计入完整矩阵。

重放时固定候选，按轮配对重采样 2000 次，每次重新选择最快 Rust。三份数据的原生与 JIT 输出逐字节相同。

```sh
d=verification/graph-slice/queue
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```
