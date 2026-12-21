# MPMC 竞争失败路径验证

提交 8aa4eb5df26a。按 dmoka bounded-model-check 冻结[规则](bmc-rules.md)。使用 fabc3bd 发布编译器在工作树中执行以下命令。验证在临时目录进行，不向产品添加 C 实现。

```sh
k -o /tmp/test.c --standalone --stdlib stdlib -O0 test/stdlib/stdlib_mpmc.k
k -o /tmp/test3.c --standalone --stdlib stdlib -O3 test/stdlib/stdlib_mpmc.k
```

提取从 static 函数定义到行首右括号的完整函数体。mpmc_same_side_g4 在两个优化级别的输出逐字节相同，SHA-256 为 `844ded9c99fb39f4acda9cc9044bfe168d8dd2b336c4053fae5244e5416f2588`。mpmc_lost_race_g4 取自 O0，SHA-256 为 `fa83841d612561a236e9db6c6b4d340c0c66506320372da99a5e4c67d43fb81d`，O3 将它内联。使用 CBMC 6.11.0，--function verify --unwind 1 --unsigned-overflow-check。无循环。基础运行所有断言通过，包装器报告 NO-COVER。另加 -DCOVER 后七个反向覆盖断言均可达，包装器报告 VERIFIED。

独立符号量为有符号 64 位。容量 c 取 1 至 268435454，计数 a、b 取 0 至 c，队首 h、k 取 0 至 c−1，关闭位 x、y 独立取 0 或 1。令 B = 2²⁸，原状态为 (xB + h)B + a，后状态为 (yB + k)B + b 或任意持有标记。发送和接收各自使用 −1 和 −2。输入覆盖了实际交错的超集，没有要求两个状态相邻。用单个符号快照代替原子读取，并记录读取地址和次数。将两个等待函数替换为不同的选择标记。

| 检查 | 结果 | 单独植入并检出的变异 |
| --- | --- | --- |
| R1 仅相同角色的负值选择同类等待 | 通过 | 相等改为不等 |
| R2 关闭状态不选择同类等待 | 通过 | 关闭时返回真 |
| R3 发送仅在开放且 b > a 时选择同类等待 | 通过 | 大于改为大于等于 |
| R3 接收仅在开放且 b < a 时选择同类等待 | 通过 | 小于改为小于等于 |
| R4 一次读取状态地址 128，快照不变 | 通过 | 读取偏移增加 8 |

覆盖同类写入、异类持有、关闭、队首绕回伴随净增、净减少、计数不变但队首改变、最大容量。五次独立变异均触发相应断言。R4 的地址为代表性常量，实际代码中地址只作为参数转发。等待函数仅访问时钟，未对其耗时做证明。两条真实失败路径直接返回重试，未触碰槽位。此检查未验证底层原子库、调度公平性或整个编译器。另见[交错模型](../../specs/tla/Mpmc.md)。
