# 三平台中等规模验收

按[联合规则](../README.md)，**0/16 项完成验收**。15 项至少一项硬指标失败，calc 两项硬指标通过但区间包含 1。8 项需要复测，这个数字包括 7 项已经违反硬指标的负载。三平台各 5880 条计时，161 个程序的输出均通过固定摘要检查，101 份[输入](inputs.csv)的摘要清单逐字节相同。所有比例均为每个平台最快 Rust 的中位数除以最快 K 的中位数，超过 1 表示 K 用时较短。

| 平台 | K 中位数领先 | 区间全高于 1 | 区间全低于 1 | 等权几何平均 |
|---|---:|---:|---:|---:|
| macOS ARM64 | 14 | 11 | 0 | 1.178 |
| Linux ARM64 | 13 | 11 | 1 | 1.146 |
| Windows x64 | 14 | 10 | 0 | 1.423 |

Windows 的 interp 存在明显异常，几何平均受该项影响。不得据此推断 Windows 的计算速度优势。表中差距按未舍入数据计算。各次测试都包含启动和等待进程的时间。

| 负载 | macOS | Linux | Windows | 差距 | K 落后 | 需复测 |
|---|---:|---:|---:|---:|---|---|
| sum | 1.303 | 1.045 | 1.247 | 24.7% | 无 | 否 |
| push | 0.967 | 1.045 | 1.006 | 8.1% | macOS | 是 |
| strlist | 1.022 | 0.981 | 1.086 | 10.6% | Linux | 是 |
| records | 1.518 | 1.432 | 1.672 | 16.7% | 无 | 否 |
| tree | 1.145 | 1.435 | 1.021 | 40.5% | 无 | 是 |
| interp | 1.141 | 1.313 | 22.844 | 1902.3% | 无 | 否 |
| graph | 1.050 | 0.874 | 1.058 | 21.1% | Linux | 是 |
| words | 1.877 | 1.461 | 1.674 | 28.5% | 无 | 否 |
| particles | 1.075 | 1.136 | 1.401 | 30.3% | 无 | 否 |
| sexp | 1.025 | 1.085 | 1.163 | 13.5% | 无 | 否 |
| lru | 0.967 | 1.029 | 0.995 | 6.4% | macOS, Windows | 是 |
| scene | 1.017 | 1.049 | 1.126 | 10.7% | 无 | 是 |
| calc | 1.083 | 1.014 | 1.022 | 6.8% | 无 | 是 |
| bintrees | 1.436 | 1.513 | 1.243 | 21.7% | 无 | 否 |
| respond | 1.385 | 1.237 | 1.312 | 12.0% | 无 | 否 |
| blur | 1.179 | 0.953 | 0.992 | 23.7% | Linux, Windows | 是 |

## 运行条件与复核

macOS 27.2.1 使用 Apple M6、Apple Clang 21 和 rustc 1.100.0。Linux 使用同一台 M6 上的原生 aarch64 容器，GCC 15.2 和 rustc 1.100.1。两者取 688aff5，使用 --blocking，外层时限 7200 秒，先后执行。Windows 11 x64 用 SSH 主机 4090 的 Xeon w5-2445、Clang 22.1.8、LLD 和 rustc 1.98.1，使用默认等待。Windows 完整矩阵取 08d6e06，和 688aff5 间仅涉及 DAP、相应自举和验证文件。三者均使用 -O3、native 和 LTO，Rust 分别运行 Fat 与 Thin。扩展名单依赖[历史临时 Rust 源码](../../../bench/diagnostics/linux-ffd7a64.md)。主机并非独占，部分 Windows 测量与调试器验证重叠。不同硬件、操作系统和工具链的作用不能单独分离。

```sh
d=verification/platforms/688aff5
build/k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
```

预期退出码为 1。单平台用文件名加 --linux-ffd7a64 复核各候选名和区间。

## Windows interp 的计时异常

[单项复测](windows-interp-retest.csv)使用 688aff5 再构建，150 条记录中最快 K 和 Rust 中位数分别为 89.51 和 2114.95 毫秒。用[分段程序](../../../bench/diagnostics/probe_time.k)重跑原先的五个二进制，校验输出后观察到[50 次独立测量](windows-interp-split.csv)中有 47 次在 spawn 返回后等待超过 1900 毫秒，含全部 10 次 K 运行。这里的等待包括子进程执行和系统调度。不能从这些时间分离算法成本。原始数据全部保留，复测未覆盖原表。

在 Windows 上从仓库根目录运行以下命令。指定已有矩阵目录和一个尚不存在的输出文件。分段探针只用于诊断，未计入验收。

```bat
k --jit --stdlib stdlib bench/diagnostics/probe_time.k -- D:/tmp/matrix D:/tmp/new-capture.txt
```
