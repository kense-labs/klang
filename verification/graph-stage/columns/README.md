# 64 行分列读取

[graph_columns.k](../../../bench/klang/graph_columns.k) 沿用 [graph_stage.k](../../../bench/klang/graph_stage.k) 的阶段划分。把 64 个行记录拆成三个数组，分别保存起点、终点和首边。BFS 开始时取得整个边数组的切片，直到遍历结束都不改变边数组或长度。队列仍在原地写入。顶点和边界保留原索引类型，首边保留哨兵。保留这个候选供比较，原基准和 51 项复测名单未改变。

## 正确性

使用上级目录已冻结的[64 行规则](../rules.md)。[columns.smt2](columns.smt2) 将一次分批操作分成两个归纳步骤。假设先前的槽位正确，写入槽 t 后，所有不超过 t 的槽均保存对应顶点的两个行界。第二步在行界已知正确的前提下检查每个首边。两步在 t 为零时均无需旧值，在 t 为 63 时覆盖完整批次。读到空行时首边值不参与消费。

```sh
(cd verification/graph-stage && shasum -a 256 -c rules.md.sha256)
z3 verification/graph-first/batches.smt2
z3 verification/graph-slice/rows.smt2
z3 verification/graph-stage/columns/columns.smt2
```

前两个模型重跑与原记录一致，分别检查批次与队列前缀、行界和余边消费。最后一个模型输出两次 unsat、两次 sat，覆盖末槽空行以及末槽单边行。将终点写到 t+1 或改用行终点读取首边会分别使第一项、第二项出现反例。模型假设切片和原数组引用同一段不可变数据，未证明编译器实现。

以下差分测试在 macOS JIT 上比较 12 种规模的行界、邻接数组、逐边访问和深度、每个源点的队列有效前缀以及最终输出。全部逐字节相同。最大一次比较 736976 行。另在默认 100 万顶点下比较两版原生输出与候选 JIT 输出，均为 9000000 和 27635866。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for v in 1 7 8 9 63 64 65 127 128 129 4096 16384; do
    for f in bench/klang/graph_stage.k bench/klang/graph_columns.k; do
        name=$(basename "$f")
        sed -E -e "s/^let V = .*;/let V = $v;/" \
            -e '/let w = .*first/a\
                        print(depth, ",", w);
            /for w in (out|edges)\[/a\
                        print(depth, ",", w);
            /    return total;/i\
    for i in tail { print(q[i]); }
            /    var q: Vertex/i\
    for v in start { print(v); }\
    for w in out { print(w); }
' "$f" >"$tmp/$name"
        k --jit --stdlib stdlib "$tmp/$name" >"$tmp/$name.log"
    done
    cmp "$tmp/graph_stage.k.log" "$tmp/graph_columns.k.log"
    wc -l "$tmp/graph_columns.k.log"
done
```

## 50 万顶点初筛

按完整矩阵的参数构建，将 graph_columns.k 的 BENCH_N 调为 500000，程序名为 coledge。使用[轮换程序](../../particles-screen/compare.k)按 check.k 中的顺序运行，每次验证退出码和完整输出。四列为程序、轮次、位置和纳秒。八个程序预热八轮，正式轮换 40 轮。保留原 K 与 rpre32、rinner、rslice 三个 Rust 对照各自的 Fat 和 Thin LTO。macOS 与 Linux 在 ARM64 主机先后运行。Windows 使用 SSH 4090 主机。

下表为毫秒中位数。固定分列候选，按轮配对重采样 2000 次，每次重新选择最快 Rust。区间描述 Rust/K，只能用于这组对照。

|环境|原 K|分列 K|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---:|---:|---|
|macOS|35.379|34.328|37.934 fat/rpre32|1.105|1.053–1.110|
|Linux GCC 15|63.246|61.848|58.617 thin/rslice|0.948|0.896–0.965|
|Windows|159.501|156.011|157.468 fat/rslice|1.009|0.9998–1.021|
|Linux Clang 21|37.853|38.043|38.228 thin/rslice|1.005|0.991–1.027|

Linux 两批的 Rust 二进制相同，耗时却有较大差异。另将两个后端的四个 K 程序和两种 rslice 同场轮换，预热六轮、计时 30 轮。GCC 原版 36.901、分列 37.651，Clang 原版 36.026、分列 35.499，最快 Rust 37.572 毫秒。后端同场比较时两种 K 实现的相对顺序都发生变化。不能据此断言分列始终更快，也没有更换默认工具链。

以下五份记录在 JIT 和原生检查器上的重放输出逐字节相同。joint 按 GCC 分列、GCC 原版、Clang 分列、Clang 原版的顺序分别固定一个 K 程序。

```sh
d=verification/graph-stage/columns
for mode in macos linux windows clang joint; do
    k --jit --stdlib stdlib "$d/check.k" -- "$mode" "$d/$mode.csv"
done
```
