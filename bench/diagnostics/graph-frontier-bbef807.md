# 分层 BFS 入队策略

沿用[统一目标 CPU 复测](linux-00b6430.md)的 Linux ARM64、apple-m1 工具链和中等规模，50 万个顶点、400 万条边、4 个起点。使用与[图重放实验](graph-replay-3439cbe.md)相同的输出校验，在 taskset 绑定的逻辑 CPU 2 和 8 上依次执行。每次用 monotonic_ns 计时，从启动 taskset 到读取完毕且进程成功退出。[576 次正式记录](graph-frontier-bbef807.csv)都匹配历史输出 SHA-256。

- k_graph_replay 和 rreplay 为原始重放版。
- spec 预分配 V+1 个队列元素，对每条边试写队尾，只在首次发现时增加队长。
- hybrid 在当前层开始时累计已发现数量小于 V/2（向下取整）时采用试写，否则只写新发现的顶点。选择条件放在逐边循环内。
- [k_split](../klang/graph_frontier.k) 和 Rust split 将同一选择提前到每层开头。两个循环分别保留试写和条件写入。K 保留下标检查。临时 Rust 对照按相同策略分别构建 Fat 和 Thin LTO。

按表中顺序以 Random(741) 每 12 轮从头打乱一次，轮间左移一位。每个 CPU 预热 12 轮，再测 24 轮，每个程序在每个出场位置各两次。

|逻辑 CPU|候选|中位毫秒|
|---|---|---:|
|2|k_graph_replay|138.406|
|2|k_hybrid|144.433|
|2|k_split|130.473|
|2|fat_rreplay|137.632|
|2|thin_rreplay|137.990|
|2|fat_hybrid|130.527|
|2|thin_hybrid|129.337|
|2|fat_split|128.031|
|2|thin_split|150.899|
|2|fat_spec|140.632|
|2|thin_spec|144.910|
|2|k_spec|167.935|
|8|k_graph_replay|114.543|
|8|k_hybrid|111.396|
|8|k_split|103.686|
|8|fat_rreplay|117.159|
|8|thin_rreplay|118.923|
|8|fat_hybrid|104.445|
|8|thin_hybrid|107.802|
|8|fat_split|109.764|
|8|thin_split|103.625|
|8|fat_spec|115.567|
|8|thin_spec|104.569|
|8|k_spec|154.442|

按 CPU 顺序用 Random(742) 各重采样 2000 次，每次有放回抽取 24 个整轮，排序后取第 50 和 1950 项。k_graph_replay 与 k_split 的中位耗时比为 1.061 [0.929, 1.138] 和 1.105 [0.874, 1.250]。每次抽样重选最快 Rust 后，Rust 与 k_split 的比值为 0.981 [0.853, 1.008] 和 0.999 [0.795, 1.054]。两个组的 K 新版中位耗时均低于旧版，但所有区间都包含 1。虚拟机负载未隔离，未替换主表。

见[验证说明](../../verification/graph-layers/README.md)。在 macOS 上对原版与 split 做同样 12 组规模的差分测试，输出逐字节一致。
