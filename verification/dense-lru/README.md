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

## 分列布局和分批生成

[分列版本](../../bench/klang/lru_columns.k)将每个节点的三个字段分别放入等长数组。索引、哨兵、失效标记、键域和链表操作均与原实现相同。[批量候选](../../bench/klang/lru_batch.k)还将随机操作先写入八个槽，再顺序消费。两者作为独立对照，不影响原基准清单。

按[冻结规则](batch.md)验证。[摘要](batch.txt)中 CBMC 6.11.0 的临时归纳模型对任意 0 ≤ pos ≤ n ≤ i64.max、任意正 i64 批长 w，检查 pos = n 停止，否则 c = min(n − pos, w) 为正，pos + c ≤ n，不满一批则到末端。对 0 ≤ j < c 检查 pos + j 有效，末槽的后继恰为下一批起点。对任意 u64 初始状态检查三次异或移位与原函数相等，以及失效条件与位 40 至 43 全零等价。--unwind 2 --unwinding-assertions，15 项零失败，9 个覆盖点可达。四次变异分别改错左移、失效标志、批末位置和尾批长度，均被检出。临时 CBMC 驱动未入库。

另一个含符号除法的 CBMC 尝试耗时较长，已终止，未计入通过项。用 [Z3 模型](keys.smt2)验证单步状态、键和标志相等及有符号平方不溢出。对键域大小 d 在 1 到 3037000499 之间，余数 r 满足 0 ≤ r < d，因此 0 ≤ r² < d²，整除后仍落在键域内。两次反例查询均为 unsat。每槽状态等于顺序生成的下一状态，由归纳可知下一批从相同状态继续。

[TLA+](../../specs/tla/DenseBatch.tla)沿用原缓存更新和独立参考序列。将具体生成器抽象为任意合法操作序列。容量 2、批宽 2、总步数 5，包含一次尾批。检查已消费序列与待处理后缀连接后等于已生成序列，以及容量、成员、双向链接和有效值。TLC 检查 78017 个不同状态，队列清空。将读取记录改为取批末元素时 BatchOrder 失败。模型不涉及机器内存布局。用前文 D 复核。

```sh
s=specs/tla/DenseBatch.tla
cfg=specs/tla/DenseBatch.cfg
bash "$D/anchors.sh" "$s" --repo .
bash "$D/freeze.sh" check "$s" --config "$cfg"
bash "$D/model-check-design.sh" "$s" --config "$cfg" --workers 2
z3 verification/dense-lru/keys.smt2
```

将前文枚举命令中的 check.k 替换为 [columns.k](columns.k)，容量 1、2、3 共 5099520 条序列通过。在 macOS 上用三个实际 K 程序分别替换 N 为 8、9、15、16、17、31、32、33、63、64、65、127、128、129，初始状态为 12345 + 87163N。再按原种子测 200 万、800 万和 3200 万。三者的六项输出始终逐字节相等。
