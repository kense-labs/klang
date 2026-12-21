# 同步通道的有限重试

同步提交 `5f4ee38faa9b`。按 dmoka model-check-design 流程对 Blocking.tla、Blocking.cfg、Blocking.frozen 运行 anchors、freeze check、TLC 1.7.4、able-to-fail 和 escape-hatches。共生成 3840 个状态，2016 个不同状态，队列剩余 0，深度 23，开启死锁检查。Close、Done、Fail、RetryRead、RetrySend、Send、Take 全部可达。

两个发送者各持一个不同的有效载荷，一个消费者循环读取，第三方可随时关闭，容量 1。每次调用有八次快速尝试。计数到 8 即表示已进入等待，满或空时不再允许快速尝试。等待就绪和快速成功共用锁内的 Send、Take 转移。发送失败可表示关闭、超限或分配失败。测试使用可解码的定长值。

| 性质 | 结果 | 独立变异使对应性质失败 |
| --- | --- | --- |
| RetryOnly | sync | 第 27 行删除满队列条件 |
| Bounded | sync | 第 32 行读重试允许等于上限 |
| Once | sync | 第 37 行允许成功发送方再次提交 |
| Terminal | sync | 第 37 行允许失败方再次提交 |
| FIFO | sync | 第 50 行取走消息但不记录 |
| NoLate | sync | 第 38 行取消关闭检查 |
| Drain | sync | 第 49 行关闭后禁止取出 |

FIFO 检查已接收前缀与剩余队列拼接后等于入队历史，结合 Once 排除重复接收。Drain 只要求此时仍有可执行的取出动作。模型将底层等待和唤醒折叠为最终的锁内操作，不能证明调度公平、等待一定结束、实际时钟精度、资源回收或任意并发规模。满时的超限错误与其他终止错误共用 Fail，模型允许任意未完成的发送失败，覆盖队列已满时的立即超限拒绝。原有异步接口及其取消逻辑未改动。

真实代码在 stdlib/channel.k 第 243–248 和 254–259 行分别以有限循环和 join 实现回退。测试见 test/stdlib/stdlib_channel_blocking.k 和 bench/diagnostics/channel_blocking.k。后者无参数时启动两个发送者，各发送 1000 条，按来源校验顺序，再分别在满和空时延迟关闭。线程调度可能使关闭提前到达，因此压力测试不单独证明某个具体交错发生。
