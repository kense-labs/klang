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

## GCC ARM64 常量除数实验

继续使用原十项 Linux 负载。push 的原循环已有 64 位 msub，前一实验改成 32 位 msub 后，两项 i32 的打包从向量操作变成了两条位域插入。calc 的动态除数也出现了额外分支。以下实验测试缩小适用范围的效果，不能从指令差异单独确定回归原因。

- ts2 限于 GCC ARM64 可确定的 1 至 65535 常量除数。该范围可用一个 16 位立即数装载。
- ts3 进一步排除奇数和二的幂次，只留下需要剥离低位因子且余数不能直接用掩码计算的除数。

实验只涉及临时 K 生成器。复现时从 b5a6cc4 的原始 cg_values.k 开始，在 cg_div_x 的无符号余数分支中，用下面代码替换输出函数名前缀和类型后缀的两行。原有 cg_div_pure 和位置参数保持不变。

```k
        if s == IS_U64 && g_opt_aggressive && !g_cg_opts.noelide && !g_cg_opts.checked_data_stacks {
            cg_str_push_s("K_CG_REM64");
        } else {
            cg_str_push_s("k_mod_");
            cg_str_push_s(cg_int_sfx(s));
        }
```

在 cg_emit.k 的 cg_build_debug_map 调用所在条件块之后、线程预定义之前插入以下代码。示例为 ts2，ts3 将第一个宏定义的判断替换为下方条件。

```k
    if g_opt_aggressive && !g_cg_opts.noelide && !g_cg_opts.checked_data_stacks {
        cg_out_s(g_cg_predefs, "#if defined(__aarch64__) && defined(__GNUC__) && !defined(__clang__) && !defined(__TINYC__)\n");
        cg_out_s(g_cg_predefs, "#define K_CG_REM64(a,b,f,l) ((__builtin_constant_p(b) && (uint64_t)(b)-1ULL < 65535ULL) ? (uint64_t)(uint32_t)((uint32_t)(a) - (uint32_t)k_div_u64(a,b,f,l) * (uint32_t)(b)) : k_mod_u64(a,b,f,l))\n");
        cg_out_s(g_cg_predefs, "#else\n#define K_CG_REM64 k_mod_u64\n#endif\n");
    }
```

ts3 的条件为 `__builtin_constant_p(b) && (uint64_t)(b) <= 65535ULL && ((uint64_t)(b) & 1ULL) == 0 && ((uint64_t)(b) & ((uint64_t)(b)-1ULL)) != 0`。

两版在 Linux 均按上文方法进行二十轮配对测试。只有完整二进制逐字节相同时才跳过计时，ts2 跳过 push、push_grouped，ts3 还跳过 particles_scalar。各目录 binaries.sha256 是完整可执行文件摘要，code.csv 为 objcopy 单独导出 .text 后计算的 SHA-256，每三行为原版、上轮无限定常量的实验、当前实验。graph_index 的 .text 相同但完整文件有差异，因此仍计时。

|负载|ts2 耗时变化|ts3 耗时变化|
|---|---:|---:|
|sum|−5.13%|−23.94%|
|calc|+3.84%|+3.88%|
|lru_tail|+9.86%|−0.85%|
|words|+2.21%|+1.94%|

按原编号再次单独执行 Linux 求和复测，保留 macOS 和 Windows 的固定基线。新增 540 条正式记录以及 600 条 Linux 配对记录。九次候选构建中，相同程序的可执行文件摘要分别完全一致，见 [sum-builds.sha256](sum-builds.sha256)。不同批次的结果波动不能归因于这三种条件的变化。

|编号|ts2 Rust/K|三平台跨度|ts3 Rust/K|三平台跨度|
|---|---:|---:|---:|---:|
|1|1.0895|11.59%|1.1545|5.31%|
|2|1.1237|7.91%|1.3168|11.05%|
|3|1.1248|8.84%|1.3213|13.09%|

两个候选仍有回归，未修改正式编译器。Linux 原版和两版临时编译器以 -O0 和 -O3 运行 [constants.k](constants.k) 均输出 1179738，macOS 原版 JIT 同样通过。三个 Linux 编译器还比较了 remainder.k、test/codegen 下的 loop_invariant_divisors.k、loop_invariant_compound_divisors.k、loop_invariant_divisors_32.k 和 nonneg_division_wrap.k。两档优化下逐个比较标准输出、标准错误和退出码，三项预期除零的程序均返回 1，另外两项返回 0。这些程序测试没有替代形式化证明。

回放时沿用上文的 d、k 和 v。配对回放验证完整二进制摘要清单文件的哈希与测量顺序。原二进制不随仓库提供。三平台重放预期 ts2 第 1 批、ts3 第 2 和 3 批返回 1，其余返回 0。

```sh
for mode in ts2 ts3; do
    "$k" --jit --stdlib stdlib "$d/replay.k" -- "$d/$mode" "$mode"
    for i in 1 2 3; do
        "$k" --jit --stdlib stdlib "$v" -- --case-platforms sum "$d/macos$i.csv" "$d/$mode/linux$i.csv" "$d/windows$i.csv"
    done
done
```
