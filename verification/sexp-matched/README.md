# S 表达式同顺序对照

在[原七项实验](../sexp-roots/README.md)基础上，保留全部原程序，并为 Rust Box 和 Arena 分别增加逐根遍历的 Fat 和 Thin LTO 构建。K 驱动先校验替换规模后的源文件哈希，再交换临时副本的两层循环头。逐文件 diff 确认只有循环头变动。三平台的[输入清单](inputs.csv)逐字节一致。全部输出哈希一致。

沿用[遍历模型](../sexp-roots/schedule.smt2)的组宽 1 和[轮换模型](../graph-51/rotation.smt2)的 11 项实例。Z3 重放前者得到五次 unsat、一次 sat、一次 unsat，后者得到三次 unsat 和一次 sat。模型检查调度性质，源码变换另由差异检查及程序输出验证。旧七项数据和篡改首行槽位的数据均被新模式拒绝。

每平台 N 为 100000，阻塞计时，预热三轮后记录 33 轮。macOS 和 Linux ARM64 在同一主机先后运行，Windows x64 在 SSH 4090 实机运行。表中均为本轮中位数，单位毫秒。固定 K 为 sexp_roots.k，区间按轮重采样并重新选择八个 Rust 对照中的最快者。

| 平台 | K 固定链接 | K 逐根 | Rust 原顺序最快 | Rust 逐根最快 | Rust/K | 95% 区间 |
|---|---:|---:|---:|---:|---:|---|
| [macOS](macos.csv) | 362.19 | 278.15 | 392.73 | 289.07 | 1.039 | 1.007–1.092 |
| [Linux](linux.csv) | 375.56 | 296.45 | 412.49 | 310.78 | 1.048 | 1.013–1.074 |
| [Windows](windows.csv) | 654.63 | 507.48 | 750.46 | 562.57 | 1.109 | 1.075–1.119 |

两种语言均从逐根遍历获益。最快 Rust 均为逐根 Arena，Linux 使用 Thin LTO，其余使用 Fat LTO。最大比值除以最小比值减一为 6.67%。固定 K 和自动选择模式均通过。结果只适用于本负载、这些构建和设备。

按[运行说明](../../bench/diagnostics/run-medium.md)生成数据。重放命令如下。

```sh
d=verification/sexp-matched
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --sexp-matched-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --fixed
```
