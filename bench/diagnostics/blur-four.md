# 四行高斯滤波

在 c924e33 的两种 K 实现之外新增 [blur_four.k](../klang/blur_four.k)，保留原基准与冻结清单，加入读取 benchmarks.tsv 的 paired_eval.py。测试包含输入生成、16 遍交替滤波和最终求和。四个相邻输出行原本需要 12 个横向加权和，新实现复用其中的重复计算，只计算 6 个。每个像素最后才右移四位。参见[形式化验证与逐像素测试](../../verification/blur/README.md)。

## 独立测量

Apple M6，K 使用 fabc3bd 发布编译器和 c924e33 标准库，build --offline -O3 --lto --cpu=native --standalone -D K_STACK_RESERVE=2147483648ull。Rust 1.98.1 使用 opt-level=3、codegen-units=1、panic=abort、target-cpu=native。三个 Rust 版本分别构建 thin 和 fat LTO。所有输入仅在 BENCH_N 行替换边长。主机未锁频或固定核心，有其他后台任务。

Rust 对照包含原 blur_index.rs、blur_windows.rs 和临时四行版本。四行版本基于 blur_windows.rs，取六个不可变源行切片，用 split_at_mut 连续拆出四个目标行，按相同次序计算六个 u16 横向和、四个纵向和，每个纵向和右移四位后写回。尾行调用原窗口循环。没有改动初始化、边界、交替方向或求和。为保持纯 K 提交范围，临时 Rust 源码没有入库。

[原始计时](blur-four.csv)每行对应一轮。按列顺序取九个候选，依次测试三个边长。以 Python Random(7121) 每组重新打乱名单，循环左移 0 至 8 位。首组只用最后三次预热，随后三组共 27 轮，每个候选在每个位置各出现三次。perf_counter_ns 测量 subprocess.check_output 的耗时，逐次检查退出码及标准输出字节一致。每轮记录输出 SHA-256。每个规模以同一个 Random(42) 依次做 2000 次有放回整轮重采样，每次取 27 轮，重新选出旧 K 及 Rust 各自的最短中位数。区间取排序后的第 50 和 1950 项。

| 边长 | 旧 K 最快 ms | 新 K ms | Rust 最快 ms | 旧 K / 新 K | 最快 Rust / 新 K |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1024 | 8.950 | 8.630 | 10.085 | 1.037 [0.992, 1.132] | 1.169 [1.131, 1.294] |
| 2048 | 21.821 | 20.444 | 27.816 | 1.067 [1.016, 1.094] | 1.361 [1.289, 1.402] |
| 8192 | 206.481 | 191.088 | 201.059 | 1.081 [1.039, 1.112] | 1.052 [1.009, 1.082] |

三个规模中最快的 Rust 均使用四行算法，前两项为 Thin LTO，最后一项为 Fat LTO。新 K 在较大两种尺寸相对旧 K 的收益更稳定。1024 的相对旧 K 区间包括 1。独立计时不与历史跨负载几何平均拼接。

## 评测驱动复查

在临时检出目录设置 K_EVAL_EXE 和上述 Rust 工具链后运行以下命令。blur 的七个构建输出一致，连同 push 的跨负载检查合计 11/11 通过。此轮不含临时 Rust 四行对照，边长 1024 时 blur_four.k 为 4.121 ms，blur_rows.k 为 4.522 ms，blur.k 为 4.733 ms，blur_windows.rs 为 4.668 ms。两轮绝对耗时差异较大，应比较同轮的结果。

```sh
python3.12 bench/paired_eval.py --workloads blur,push --tier fast --size small --warmup 3 --reps 30 --out audit --verify
```
