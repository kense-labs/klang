# 保存增长中引用的紧凑记录

在 7fc3199 的 [push.k](../klang/push.k) 旁加入两个纯 K 版本。每个元素仍执行一次 push，每 64 项保存一个指向首项的引用，完成全部增长后才遍历并读取。键小于一百万，值小于 97，[push_packed.k](../klang/push_packed.k) 将两个字段存入一个 u32，元素从 8 字节降到 4 字节。6400 万项时仅元素存储就少用 256 MB。[push_grouped.k](../klang/push_grouped.k) 还在读取每个标记时扫描该组的键，尽量复用缓存。此布局依赖字段范围，不能直接推广到任意两个 i32。参见[规则与验证范围](../../verification/push/README.md)。

## 独立计时

[逐轮记录](push-packed.csv)中 push、ppush、plocal 依次为原 K、紧凑 K、紧凑分组 K。Rust 使用 Vec::with_capacity 和每 64 项保存一次索引，thin、fat 是原程序，local 前缀是[分组遍历](push-scale.md)，ppush 和 plocal 前缀与两个 K 候选使用同样的位布局和遍历方式。Rust 分组使用 marks.iter().zip(items.chunks(64))。临时 Rust 对照源码未入库。

Apple M6，使用 1e56137 的 Release 编译器和 7fc3199 标准库，build --offline -O3 --lto --cpu=native --standalone -D K_STACK_RESERVE=2147483648ull。Rust 1.98.1 使用 opt-level=3、codegen-units=1、panic=abort、target-cpu=native，各测 thin 和 fat LTO。各规模预热三轮，再测三组，每组随机排列 11 个程序后轮换首位 11 次。每次核对完整输出。中位数包含启动时间，单位毫秒。最后一列按整轮有放回重采样 2000 次，每次重选两种紧凑 K 和全部八个 Rust 中最快的中位数，取第 50 和 1950 顺序统计量。测量期间主机还有其他工作，包括模型验证，区间仅反映本次组内波动。

|项数|原 K|紧凑 K|紧凑分组 K|最快双字段 Rust|最快紧凑 Rust|最快 Rust / 最快紧凑 K 和 95% 区间|
|---:|---:|---:|---:|---:|---:|---:|
|100 万|6.132|5.588|5.925|6.049|5.653|1.012 [0.954, 1.060]|
|1600 万|43.802|37.907|38.206|41.906|37.723|0.995 [0.958, 1.016]|
|6400 万|193.887|166.306|156.410|184.891|155.136|0.992 [0.958, 1.017]|

原 K 用时除以紧凑 K 用时，三组依次为 1.097 [1.029, 1.178]、1.156 [1.112, 1.186]、1.166 [1.095, 1.267]。6400 万项时，紧凑分组相对原 K 为 1.240 [1.167, 1.342]。同布局 Rust 的三个比较区间都包含 1。

仓库驱动另跑 paired_eval.py --workloads push,blur --tier fast --size small --warmup 3 --reps 30 --out audit --verify，通过 11/11 项检查。push 七个程序输出一致，最快 K 为分组版 5.844 ms，仓库双字段 Rust 为 5.953 ms。此结果未包含紧凑 Rust。
