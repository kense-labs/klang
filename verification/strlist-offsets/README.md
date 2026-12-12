# 字符串列表结束偏移版

[纯 K 候选](../../bench/klang/strlist_offsets.k)在原文本建立后按序记录每个空格的位置。每项只需一个 u32。起点是零或上一项加一，结束位置不包含空格。该表示依赖生成器保证每个词非空且后接一个空格。需要处理连续分隔符或末尾没有分隔符的输入时应使用[借用版](../strlist-borrow/README.md)或原复制版。

## 正确性

按 dmoka bounded-model-check 流程使用 freeze-rule.sh --check 核对 [rules.md](rules.md)。从仓库根目录运行以下命令。

```sh
z3 verification/strlist-offsets/offsets.smt2
k --jit --stdlib stdlib verification/strlist-offsets/check.k
```

五个 unsat 分别检查空输入、偏移追加与前缀不变量、词内无分隔符、单词贡献和累加步骤。最后两个 sat 说明单个最短词和最大规模最后一项可达。按词数归纳，前 k 个词占用 4k 至 21k 字节。新词中不会遇到空格，每次追加一个结束偏移，保留此前全部下标，最大偏移为 41999999。每一轮从零开始，同一片段的长度和端点保持一致。四轮累计至多 2112000000。模型假定文本保持不变，未对编译器本身建模。

独立差分程序对空输入和一至三个词的所有长度组合逐词比对全部字节及每轮累加值。macOS JIT 和原生 -O3 均通过 6175 例。三个完整 K 程序在 N 为 0、1、2、17、257、400000 时的 JIT 标准输出逐字节相同。

## 七程序同场验收

按[复测说明](../../bench/diagnostics/run-medium.md)使用 --strlist-offsets 和 --blocking。沿用[历史矩阵](../platforms/688aff5/README.md)的硬件和工具链，Windows 在 SSH 4090 上直接执行，macOS 与 Linux 先后运行。三份[输入摘要](inputs.csv)逐字节相同。N 为 2000000，每个程序通过预检后预热三轮，正式轮换 35 轮，每个程序在每个位置出现五次，共 735 条正式计时。每次均校验标准输出摘要。Rust 保留复制和借用两种实现的 Fat 和 Thin LTO。Windows 计时期间观察到其他 rustc 进程，K 借用版和 Rust Fat 借用版各有一次超过 1900 毫秒，全部保留。

下表为进程耗时中位数，单位毫秒。最后两列固定使用偏移版 K，对照每个平台最快 Rust。按轮配对重采样 2000 次，各次重新选择最快 Rust。

| 数据 | K 复制 | K 借用 | K 偏移 | 最快 Rust | Rust/K | 95% 区间 |
|---|---:|---:|---:|---:|---:|---|
| [macOS](macos.csv) | 79.026 | 69.502 | 69.570 | 79.067 | 1.137 | 1.099–1.233 |
| [Linux](linux.csv) | 92.256 | 81.461 | 83.797 | 95.148 | 1.135 | 1.074–1.203 |
| [Windows](windows.csv) | 201.225 | 200.221 | 178.983 | 212.813 | 1.189 | 1.142–1.234 |

固定偏移版跨平台差距为 4.72%。按各平台最快 K 计算时，macOS 和 Linux 的借用版领先，Windows 的偏移版领先，三个比值分别为 1.138、1.168、1.189，差距为 4.52%。两种方式均满足差距不超过 10%、各项中位数不落后且置信区间下界高于 1。以下两条验收命令均返回 0。该结论只覆盖字符串列表。

```sh
d=verification/strlist-offsets
v=bench/diagnostics/verify_0ac0f59.k
k --jit --stdlib stdlib "$v" -- --offset-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
k --jit --stdlib stdlib "$v" -- --offset-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --fixed
```
