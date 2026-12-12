# 稠密键 LRU 验证

[实现](../../bench/klang/lru_dense.k)取自 68e4b7f51371。键 k 位于 k+2，索引 1 是循环链表哨兵。前驱为零表示未缓存，删除后无需清空失效节点的后继和值。每次插入前先完成摘除，空表时前驱和后继可能指向同一哨兵。

[模型](../../specs/tla/DenseLru.tla)按一次操作一步，同步维护独立的参考序列和键值映射。容量为 C 时键域为 0 到 2C−1。所有键都可以被访问或失效，任意步骤可以重复选同一个键。每步核对节点数、容量、唯一性、成员集合、双向链接、顺序和有效值。参考序列将访问的键移至最前并截断到 C 项，包含尾部淘汰和失效后重插。该模型只覆盖串行操作，未模拟整数溢出、分配或编译器。测试范围内初值 key % 1000 等于 key。

使用 dmoka model-check-design 的 scripts 目录作为 D，仓库根目录下执行以下命令。

```sh
s=specs/tla/DenseLru.tla
bash "$D/anchors.sh" "$s" --repo .
for cfg in specs/tla/DenseLru{,Three}.cfg; do
    bash "$D/freeze.sh" check "$s" --config "$cfg"
    bash "$D/model-check-design.sh" "$s" --config "$cfg" --workers 2
done
```

|容量|最大步数|不同状态|访问|失效|剩余队列|
|---:|---:|---:|---:|---:|---:|
|2|7|10438|16960|16960|0|
|3|6|41103|58536|58536|0|

两次 TLC 均通过，启用死锁检查。默认配置下 able-to-fail.sh 分别变更第 32 行删除标记为 1、第 37 行哨兵后继为 1、第 38 行命中增量为 2、第 39 行删除后计数保持不变，四次均报告 VIOLATION。

[纯 K 检查程序](check.k)复制节点操作，用枚举序列替换随机输入，使用两个独立的顺序数组作参考。枚举所有定长序列，最终检查命中、缺失、删除、计数、双向链接、顺序、值及无游离有效节点。容量 1 和 2 各七步，容量 3 六步，合计 5,099,520 条。三个构建都通过。将容量 2 的命中增量改为 2 会触发断言。修改基准的操作逻辑时需同步检查副本。

```sh
tmp=$(mktemp -d)
for c in 1 2 3; do
    sed "s/let CAP = 2;/let CAP = $c;/" verification/dense-lru/check.k > "$tmp/replay.k"
    k build --offline -O3 --standalone --stdlib stdlib -o "$tmp/replay" "$tmp/replay.k" && "$tmp/replay"
done
```
