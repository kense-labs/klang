# Linux ARM64 中等规模复测

以 1cfbfc0 的 [16 项清单](../benchmarks.tsv)为基线，取各行第 5 列的中等规模。Apple M6 上的 Linux aarch64 虚拟机容器，12 个逻辑 CPU 可用。K 的前端在 macOS 运行，使用已验证三阶段自举一致的编译器、该提交的标准库和 -O3 --standalone，生成独立源码。Linux 内用 GCC 15.2.0 编译链接，-O3 -flto -march=native -DK_STACK_RESERVE=2147483648ull -lm -pthread。运行时进程栈上限 65536 KiB。验证范围是 Linux 后端和生成程序，未在 Linux 上自举编译器。

Rust 1.100.1，LLVM 23.1.5，opt-level=3、codegen-units=1、panic=abort、target-cpu=native，分别以 Fat 和 Thin LTO 构建。沿用[上轮](s2-07922e1.md)的候选集合，包含清单外的 local、ppush、plocal、dense 和 blur_four 五个算法对照。共 26 个 K 和 70 个 Rust 构建。临时 Rust 源码未入库。两种后端对 native 的特性识别可能不同，平台与版本也和 macOS 测量不同，不能直接归因于语言。

[逐次计时](linux-1cfbfc0.csv)包括进程启动。先逐一检查退出码和原始输出，再以 Python 3.14.4 Random(12213) 按表格顺序打乱各组起始排列，先预热 3 轮，再以所有候选循环移位的完整轮换为一组，正式轮数向上取整至不小于 30。每次验证原始输出与同组参考一致，且 SHA-256 与首轮记录一致。运行期间还有编译、模型检查和候选筛选任务，未锁频或固定核心。下表以毫秒为单位，每种语言取最快中位数，Rust/K 大于 1 表示 K 用时更短。

|负载|规模|轮数|最快 K|K|最快 Rust|Rust|Rust/K 和 95% 区间|
|---|---:|---:|---|---:|---|---:|---:|
| sum | 16000000 | 30 | K/sum.k | 30.837 | fat/sum.rs | 31.879 | 1.034 [1.026, 1.038] |
| push | 16000000 | 33 | K/push_grouped.k | 30.411 | thin/plocal.rs | 32.902 | 1.082 [1.055, 1.089] |
| strlist | 2000000 | 30 | K/strlist.k | 74.681 | thin/strlist_borrowed.rs | 75.556 | 1.012 [0.991, 1.025] |
| records | 4000000 | 30 | K/records_var.k | 81.950 | thin/records.rs | 117.839 | 1.438 [1.415, 1.449] |
| tree | 20 | 30 | K/tree.k | 20.041 | thin/tree_arena.rs | 28.781 | 1.436 [1.372, 1.476] |
| interp | 20 | 30 | K/interp.k | 4.137 | thin/interp_arena.rs | 5.878 | 1.421 [1.224, 1.512] |
| graph | 500000 | 32 | K/graph_csr.k | 117.407 | fat/graph_csr.rs | 105.495 | 0.899 [0.845, 1.049] |
| words | 4000000 | 30 | K/words.k | 170.572 | fat/words_open.rs | 243.143 | 1.425 [1.281, 1.560] |
| particles | 1000000 | 30 | K/particles_scalar.k | 125.401 | thin/particles_scalar.rs | 139.220 | 1.110 [1.082, 1.143] |
| sexp | 100000 | 30 | K/sexp_links.k | 330.833 | thin/sexp_arena.rs | 368.225 | 1.113 [1.078, 1.141] |
| lru | 8000000 | 32 | K/lru_dense.k | 289.181 | thin/dense.rs | 237.418 | 0.821 [0.716, 0.872] |
| scene | 14 | 30 | K/scene.k | 52.587 | thin/scene_arena.rs | 54.929 | 1.045 [0.981, 1.075] |
| calc | 400000 | 30 | K/calc.k | 118.353 | fat/calc_arena.rs | 120.820 | 1.021 [0.988, 1.063] |
| bintrees | 17 | 30 | K/bintrees.k | 41.077 | thin/bintrees_arena.rs | 62.611 | 1.524 [1.455, 1.557] |
| respond | 400000 | 30 | K/respond_stream.k | 117.437 | fat/respond_stream.rs | 147.602 | 1.257 [1.221, 1.282] |
| blur | 2048 | 36 | K/blur_rows.k | 13.851 | fat/blur_four.rs | 12.940 | 0.934 [0.888, 0.956] |

16 项的 Rust/K 几何平均为 1.141 [1.117, 1.151]。K 用时中位数较低的有 13 项，区间下界高于 1 的有 10 项。

graph、lru、blur 的中位耗时高于 Rust。graph 的区间包含 1，lru 和 blur 的区间上界均低于 1。strlist、scene、calc 的区间也包含 1。此处保留全量结果，后面的补充实验不计入几何平均。

纯 K 复算和独立统计计算的中位数、比值及区间在相对误差 10⁻¹⁰ 内一致。16 份损坏记录和 3 种错误命令参数均被拒绝，三份历史记录的复算结果保持不变。

[纯 K 校验器](verify_0ac0f59.k)固定检查该次运行的输入规模、候选名、轮次、位置、哈希和时间值。每个轮换组的每个程序必须在每个位置各出现一次。以种子 3419 的 xorshift64 整轮有放回重采样 2000 次，每次重选各语言的最快候选。几何平均中各负载等权，以相同采样编号合并。区间取排序后的第 50、1950 项，表示组内波动。校验器可以复核记录一致性，无法独立证明参考输出正确。

```sh
k build --offline --standalone --stdlib stdlib -O3 -o /tmp/verify-times bench/diagnostics/verify_0ac0f59.k
/tmp/verify-times bench/diagnostics/linux-1cfbfc0.csv --linux-1cfbfc0
```

## 独立 LRU 对照

本次另测 [分列布局](../klang/lru_columns.k)和[每批八个索引](../klang/lru_batch.k)，不回填主表。[验证记录](../../verification/dense-lru/README.md)包括模型、差分检查和边界。使用原版 lru_dense.k 和两个候选，输入均为 800 万次。每份 K 源码用上文 GCC 编译，并额外用 macOS 上的 Zig 0.16.0 提供的 Clang 交叉编译同一份独立源码，-target aarch64-linux-gnu -mcpu=apple_m1 -O3 -flto，栈宏和链接库不变。两种后端的目标 CPU 选项不同。

每种布局另测同算法 Rust 的两种 LTO。rflat 将 prev 和 next 分别存为 u32 数组，值使用 i32 数组。rbatch 在 rflat 上用两个长度为 8 的数组先生成索引和失效标志，再按原顺序处理。12 个程序的六行输出逐字节相等。[原始计时](linux-lru-1cfbfc0.csv)先预热三轮，再按 Random(412) 重排三组，每组 12 轮。以 Random(1847) 的 choices 做 2000 次整轮配对重采样，区间取法同上。

|布局|K GCC|K LLVM|Rust Thin|Rust Fat|同布局最快 Rust / K GCC 和 95% 区间|
|---|---:|---:|---:|---:|---:|
| k_lru_dense | 151.676 | 134.079 | 114.427 | 120.269 | 0.754 [0.702, 0.831] |
| k_lru_columns | 120.811 | 116.229 | 85.708 | 82.247 | 0.681 [0.616, 0.725] |
| k_lru_batch | 129.855 | 122.496 | 95.124 | 97.420 | 0.733 [0.697, 0.765] |

GCC 下分列布局相对原布局加速 1.255 [1.117, 1.357] 倍。分列再加批处理的加速比为 0.930 [0.875, 1.013]，没有额外收益证据。三种布局中最快 Rust / 最快 K GCC 为 0.681 [0.619, 0.725]。分列布局对 Rust 同样有利，未解决 Linux 上的差距。主表与独立复测的绝对耗时波动较大，比较仅限同组。

## 统一目标 CPU 的补充实验

[逐轮记录](linux-matched-1cfbfc0.csv)中 K 继续使用上述 LLVM 交叉编译选项，Rust 将 target-cpu 也设为 apple-m1。分别使用主表中图遍历的 CSR 对照、全部三种模糊滤波实现和三个稠密 LRU 布局。该目标是虚拟机中的指令集选择，宿主机仍为 M6。两侧编译器版本及调优策略有差异。

每项先预热三轮，图遍历正式测 30 轮，模糊滤波和 LRU 各 36 轮。Random(6224) 重排各组，循环轮换位置。每次执行校验原始输出和主表 SHA-256。按下表顺序用 Random(9021) 的 choices 做 2000 次整轮重采样，其余方法同主表。

|负载|最快 K|K|最快 Rust|Rust|Rust/K 和 95% 区间|
|---|---|---:|---|---:|---:|
| graph | llvm_graph_csr | 81.940 | m1fat_graph_csr | 82.859 | 1.011 [0.985, 1.041] |
| blur | llvm_blur_four | 12.399 | m1fat_blur_four | 12.991 | 1.048 [1.033, 1.066] |
| lru | llvm_lru_columns | 271.168 | m1thin_rflat | 229.723 | 0.847 [0.798, 1.006] |

统一目标 CPU 的复测中，blur 的区间支持 K 领先。graph 和 lru 均跨 1，lru 的 K 中位耗时仍较高。不同轮次的时间差异很大，不能从这两张表推断更换后端的净收益。后续需要先控制 LRU 测量的主机负载和内存分配差异，再判断主要开销。
