# 分离游标的地址和算术检查

提交 960e536fe1ee，按 dmoka bounded-model-check 冻结[用户确认的规则](bmc-rules.md)。使用 fabc3bd 编译器执行下列命令，在临时目录检查 K 编译器输出。

```sh
k -o /tmp/test.c --standalone --stdlib stdlib -O0 test/stdlib/stdlib_mpmc.k
sed -n -E '/^static .*mpmc_(next_pos|cell|full|state_address)_g4.*\{$/,/^}/p' /tmp/test.c > /tmp/func.inc
```

四个函数定义的 SHA-256 为 eb315ff9f22670df268adadcfaacb9d8858f6c1696cce8bd19c5528f8c67bdc3。临时 CBMC 驱动将整数宏按对应有符号或无符号 64 位算术展开，对不可达分支使用恒假断言。没有执行分配器。关闭位、元数据偏移和尾游标构造由驱动建模。CBMC 6.11.0 使用 --function verify --unwind 1 --unsigned-overflow-check，基础运行 45 项检查无失败，包装器报告 NO-COVER。另以 -DCOVER 检查反向断言，六个覆盖点可达，包装器报告 VERIFIED。覆盖最小容量空队列、最大容量满队列、两种满队列方向、非满绕回、最大填充和最高合法地址。

独立输入为容量 c、队首 h、占用量 n 和地址 raw。32 ≤ c ≤ 268435454，0 ≤ h < 2c，0 ≤ n ≤ c，raw 非零且分配的最后一个字节不超过 u64 上界。令 t 为 h + n 按 2c 绕回的结果。检查对齐后两个端的元数据区间 [0,23] 和 [128,151] 互不重叠，槽位从 256 开始，最后一个字节仍在 384 + 8c 字节内。关闭后的尾游标用 t + 2⁵⁶ 表示。

| 断言 | 结果 | 单独检出的错误变体 |
| --- | --- | --- |
| W1 对齐与元数据 | 通过 | 内层模数改为 64 |
| W1 槽位地址 | 通过 | 大于等于容量误写为大于 |
| W2 推进 | 通过 | 绕回到 1 |
| W2 满队列判定 | 通过 | 颠倒第二次比较的条件 |
| W2 非空非满时槽位分离 | 通过 | 写端使用队首地址 |
| W3 关闭标记与解码 | 通过 | 最终游标多加 1 |

W4 的有界交错检查见 [WideRing](../../specs/tla/WideRing.md)。以上结果不证明任意长度的执行或整个编译器正确。
