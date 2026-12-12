# 通道与序列化验证

模型对应提交 `51245de37919` 的通道锁内操作。本次 K 改动没有修改运行时。每次成功发送赋予消息一个递增编号，接收记录实际取出的编号。关闭时记录已发送总数。

| 配置 | 容量 | 最多发送 | 不同状态 | 剩余状态 |
| --- | ---: | ---: | ---: | ---: |
| Channel.cfg | 2 | 4 | 24 | 0 |
| Larger.cfg | 3 | 5 | 36 | 0 |
| Single.cfg | 1 | 8 | 34 | 0 |
| Wrap.cfg | 7 | 32 | 472 | 0 |

TLC 1.7.4 在四组配置中检查了容量、FIFO、关闭后禁止发送和关闭后可排空。所有动作都曾启用。分别取消容量检查、取出错误编号、取消关闭检查、禁止关闭后取出，TLC 均报告违反性质。可排空表示队列非空时仍能取出消息，未证明调度公平性、等待者唤醒、取消或内存安全。

使用 dmoka/skills 提交 `d1006e1` 的 model-check-design。在仓库根目录设置 `SKILLS` 为该仓库路径，按其 setup 说明准备 Java 和 TLC，再运行以下命令。

```sh
set -eu
s="$SKILLS/skills/model-check-design/scripts"
spec=specs/tla/Channel.tla
bash "$s/anchors.sh" "$spec" --repo .
bash "$s/freeze.sh" check "$spec"
for cfg in Channel Larger Single Wrap; do
    bash "$s/model-check-design.sh" "$spec" --config "specs/tla/$cfg.cfg" --workers 1
done
```

K 回归用例 `test/stdlib/stdlib_net_os_chan_ffi.k` 验证满队列拒写、关闭拒写、按发送顺序排空、结束状态和释放通道后变长消息的独立性。`test/storage/serialize_image_checks.k` 检查单元素帧在源值修改后仍保持独立，枚举 33,024 个短帧前缀组合，并覆盖第十字节边界。

另用外部 CBMC 6.11.0 检查了 `src/runtime/runtime.h` 中从 k_uleb_read 到 k_zig_write 的实现。按头文件默认值定义 K_DEBUG=0，展开上限 12，启用展开断言。输入为任意 i64 和任意初值的 11 字节缓冲区，断言写入长度在 1 至 10 之间、读取还原原值、测长等于写入长度、下一字节保持原值。102 项检查均通过。外部检查驱动未纳入代码库，TLC 命令仅复现通道模型检查。该结果不涵盖消息复制或任意畸形输入。

## 字节区间等价性

`src/k/compiler/cg_body.k` 的 `cg_byte_interval` 仅识别同一个 u8 标识符与两个有序整数常量的比较。下界和上界均在 0 至 255 内。代码生成复用 `k_sub_u8` 的模 256 减法。当 x 小于 lo 时，差为 256 + x − lo，严格大于 hi − lo。其余情况下差为 x − lo。因此差不超过区间宽度与原来的闭区间判断等价，差超过宽度与原来的区间外判断等价。

ByteInterval.tla 枚举 256 个 x 状态，在每个状态下量化 32,896 对合法端点。两项不变式分别检查全部 8,421,376 种组合。TLC 1.7.4 检查完 256 个状态，队列为空。分别将两个判定中的宽度改成 hi − lo + x，TLC 均检出错误。例如 x 为 1 且 lo 和 hi 均为 0 时，错误宽度会把 1 算入区间。

```sh
set -eu
s="$SKILLS/skills/model-check-design/scripts"
spec=specs/tla/ByteInterval.tla
bash "$s/anchors.sh" "$spec" --repo .
bash "$s/freeze.sh" check "$spec"
bash "$s/model-check-design.sh" "$spec" --workers 1
for line in 16 18; do
    bash "$s/able-to-fail.sh" "$spec" --line "$line" --from 'hi - lo)' --to 'hi - lo + x)'
done
```

模型验证算术等价性。`test/codegen/byte_intervals.k` 独立穷举相同输入域，并以常量区间测试生成的分支。反例用例覆盖不同变量、倒置端点和带副作用的函数调用。模型没有验证整个编译器。

## 顺序等待子任务时的结果栈

`ResultStack.tla` 对应提交 `69fbc10`。同一个父任务按顺序直接等待子任务时，只保留一个空闲结果栈。符合条件的子任务返回单个变长结果，没有待执行的输入清理，也不持有类型擦除的输入任务。独立 join、并发组合器和多返回值继续使用各自的结果栈。

初始化成功后，父任务把空闲栈移交给子任务。第一次没有空闲栈时，子任务在写入结果前申请栈。子任务挂起期间保留所有权。调用方在复制并推进目标栈顶后，才把原栈顶复位并取回所有权。父任务结束时释放空闲栈。复用减少了重复分配，但父任务在两次等待之间可能保留一个已使用过的栈的内存，直到自身结束。

| 配置 | 最多初始化子任务数 | 不同状态 | 剩余状态 |
|---|---:|---:|---:|
| ResultStack.cfg | 2 | 18 | 0 |
| ResultStackLarger.cfg | 3 | 26 | 0 |

TLC 1.7.4 检查所有权互斥、复制后才回收、挂起期间保留栈、无重复释放和结束时无遗留栈。两组配置的每个动作都可达。Abort 表示已完成取消排空或失败清理。Finish 也覆盖首次等待前取消、两次等待间取消和子任务初始化失败。模型假设同步复制不被打断，不验证复制的字节内容、调度公平性或操作系统分配器。

| 故意引入的错误 | 检出的性质 |
|---|---|
| 第 20 行交给子任务后父任务仍然持有栈 | Exclusive |
| 第 37 行允许结果刚就绪就回收 | AfterCopy |
| 第 24 行挂起时丢弃子任务持有的栈 | Preserved |
| 第 44 行失败时对同一栈释放两次 | NoDoubleRelease |
| 第 48 行父任务结束时遗漏释放 | NoLeak |

```sh
set -eu
s="$SKILLS/skills/model-check-design/scripts"
spec=specs/tla/ResultStack.tla
bash "$s/anchors.sh" "$spec" --repo .
bash "$s/freeze.sh" check "$spec"
for cfg in ResultStack ResultStackLarger; do
    bash "$s/model-check-design.sh" "$spec" --config "specs/tla/$cfg.cfg" --workers 1
done
```

`test/codegen/async_variable_result.k` 交替等待大小不同的字节数组、结构体和枚举，检查较早返回的值仍然可读，并分别在父任务持有空闲栈和子任务挂起时取消。

## 单生产者单消费者环形队列

`Spsc.tla` 同步到 `be7f988d6c61` 的 `stdlib/spsc.k` 与 `bench/diagnostics/spsc_handoff.k`。`Spsc1.cfg`、`Spsc.cfg`、`Spsc3.cfg` 分别取容量 1、2、3，最多发送 5、9、13 项，足够游标各绕回两次。TLC 分别访问 43、123、245 个不同状态，全部动作可达，无死锁。默认配置的六项性质已冻结在 `Spsc.frozen`，相对同步提交的 escape-hatches 检查为零。

模型假定顺序一致的原子操作。生产者独占写游标，消费者独占读游标。检查对端游标与访问槽位合并为一步，因为成功检查后对端只能进一步释放空间或发布更多消息。写槽与发布、读取与归还分开建模。失败重试和重复关闭省略为无状态变化。序号代表载荷，关闭时机任意，释放代表消费者读到结束并等生产者退出后的操作。模型检查可排空性，未证明调度公平性、错误调用下的内存安全或任意容量上的正确性。

| 性质 | 结果 | 在模型副本中触发对应反例的修改 |
| --- | --- | --- |
| NoOverwrite | sync | 第 21 行删除一种满队列判定 |
| Published | sync | 第 30 行允许读游标非零时读取空队列 |
| FIFO | sync | 第 32 行将读取的序号加一 |
| Closed | sync | 第 20 行删除关闭检查 |
| Drain | sync | 第 31 行见到负游标即停止读取 |
| SafeFree | sync | 第 42 行允许尚未归还槽位时释放 |

```sh
set -eu
s="$SKILLS/skills/model-check-design/scripts"
spec=specs/tla/Spsc.tla
bash "$s/anchors.sh" "$spec" --repo .
bash "$s/freeze.sh" check "$spec"
for cfg in Spsc1 Spsc Spsc3; do
    bash "$s/model-check-design.sh" "$spec" --config "specs/tla/$cfg.cfg" --workers 1
done
test_mutation() { bash "$s/able-to-fail.sh" "$spec" --line "$1" --from "$2" --to "$3"; }
test_mutation 21 'tail # head + C' TRUE
test_mutation 30 'head # tail' '(head # tail \/ head > 0)'
test_mutation 32 'slots[head % C]' 'slots[head % C] + 1'
test_mutation 20 'tail >= 0' TRUE
test_mutation 31 'head = -1 - tail' TRUE
test_mutation 42 'head = -1 - tail /\ reading = 0' '(head = -1 - tail \/ reading # 0)'
bash "$s/escape-hatches.sh" be7f988d6c61 specs/tla
```

## SPSC 游标缓存实现

`SpscCached.tla` 初版对应 `fdb46356006a`，当前同步到 `d42325bd0503`。沿用 Spsc 的六项性质和检查范围，保留上一版模型及其冻结记录。`seenHead` 和 `seenTail` 分别表示两端已观察到的对端游标。尝试成功时把刷新和槽访问合并建模，发布与归还仍各为独立动作。独占的本地游标更新和共享游标发布合并为一步，调用者在返回前不能重入。失败重试不改变本地缓存，省略为停顿。原子操作的顺序一致性、线程独占约束及旧模型的其他限制仍适用。模型不覆盖编译器重排或硬件弱内存行为。

`SpscCached1.cfg`、`SpscCached.cfg`、`SpscCached3.cfg` 分别遍历 43、232、753 个不同状态，全部动作可达。默认配置冻结在 `SpscCached.frozen`。下表每一行都在独立模型副本中产生了对应反例。

| 性质 | 结果 | 注入的错误 |
| --- | --- | --- |
| NoOverwrite | sync | 允许覆盖满队列 |
| Published | sync | 读游标非零时允许读空队列 |
| FIFO | sync | 读取的序号加一 |
| Closed | sync | 允许关闭后开始写入 |
| Drain | sync | 关闭后拒绝读取尚未缓存的数据 |
| SafeFree | sync | 在归还槽位前释放 |

```sh
set -eu
s="$SKILLS/skills/model-check-design/scripts"
spec=specs/tla/SpscCached.tla
bash "$s/anchors.sh" "$spec" --repo .
bash "$s/freeze.sh" check "$spec"
for cfg in SpscCached1 SpscCached SpscCached3; do
    bash "$s/model-check-design.sh" "$spec" --config "specs/tla/$cfg.cfg" --workers 1
done
test_mutation() { bash "$s/able-to-fail.sh" "$spec" --line "$1" --from "$2" --to "$3"; }
test_mutation 28 '~Full(head)' TRUE
test_mutation 39 'head # End' '(head # End \/ head > 0)'
test_mutation 42 'slots[head % C]' 'slots[head % C] + 1'
test_mutation 27 'tail >= 0' TRUE
test_mutation 39 'head # End' '(head # End /\ tail >= 0)'
test_mutation 52 'head = -1 - tail /\ reading = 0' '(head = -1 - tail \/ reading # 0)'
bash "$s/escape-hatches.sh" e1908af specs/tla
```

原生并发检查使用 K 自动生成的独立程序。以下六组运行的校验和均为 5000850036，Apple Clang 21 ThreadSanitizer 未报告数据竞争。

```sh
set -eu
d=$(mktemp -d)
k -o "$d/ts.c" --standalone --stdlib stdlib -O2 bench/diagnostics/spsc_handoff.k
clang -fsanitize=thread -O2 -g -o "$d/ts" "$d/ts.c"
for cap in 1 2 3 7 64 257; do
    TSAN_OPTIONS=halt_on_error=1 "$d/ts" 100009 "$cap"
done
```

游标布局改动只更新了模型的源码锚点。重新运行以上三个配置、六个反例和冻结检查，状态数与各项结果不变。TLA+ 把游标与槽视为独立变量，无法直接发现物理地址重叠。为此，`test/stdlib/stdlib_spsc.k` 检查六个偏移两两不同、8 字节对齐、均在首槽之前，并在交错填充与部分排空后验证关闭和余项顺序。对 `d42325bd0503` 分别用 ThreadSanitizer 和 AddressSanitizer 编译上述独立程序，容量 1、2、3、7、16、31、64、257、4096 各跑 100009 条消息，十八次均通过，未报告错误。
