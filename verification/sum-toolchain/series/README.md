# 求和连续三批复测及 Linux 求余实验

固定三个编号，各编号独立执行一次默认工具链复测。使用 db95712 的工作区、已有的 macOS 本机编译器、Windows 688aff5 编译器及 Linux b2420eb 编译器。macOS 和 Linux ARM64 在同一宿主机交替执行，Windows x86-64 在 SSH 4090 主机按编号连续执行。每次构建 1600 万个 i32 元素的原始 sum.k、Fat 和 Thin LTO Rust。使用 [单项复测命令](../../../bench/diagnostics/run-medium.md) 的 --only sum --blocking 模式，外层限时。各输入清单与[既有清单](../inputs.csv)一致，三轮预热后完整轮换三十轮。默认组共 810 行。编译器及系统版本沿用[工具链对照](../README.md)中的默认组合。

|编号|macOS Rust/K|Linux GCC Rust/K|Windows Rust/K|跨度|仅换 Linux 候选后的 Linux Rust/K|替换后跨度|
|---|---:|---:|---:|---:|---:|---:|
|1|1.2158|1.0717|1.1847|13.448%|1.1790|3.118%|
|2|1.2126|1.0667|1.1858|13.683%|1.1022|10.014%|
|3|1.2242|1.0973|1.1683|11.563%|1.1019|11.102%|

默认组三批比值都超过 1，区间均未跨 1，但三批跨度均超 10%。候选是随后单独进行的 Linux 实验，新增 270 行，按编号复用前面的 macOS 和 Windows 基线，仅第一批满足阈值。没有在三平台统一启用候选，不能据此更新历史验收状态。

## 实验范围

对照 GCC 15.2 和 Clang 21 的 ARM64 指令发现，数组初始化时，前者对取余中的商乘常量 1000 使用三条移位相加再移位相减。临时 K 代码生成器保持 64 位无符号除法，将小除数余数写为低 32 位乘减，GCC 在原 sum.k 上生成一条 32 位 msub。连续掩码求和循环保持原样。

为复现实验，在隔离的源码副本中找到 src/k/compiler/cg_values.k 的 cg_div_x。对无符号取余分支，在开始生成 k_mod_ 调用前插入以下 K 代码，并在调用的右括号之后追加 `if narrow { cg_str_push_c(41); }`。用原编译器重新生成自举文件并链接临时编译器。实测临时副本也在有符号分支生成器中插入了相同条件，该分支中 IS_U64 恒不成立。没有修改 C 运行时。

```k
        let narrow = s == IS_U64 && g_opt_aggressive && !g_cg_opts.noelide && !g_cg_opts.checked_data_stacks;
        if narrow {
            cg_str_push_s("((uint64_t)(");
            cg_str_push_str(b);
            cg_str_push_s(") - 1ULL < 4294967295ULL ? (uint64_t)(uint32_t)((uint32_t)(");
            cg_str_push_str(a);
            cg_str_push_s(") - (uint32_t)((uint64_t)(");
            cg_str_push_str(a);
            cg_str_push_s(") / (uint64_t)(");
            cg_str_push_str(b);
            cg_str_push_s(")) * (uint32_t)(");
            cg_str_push_str(b);
            cg_str_push_s(")) : ");
        }
```

[remainder.k](remainder.k) 以除法和全宽乘减作对照，检查 132 个端点组合、30 万组生成输入、取余和复合赋值操作数调用次数。原版与临时版 Linux 原生 -O0、-O3 都打印 900396。测试时 rng.k 与测试文件同目录，归档版改用仓库相对路径。该测试没有穷举 u64 或覆盖除零路径。原有 [mask-sum](../../mask-sum/README.md) 规则哈希和三份 Z3 模型已复核，仅适用于掩码求和，没有为新求余路径作形式化证明。

## 其他负载

[pairs](pairs) 使用 [compare40.k](../compare40.k) 传两个程序，预热两轮后测二十轮，轮换顺序。原程序来自既有 Linux 完整矩阵，候选重编同目录同输入，均使用 -O3 --cpu=native --lto。驱动每次比较完整输出。两程序共 400 条耗时，没有输出摘要，仅用于初筛。候选在 sum 有 17 轮耗时更低，中位数下降 4.33%。push 只有 4 轮更低，中位数上升 3.94%，calc 上升 2.69%。这些数据不足以支持全局启用，未合入代码生成器。

## 重放

在仓库根目录设置 k 为可执行编译器路径。单项跨平台检查返回 1 表示有门槛未通过。下面仅 candidate1 预期返回 0。

```sh
d=verification/sum-toolchain/series
v=bench/diagnostics/verify_0ac0f59.k
for i in 1 2 3; do
    for mode in linux candidate; do
        "$k" --jit --stdlib stdlib "$v" -- --case-platforms sum "$d/macos$i.csv" "$d/$mode$i.csv" "$d/windows$i.csv"
    done
done
"$k" --jit --stdlib stdlib "$d/replay.k" -- "$d/pairs"
"$k" --jit --stdlib stdlib "$d/remainder.k"
```
