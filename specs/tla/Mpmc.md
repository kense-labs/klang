# MPMC 环形队列的所有权验证

同步提交 `8aa4eb5df26a`。按 dmoka model-check-design 执行 anchors、freeze、TLC 1.7.4、able-to-fail 和 escape-hatches。Mpmc.tla、Mpmc.cfg 和 Mpmc.frozen 对应两个生产者、两个消费者、容量 2、最多五次成功写入。生成 889 个状态，261 个不同状态，待处理 0，深度 27。死锁检查开启，Acquire、Retry、Publish、Retire、Close、Exit、Release、Done 均覆盖。冻结检查通过，无逃逸项。

| 性质 | 结果 | 在副本中触发对应违规的变异 |
| --- | --- | --- |
| Exclusive | sync | 第 33 行允许已有持有者时取得槽位 |
| NoOverwrite | sync | 第 28 行允许满队列继续写 |
| FIFO | sync | 第 50 行将读取结果替换为 0 |
| CloseSafe | sync | 第 55 行允许持有期间关闭 |
| Drain | sync | 第 28 行关闭后禁止读取 |
| RetrySafe | sync | 第 38 行重试时移动队首 |
| Lifetime | sync | 第 64 行取消释放前的退出检查 |

状态字按 B = 2²⁸ 编码为 closed × B² + head × B + count。合法容量最大为 B − 2，队首小于容量，计数不大于容量。因此加一写入不会进位，读取时计数非零，增加 B 再减一并在队首绕回时扣除 capacity × B 不会影响关闭位。最大中间值小于 2⁵⁷，分配字节数最多为 2³¹ + 120。尾部索引最多减一次容量。另见[地址和状态字算术验证](../../verification/mpmc/README.md)，TLC 直接建模解码后的字段。

读取旧快照不会取得槽位。成功 CAS 必须匹配整个状态字，即使绕回后状态相同，访问的槽位也完全由此状态决定。成功者写入 −1（发送）或 −2（接收），其他线程只能重试。槽位操作和随后的发布合并为一步，因为在此期间其他线程不能操作槽位。模型用 0 标记已退休槽位，真实代码无需清零。发送顺序以成功提交为准，消费者按提交序号校验。关闭与取得所有权使用相同的状态字。

Retry 允许保守的无效果重试。Drain 检查关闭后仍有可执行的接收步骤。Lifetime 验证遵循调用约定的线程退出与释放顺序，库不追踪句柄副本。模型不证明线程公平性、无饥饿、任意容量、错误使用原始地址的安全性或编译器对原子的实现。要求真正的顺序一致原子操作，不能使用 TinyCC 的 volatile 回退。对应真实线程检查见 [mpmc_stress.k](../../bench/diagnostics/mpmc_stress.k)。

8aa4eb5 的 CAS 失败路径多读取一次状态字。另一线程可在两次读取之间改变状态。第二次读取仅选择等待策略，不读取槽位，也不授予所有权，因此仍由 Retry 表示。该抽象不限制其他线程在重试前后执行任意个转移。保留全部冻结规则、常量和动作，重新核对锚点并运行 TLC 和七项变异检查。分类判定另见[生成代码验证](../../verification/mpmc-retry/README.md)。
