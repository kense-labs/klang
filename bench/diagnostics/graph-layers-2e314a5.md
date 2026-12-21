# 稳定 CSR 与分层 BFS 对照

沿用[统一目标 CPU 实验](linux-1cfbfc0.md)的工具链和 apple-m1 目标，Linux ARM64，V 为 500000，400 万条边，4 个起点。先测逻辑 CPU 2，再测 8。每轮以表中顺序重建列表，用同一 Python Random(723) 打乱，预热两轮后记录二十轮。以 monotonic_ns 计时，从启动 taskset -c 至收到完整输出。检查进程成功退出并校验 SHA-256 为 06b3555337d0a1ac1923cc01e3a523a19a4df374565435fb001f9f44dc225f9c。[400 次耗时](graph-layers-2e314a5.csv)中位数如下。

|逻辑 CPU|候选|毫秒|
|---|---|---:|
|2|llvm_graph_csr|153.386|
|2|grev|154.261|
|2|m1fat_graph_csr|190.996|
|2|m1thin_graph_csr|165.285|
|2|fatrlevel|164.967|
|2|thinrlevel|170.944|
|2|fatrrev|157.835|
|2|thinrrev|165.611|
|2|fatrfused|149.658|
|2|thinrfused|165.157|
|8|llvm_graph_csr|135.288|
|8|grev|122.068|
|8|m1fat_graph_csr|139.733|
|8|m1thin_graph_csr|136.809|
|8|fatrlevel|124.567|
|8|thinrlevel|127.682|
|8|fatrrev|124.757|
|8|thinrrev|128.718|
|8|fatrfused|117.095|
|8|thinrfused|129.955|

llvm_graph_csr 和 grev 分别为 K 原版和[新候选](../klang/graph_layers.k)。Rust 保留原 graph_csr，rlevel 增加按层计数和 u8 访问标记，rrev 进一步倒序填充 CSR，rfused 再将出度计数并入生成边的循环。后三种是临时对照，均比较 Fat、Thin LTO。源文件 SHA-256 依次为 5322eba4432dcef7d54eec6fa2828b7d3e27bb8d03cfded581cec25751dc9181、19caffd01a740f7af4cc626f8acee14cf57d297a9691e2918cef7c7f4f283442、66e988e6dc947239c11db1fa2d9e85b639c18fb39f49d038de85ddf2c90b3a1d。

用同一个 Random(732)，按 CPU 2、8 顺序各用 choices 有放回抽取 20 轮，重复 2000 次。每次取各 Rust 候选中位数的最小值除以 grev 中位数，排序后取第 50 和第 1950 项。两个组的 Rust/K 分别为 0.970 [0.821, 1.079] 和 0.959 [0.847, 1.053]。虚拟机负载未隔离。两组均不能确定谁更快。该候选在此规模下减少 3500004 字节逻辑数组存储，未替换原始基准。见[正确性检查](../../verification/graph-layers/README.md)。
