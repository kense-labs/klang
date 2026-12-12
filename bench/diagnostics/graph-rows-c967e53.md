# 每批预读八行 CSR 边界

[graph_rows.k](../klang/graph_rows.k) 沿用 [graph_frontier.k](../klang/graph_frontier.k) 的分层策略。原循环要等随机读取的行边界返回才能确定内层循环长度。新循环先读取八组边界，再按队列顺序扫描边，让处理器有机会并行执行多个独立读取。两个局部数组共 64 字节。保留原版以便复测。

Linux ARM64 虚拟机上使用 c967e53 自举的 K 编译器、50 万顶点、400 万条边和四个起点。K 使用 -O3，Zig cc 使用 aarch64-linux-gnu、apple_m1、-O3、-flto 和 2 GiB 栈保留。Rust 使用 apple-m1、opt-level=3、codegen-units=1、panic=abort 和两种 LTO。Rust split 沿用[前一轮](graph-frontier-bbef807.md)的临时对照，rows8 显式展开八行，compact8 使用八对边界组成的数组。临时 Rust 源码未随纯 K 提交，无法仅凭仓库重建这些对照。

[正式记录](graph-rows-c967e53.csv)按下表顺序，每个 CPU 独立用 Python Random(712) 每八轮打乱当前列表，每轮开始前左移一位。预热八轮，正式测量 32 轮。monotonic_ns 覆盖 taskset 启动到进程退出并读完输出，逐次确认两行输出为 4500000 和 12991077。表中为中位毫秒。

|程序|CPU 2|CPU 8|
|---|---:|---:|
|k_rows1 原版|65.093|71.773|
|k_compact8 新版|52.546|60.983|
|fat_split|58.239|67.091|
|thin_split|58.976|65.802|
|fat_rows8|48.283|58.789|
|thin_rows8|48.157|58.571|
|fat_compact8|47.734|58.252|
|thin_compact8|49.786|58.182|

按 CPU 顺序以 Random(7121) 用 choices 有放回抽取 32 个整轮，重复 3000 次，排序后取下标 75、2925。旧 K 与新 K 的中位耗时比分别为 1.239 [1.166, 1.298] 和 1.177 [1.017, 1.274]。每次重新选取最快 Rust，Rust 与新 K 的比值为 0.908 [0.870, 0.941] 和 0.954 [0.801, 0.974]。同策略 Rust 仍领先。虚拟机负载未隔离，未改动历史成绩和复测清单。

[验证范围](../../verification/graph-rows/README.md)
