# Linux 求和工具链对照

在同一份 K 源码上使用现有的连续掩码求和优化。没有更改默认编译器、算法、输入、优化参数或计时边界。Linux 使用 Clang 21 的组合满足三平台门槛。默认 GCC 组合未通过。

## 正式复测

运行[原名单单项复测](../../bench/diagnostics/run-medium.md)，使用 --only sum --blocking。四份[输入清单](inputs.csv)逐字节一致。规模 16000000，三轮预热，30 轮正式计时，K 和 Rust Fat、Thin LTO 均保留。每次输出均通过原始哈希检查。macOS、Linux GCC、Linux Clang 先后在同一 ARM64 宿主机执行。Windows 直接在 SSH 4090 上执行。表中为毫秒中位数，比值取最快 Rust 除以 K。

| 平台 | K | 最快 Rust | Rust/K | 95% 区间 |
|---|---:|---:|---:|---:|
| [macOS](macos.csv) | 29.088 | 35.947 | 1.236 | 1.227–1.253 |
| [Linux GCC 15.2](linux.csv) | 30.443 | 32.231 | 1.059 | 1.030–1.083 |
| [Linux Clang 21.1.8](linux-clang.csv) | 28.370 | 32.323 | 1.139 | 1.114–1.160 |
| [Windows](windows.csv) | 136.846 | 157.249 | 1.149 | 1.123–1.173 |

Linux 第二轮将临时 Clang 21 放在 PATH 前端，设置 K_CC=clang。readelf 核实相应二进制包含 Clang 版本。Linux 两轮中两个 Rust 二进制各自的 SHA-256 均未变化。GCC 组合差距 16.72%，Clang 组合差距 8.47%。两条重放命令预期分别返回 1 和 0。

```sh
d=verification/sum-toolchain
v=bench/diagnostics/verify_0ac0f59.k
k --jit --stdlib stdlib "$v" -- --case-platforms sum "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
k --jit --stdlib stdlib "$v" -- --case-platforms sum "$d/macos.csv" "$d/linux-clang.csv" "$d/windows.csv"
```

## 交替对照与验证

为区分分批测量中的时间漂移，使用[纯 K 驱动](compare40.k)在独立临时目录内轮换运行相同二进制，按 GCC、Clang、Fat、Thin 的顺序传入四个路径。该驱动会覆盖 out.txt，运行时使用外层 180 秒超时。预热四轮后记录 [40 轮](linux-paired.csv)，每个程序在每个位置各执行十次，各次输出一致。GCC 中位数 30.096 毫秒，Clang 28.381 毫秒，后者在 39 轮中较快。额外交替实验只用于核查工具链差异，不参与三平台计分。

复核[掩码求和冻结规则](../mask-sum/bmc-rules.md)的哈希。重跑 Z3 空数组与归纳步骤及三种变异，三种运算均通过且变异都有反例。test/codegen/mask_sum.k 在 macOS JIT 和 Linux 两种原生 -O3 LTO 构建均输出 ok。形式化结论仅覆盖[已有算术模型](../mask-sum/README.md)，不证明编译后端或速度。Rust 对照仅限原名单两种构建。

从 688aff5 的三平台原矩阵逐项提取全部 16 个负载，新命令得到的中位数比值、差距及两项硬门槛判定均与完整重放一致。另测空名称、未知名称、负载不符、重复平台、空文件、仅表头、缺行、额外行、槽位、哈希和候选名篡改，均被拒绝。
