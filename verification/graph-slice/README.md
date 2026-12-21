# CSR 行记录与切片实验

[纯 K 候选](../../bench/klang/graph_slice.k)固定每批 128 行。保留现有基准和验收名单。

## 验证范围

用 dmoka bounded-model-check 的 freeze-rule.sh --check 核对 [规则](rules.md)。分别运行以下检查。

- `z3 batches.smt2` 返回 unsat、unsat、sat、unsat。沿用 [64 行模型](../graph-first/batches.smt2) 的队列前缀证明，批宽改为 128。每个偏移按原序对应整批中的一个位置或尾部中的一个位置，队尾写入不改变预读顶点。
- `z3 rows.smt2` 返回 unsat、sat、unsat、sat。给定来自同一行的两个端点，记录写入后任意其他槽写入不影响它。可对后续写入次数归纳。首边可读哨兵，空行不消费，非空行取首边后切片起点至多为行末。任意有效偏移取回相同目标。两次可满足检查覆盖末尾空行和余边。

模型假设合法只读 CSR、额外一个哨兵和有效顶点，边数至多 16000000。尾批直接遍历原半开区间。由相同的边序与[分层入队规则](../graph-layers/README.md)归纳，每次标记、有效队列、层号和距离贡献相同。这是局部模型，未验证编译器实现。

macOS JIT 差分在 graph_index 和候选每次取得 w 后打印 depth 和 w，在返回前打印 q 的有效前缀。V 取 1、127、128、129、4096、16384，含最后两行结果的输出分别为 38、4574、4610、4646、147366、589518 行，逐字节相同。

## 复测

沿用[三平台矩阵](../platforms/688aff5/README.md)的输入及对照二进制。把候选 BENCH_N 改为 500000，与 rng.k 同目录，使用 -O3 --cpu=native --lto 和 -D K_STACK_RESERVE=2147483648ull 构建。Windows 在 SSH 4090 上用 Clang 和 LLD。以空临时目录为工作目录运行编译后的 compare.k，依次传入 graph_first、graph_index、候选、fat/rslice、thin/rslice 的可执行路径。工具覆盖 out.txt，使用阻塞等待，建议从外部限制总时长。预热 5 轮，正式轮换 30 轮，每次检查完整输出。CSV 各列为程序、轮次、位置、纳秒。gs 和 g128 是同一候选。

下表为进程耗时中位数，单位毫秒。仅比较这五个程序。macOS 和 Windows 的原矩阵最快 Rust 属于 rpre64，未包含在本次局部试验中，不能用于更新全矩阵结论。

| 平台 | graph_first | graph_index | 候选 | fat/rslice | thin/rslice |
|---|---:|---:|---:|---:|---:|
| macOS | 84.245 | 79.186 | 79.478 | 81.908 | 85.358 |
| Linux | 87.674 | 89.270 | 85.065 | 80.016 | 83.264 |
| Windows | 163.808 | 117.650 | 161.532 | 163.573 | 160.394 |

三平台最终输出均为 4500000 和 12991077。Linux 候选比表中较快的原 K 节省约 3% 时间，仍比 fat/rslice 多耗时 6.3%。Windows 比 graph_index 多耗时约 37%。保留独立实验，暂不替换原实现。
