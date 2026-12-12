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
