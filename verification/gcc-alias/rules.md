只向确认使用 GCC 的原生 -O3 编译命令追加一次 --param=vect-max-version-for-alias-checks=64。调试、覆盖率、WASI、MSVC、Clang、未知驱动和其他优化等级保持原路径。参数只提高允许的运行时别名检查数量，保持别名检查和标量回退。检查编译耗时和其他负载回归后决定是否采用。
