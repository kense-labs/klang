# LRU 值写回位置的对照实验

[候选](windowmerge.k)保留原窗口和访问流。命中时先计算新值，完成两处链表更新后，与未命中路径共用一次写回。失效、淘汰和插入顺序不变。原窗口在三平台复测时都更快，未采用此改动。

## 验证

沿用[命中更新规则](../../dense-lru/hit.md)。运行 `z3 verification/lru-window/merge/write.smt2` 得到 unsat、sat、sat。沿用原分配布局，以 32 位字段为单位，前驱下标为 i，后继为 slots + 2i，值为 slots + 2i + 1。对于已有的合法前驱和后继，模型比较先写值再摘除与先摘除再写值的内存结果，以及两条路径读取的后继。末两项分别覆盖单节点和内部命中。初值至多 999，最多 3200 万次请求，因此命中前的值至多 32000998。将写值位置改为后继字段，首项会得到反例。这个模型只检查局部更新，不涉及堆分配或编译器。

从候选中提取更新代码，代入上级目录的参考序列测试。在 macOS 原生构建中，容量 1 和 2 各枚举七步，容量 3 枚举六步，分别通过 16384、2097152、2985984 条访问与失效序列。此测试绕过随机数和滚动窗口，检查最终顺序、成员、链接、值和计数。

```sh
set -eu
d=verification/lru-window
tmp=$(mktemp -d)
for cap in 1 2 3; do
    {
        sed -e "s/let CAP = 2;/let CAP = $cap;/" -e '/            let evict =/,$d' "$d/zero.k"
        sed -n '/        var next_value:/,/        ffi::store_u32(entry(base, 1), i as u32);/p' "$d/merge/windowmerge.k"
        sed '1,/            ffi::store_u32(entry(base, 1), i as u32);/d' "$d/zero.k"
    } >"$tmp/test.k"
    k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/test" "$tmp/test.k"
    "$tmp/test"
done
```

## 复测

每个程序 800 万次请求，沿用原矩阵构建参数。用 [compare.k](../packed/compare.k) 按 check.k 中的顺序轮换，预热十轮后正式运行 50 轮。每次核对完整输出和退出码。CSV 列为程序路径、轮次、位置及耗时纳秒。macOS 和 Linux 顺序使用同一 ARM64 主机，Windows 直接在 4090 主机运行。

表中为毫秒中位数。固定合并写回候选，每次重采样都按轮配对并从八个 Rust 对照中重选最快程序。区间采用 2000 次重采样。该名单只比较两种 K 程序，不能代替[完整名单补测](../retest/README.md)。

|平台|原窗口|合并写回|最快 Rust|Rust/候选|95% 区间|
|---|---:|---:|---:|---:|---|
|macOS|117.106|119.311|112.937 thin/revheap|0.947|0.895–0.999|
|Linux|122.886|126.905|121.129 fat/revheap|0.954|0.866–1.023|
|Windows|247.820|250.709|228.332 thin/revheap|0.911|0.894–0.940|

三份原始数据在 JIT 与原生重放时输出逐字节一致。

```sh
d=verification/lru-window/merge
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```
