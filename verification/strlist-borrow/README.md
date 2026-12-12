# 字符串列表借用候选

[复制版](../../bench/klang/strlist.k)在列表中存储独立字节串。[借用版](../../bench/klang/strlist_borrowed.k)用只读切片数组指向同一份源文本。源数组在拆分前完成写入，之后仅用于拆分和只读访问。所有视图都在 main 内消费，源数组的作用域覆盖全部访问。两种实现分别保留，借用版不提供脱离源数组的所有权。

## 正确性

按 dmoka bounded-model-check 流程用 freeze-rule.sh --check 检查 [rules.md](rules.md)。从仓库根目录运行以下命令。

```sh
z3 verification/strlist-borrow/words.smt2
k --jit --stdlib stdlib verification/strlist-borrow/check.k
```

Z3 的九个结果依次为 unsat、sat、unsat、unsat、unsat、sat、unsat、sat、unsat。模型以 each_split 的同一分隔符扫描为起点。扫描至 i 时，start 至 i 之前的待处理区间不含空格。分隔符和末尾只提交非空片段。两种列表在同一位置追加，旧下标保持不变。按已提交片段数归纳，列表顺序相同。假设复制操作保留字节且源数组不变，任意片段的有效偏移、端点及贡献一致。模型包含空尾、单字节尾和有效累加步骤的可达性检查。四次遍历的最大总贡献为 4240000000，使用 i64。模型不验证分配器和编译器的借用检查实现。

[独立扫描测试](check.k)枚举长度 0 至 9、字母表为空格、零字节和 255 的全部 29524 个输入。逐片段比较内容和顺序，并在每轮后核对累计结果。macOS JIT 和原生 -O3 均通过。另将借用列表从临时函数返回，编译器按 §9.2 拒绝对已离开作用域的局部源数组的引用。

## 三平台复测

沿用[原设备](../platforms/688aff5/README.md)，Windows 在 SSH 4090 上直接运行。使用[仓库内六程序模式](../../bench/diagnostics/run-medium.md)，启用 --blocking。三台机器的[输入摘要](inputs.csv)逐字节相同。每个程序通过预检，预热三轮，正式轮换 30 轮。每次均核对标准输出 SHA-256。两份 Rust 源码各保留 Fat 和 Thin LTO。表中耗时为毫秒中位数。区间按轮配对重采样 2000 次，每次重新选择两种语言各自最快的中位数。

| 数据 | K 复制 | K 借用 | 最快 Rust | Rust/K | 95% 区间 |
|---|---:|---:|---:|---:|---|
| [macOS](macos.csv) | 75.404 | 65.466 | 74.342 | 1.136 | 1.111–1.166 |
| [Linux](linux.csv) | 76.933 | 65.363 | 77.627 | 1.188 | 1.157–1.218 |
| [Windows](windows.csv) | 201.819 | 201.497 | 209.898 | 1.042 | 1.028–1.078 |

Windows 两个 Rust 程序各有一次耗时超过 1900 毫秒，全部样本保留。K 两个版本在 Windows 的中位数仅差约 0.16%，该表的区间不检验两个 K 版本之间的差异。三平台最快 K 的中位数均领先最快 Rust，平台间最大比值除以最小比值减一为 14.01%，超过 10%。下列验收命令返回 1。

```sh
d=verification/strlist-borrow
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --strlist-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
```
