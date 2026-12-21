# 分离游标的 MPMC 验证

同步提交 960e536fe1ee。依据 dmoka model-check-design，两个发送者和两个接收者分别竞争本端的原子标记，关闭方竞争发送端标记。容量小于 32 的单状态字路径仍见 [Mpmc](Mpmc.md)。[冻结规则与地址验证](../../verification/wide-ring/README.md)覆盖切换后的布局。

TLC 1.7.4，两组均检查死锁，剩余队列为 0，九个动作均可达。WideRing.frozen 固定第一组。第二组增加容量和写入上限，保留所有性质。可用 model-check-design.sh specs/tla/WideRing.tla --config specs/tla/WideRing32.cfg --workers 4 复现第二组。

| 配置 | 容量 | 写入上限 | 生成状态 | 不同状态 | 深度 |
| --- | ---: | ---: | ---: | ---: | ---: |
| WideRing.cfg | 2 | 5 | 2059 | 628 | 34 |
| WideRing32.cfg | 32 | 65 | 28844534 | 7245023 | 394 |

容量 2 是分离算法的缩小模型，实际分派到此算法的最小容量为 32。以下变异只在基础配置的副本中逐个施加，每项均触发对应违规。anchors 和 freeze check 均通过。

| 性质 | 结果 | 触发违规的变异 |
| --- | --- | --- |
| Exclusive | sync | 第 32 行跳过写入者互斥 |
| Separate | sync | 第 28 行改为写队首 |
| NoOverwrite | sync | 第 41 行无读者持有标记时忽略满 |
| Published | sync | 第 50 行无写者持有标记时忽略空 |
| FIFO | sync | 第 52 行返回未发布的序号 |
| CloseSafe | sync | 第 65 行关闭不等待写入者 |
| Drain | sync | 第 50 行禁止关闭后读取 |
| RetrySafe | sync | 第 59 行重试时推进队首 |

游标按两倍容量绕回。对端只能在本端的缓存范围已用尽时被重新观察。Store 和 Load 把成功检查与槽位访问合并，写入者在发布前保留占用状态，读取者在退休前保留读取值。并行的对端操作只能增加可写空间或已发布前缀。关闭保持最终尾游标，关闭位用成功发送数量加一表示。队列满和空时的失败重试合并在 Retry 中，包括不改变状态的争用。发布与释放本端标记合并。已关闭后的重复关闭和发送失败视为无效果。

模型不检查调度公平性、时钟耗时、原子库实现或错误释放。Drain 只要求存在可执行的接收步骤。调用方须等所有线程退出再释放。真实交错测试见 [mpmc_close.k](../../bench/diagnostics/mpmc_close.k) 与 [mpmc_stress.k](../../bench/diagnostics/mpmc_stress.k)。
