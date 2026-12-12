# 纯 K 通道改动后的配对基准

测试提交为 `3443cb66e52439f0bf269de02b25dd4a9e52d090`。本记录使用 Apple M6、macOS 27.2.1、Apple Clang 21.0.0、Rust 1.98.1（48a229cea）、Python 3.12.16。K 使用 Release 编译器与同版本的 stdlib、tcclib。Rust 使用冻结清单指定的工具链和 fat LTO。未比较其他 Rust 版本、thin LTO 或其他平台。

每个工作负载有两个规模，每个规模预热两对，测量七对。两轮调换初始顺序，每轮内交替执行。表中 Rust / K 大于 1 表示 K 用时较少。区间来自配对时间比的自助采样。总体值对各规模等权，不能用来推断单项都领先。这些工作负载不涉及通道，结果用于衡量语言整体表现，不能把差距归因于通道改动。

## 复现

从仓库根目录运行。设置 K_EXE 为带 stdlib 和 tcclib 的 K 发行版可执行文件绝对路径。将 Rust 1.98.1 的 bin 目录置于 PATH 首位。清单锁定的 calc.k 与 graph_csr.k 来自 edb1b31，后来的工作区版本哈希已不同。以下命令只在临时副本还原这两份输入，由驱动检查整个清单。

```sh
set -eu
out=$(mktemp -d)
git archive 3443cb6 bench scripts | tar -x -C "$out"
for name in calc graph_csr; do
    git show "edb1b31:bench/klang/$name.k" > "$out/bench/klang/$name.k"
done
cd "$out"
for first in k rust; do
    PYTHONPATH=bench python3.12 -c 'import paired,sys; sys.exit(paired.main(sys.argv[1:]))' \
        --exe "$K_EXE" --cc /usr/bin/clang --rustc "$(command -v rustc)" \
        --out "$out/$first" --first "$first" --extreme-rust --k-flags="-O3 --lto --cpu=native"
done
```

两轮整体时间比分别为 1.179 和 1.197。同算法计分组分别为 1.019 和 1.010。两种顺序下，calc 的两个规模和 logscan 的大规模输入都慢于 Rust。

## K 先运行

| Workload | Series | Size | K median ms | Rust median ms | Rust / K with 95% interval |
| --- | --- | ---: | ---: | ---: | ---: |
| sum | matched score | 1000000 | 3.797 | 3.909 | 1.026 [0.996, 1.053] |
| sum | matched score | 16000000 | 33.770 | 35.174 | 1.033 [1.018, 1.047] |
| calc | matched score | 100000 | 27.792 | 25.597 | 0.915 [0.910, 0.922] |
| calc | matched score | 400000 | 108.431 | 101.458 | 0.930 [0.914, 0.948] |
| graph-csr | matched score | 100000 | 11.106 | 12.654 | 1.111 [1.074, 1.145] |
| graph-csr | matched score | 500000 | 62.169 | 69.640 | 1.130 [1.112, 1.153] |
| logscan | matched score | 100000 | 1.710 | 1.830 | 1.065 [1.048, 1.092] |
| logscan | matched score | 2000000 | 12.236 | 11.904 | 0.966 [0.949, 0.985] |
| blur-rows | matched holdout | 1024 | 4.239 | 4.330 | 1.019 [0.987, 1.047] |
| blur-rows | matched holdout | 2048 | 13.381 | 13.658 | 1.070 [1.014, 1.148] |
| sexp-owned | idiomatic holdout | 20000 | 78.607 | 104.652 | 1.325 [1.296, 1.348] |
| sexp-owned | idiomatic holdout | 100000 | 332.004 | 457.114 | 1.325 [1.285, 1.360] |
| lru-open | matched holdout | 2000000 | 26.765 | 27.668 | 1.030 [1.025, 1.035] |
| lru-open | matched holdout | 8000000 | 119.604 | 121.768 | 1.015 [1.006, 1.025] |
| file-copy | matched holdout | 1048576 | 1.705 | 1.745 | 1.011 [0.965, 1.063] |
| file-copy | matched holdout | 8388608 | 2.748 | 2.869 | 1.004 [0.944, 1.068] |
| respond-dto | idiomatic score | 100000 | 28.805 | 57.600 | 2.029 [1.993, 2.073] |
| respond-dto | idiomatic score | 400000 | 110.045 | 221.734 | 2.014 [2.009, 2.019] |
| word-count | idiomatic score | 500000 | 16.180 | 25.106 | 1.575 [1.546, 1.613] |
| word-count | idiomatic score | 4000000 | 121.058 | 213.378 | 1.756 [1.744, 1.769] |

- matched score 1.019 [1.012, 1.027]
- overall (all workloads) 1.179 [1.171, 1.187]
- matched holdout 1.025 [1.006, 1.043]
- idiomatic holdout 1.325 [1.300, 1.347]
- idiomatic score 1.833 [1.820, 1.848]

## Rust 先运行

| Workload | Series | Size | K median ms | Rust median ms | Rust / K with 95% interval |
| --- | --- | ---: | ---: | ---: | ---: |
| sum | matched score | 1000000 | 3.543 | 3.466 | 1.086 [1.044, 1.124] |
| sum | matched score | 16000000 | 32.343 | 34.106 | 1.051 [1.046, 1.055] |
| calc | matched score | 100000 | 26.641 | 24.427 | 0.913 [0.908, 0.918] |
| calc | matched score | 400000 | 100.495 | 91.050 | 0.907 [0.902, 0.914] |
| graph-csr | matched score | 100000 | 10.233 | 11.171 | 1.107 [1.086, 1.138] |
| graph-csr | matched score | 500000 | 56.443 | 60.986 | 1.086 [1.080, 1.092] |
| logscan | matched score | 100000 | 1.952 | 1.913 | 0.979 [0.950, 1.011] |
| logscan | matched score | 2000000 | 11.808 | 11.423 | 0.975 [0.967, 0.983] |
| blur-rows | matched holdout | 1024 | 4.206 | 4.216 | 1.031 [0.991, 1.075] |
| blur-rows | matched holdout | 2048 | 17.436 | 21.339 | 1.246 [1.197, 1.283] |
| sexp-owned | idiomatic holdout | 20000 | 67.484 | 91.464 | 1.367 [1.356, 1.380] |
| sexp-owned | idiomatic holdout | 100000 | 437.318 | 553.263 | 1.294 [1.209, 1.375] |
| lru-open | matched holdout | 2000000 | 28.667 | 29.728 | 1.035 [1.023, 1.045] |
| lru-open | matched holdout | 8000000 | 177.104 | 175.785 | 0.946 [0.883, 1.011] |
| file-copy | matched holdout | 1048576 | 1.370 | 1.519 | 1.148 [1.072, 1.243] |
| file-copy | matched holdout | 8388608 | 3.295 | 3.540 | 1.042 [0.964, 1.131] |
| respond-dto | idiomatic score | 100000 | 46.145 | 101.693 | 2.183 [2.061, 2.339] |
| respond-dto | idiomatic score | 400000 | 115.595 | 235.609 | 2.043 [2.006, 2.078] |
| word-count | idiomatic score | 500000 | 16.638 | 25.966 | 1.575 [1.547, 1.604] |
| word-count | idiomatic score | 4000000 | 129.459 | 229.056 | 1.809 [1.751, 1.886] |

- matched score 1.010 [1.003, 1.017]
- overall (all workloads) 1.197 [1.187, 1.208]
- matched holdout 1.070 [1.047, 1.097]
- idiomatic holdout 1.330 [1.286, 1.371]
- idiomatic score 1.888 [1.853, 1.930]
