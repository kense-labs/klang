# 递归算术解析的运算符查表与数字首位复用

[候选](../../bench/klang/calc_table.k)保留[原版](../../bench/klang/calc.k)的表达式树、括号节点、局部池、错误返回和统计。生成运算符时以四字节表代替分支链。解析数字时复用已经读到的字节，随后仍执行原来的循环，不限定数字位数。两项改动都计入进程总耗时，结果不能单独归因于解析器。

## 正确性

用 dmoka bounded-model-check 的 freeze-rule.sh --check 核对[规则](rules.md)。从仓库根目录执行以下检查。

```sh
z3 verification/calc-table/steps.smt2
k --jit --stdlib stdlib verification/calc-table/check.k
```

前三个 unsat 覆盖全部 u64 随机状态下的运算符选择、首位数字值和游标、进入后续循环时的判断。三个 sat 分别检查最大位置处的 EOF、末位数字和连续数字能够出现。首位一定在 0 至 9，原地推进不会超过长度。进入后续循环时状态相同，故其余迭代和错误处理沿用原逻辑。模型不证明完整递归程序或编译器。K 独立检查覆盖四个索引和长度 0 至 2 的全部 65793 个字节串，在 macOS JIT 和原生 -O3 下通过。

另在两版本临时副本中把 N 改为 4096，在 run_one 返回后插入以下记录。

```k
print(i, " ", text[..], " | ", seed, " ", s, " ", pos, " ", nodes, " ", v, " ", err);
```

macOS JIT 和原生 -O3 共四份输出逐字节相同，每份含 4104 行，SHA-256 为 `c7d0880a7aa26309b54f6aa90c0f340fbe7fe6ac77a0e4698f1d35bcbaa6044b`。覆盖 2650 个成功输入以及 61 个 EOF、628 个括号、584 个非法标记和 173 个除零错误。

## 同名单复测

按[运行说明](../../bench/diagnostics/run-medium.md)使用 --calc-table 与 --blocking，沿用[原设备与工具链](../platforms/688aff5/README.md)。macOS 和 Linux 顺序运行。Windows 直接通过 SSH 4090 执行，主机存在并发任务。[输入清单](inputs.csv)在三平台逐字节相同。每台机器预检六个程序，随后预热 3 轮、正式轮换 30 轮，每次检查完整标准输出摘要。Rust 包含 Box 和 Arena 两种表示各自的 Fat 和 Thin LTO。单位为毫秒，区间按轮配对重采样 2000 次并重新选择各语言最快中位数。

### 首轮

| 数据 | K 原版 | K 查表 | 最快 Rust | 最快 Rust/K | 区间 | 固定查表版区间 |
|---|---:|---:|---:|---:|---|---|
| [macOS](macos.csv) | 138.734 | 131.767 | 142.148 | 1.079 | 1.007–1.128 | 0.996–1.128 |
| [Linux](linux.csv) | 159.561 | 143.420 | 162.500 | 1.133 | 1.050–1.301 | 1.048–1.301 |
| [Windows](windows.csv) | 227.364 | 230.626 | 240.107 | 1.056 | 1.035–1.095 | 1.020–1.093 |

按每种语言最快的中位数验收，差距为 7.29%，返回 0。限定三平台使用同一个查表版时差距为 8.83%，macOS 的区间跨 1，返回 3。Windows Thin Box 有一个样本超过 1900 毫秒，未剔除。

```sh
d=verification/calc-table
v=bench/diagnostics/verify_0ac0f59.k
k --jit --stdlib stdlib "$v" -- --calc-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
k --jit --stdlib stdlib "$v" -- --calc-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --fixed
```

### 第二轮

首轮固定版的 macOS 区间跨 1，因此在三个平台分别重新构建全部六个程序。输入摘要与首轮逐字节相同。两轮独立报告，不混合不同轮次的平台数据。Windows 有一条超过 1900 毫秒的样本，保留在内。

| 数据 | K 原版 | K 查表 | 最快 Rust | Rust/K | 最快版区间 | 固定查表版区间 |
|---|---:|---:|---:|---:|---|---|
| [macOS](repeat/macos.csv) | 111.451 | 111.332 | 117.594 | 1.056 | 1.040–1.075 | 1.034–1.075 |
| [Linux](repeat/linux.csv) | 127.033 | 115.425 | 129.157 | 1.119 | 1.066–1.182 | 1.066–1.182 |
| [Windows](repeat/windows.csv) | 213.977 | 210.585 | 232.212 | 1.103 | 1.081–1.114 | 1.075–1.114 |

将上面的 d 改为 verification/calc-table/repeat 后，两条命令均返回 0。三平台 K 中位数最快的均为查表版，最快 Rust 均为 Thin Arena。平台间比值差距为 5.94%，三平台区间均高于 1。这里比较 K 与 Rust，未检验两个 K 实现之间的差距是否显著。保留原版，未改变其他负载的验收结果。
