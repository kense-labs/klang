# LRU 双向遍历对照

[纯 K 候选](../klang/lru_bidirectional.k)将后继和值合存，最后从两端沿链表计算与正向遍历相同的哈希。[模型和枚举检查](../../verification/dense-lru/README.md)通过。macOS 上与 lru_columns.k 分别用 -O3 --standalone 构建，N 取 8、9、15、16、17、24、31、32、33、63、64、65、127、128、129、2000000、8000000、32000000，六行输出逐字节一致。

Linux ARM64 对照采用[统一目标 CPU 实验](linux-1cfbfc0.md)的工具链和 apple-m1 参数，继承默认页策略，N 为 800 万。每个逻辑 CPU 先预热两轮，再测十二轮，按表中顺序用同一 Python Random(718) 在各轮重新打乱七项，先测 2 后测 8。单次从启动 taskset -c 到收完子进程输出，以 monotonic_ns 计时。每次检查退出码和输出 SHA-256 等于 c4d31e25c1ddf44c2da4c7c774e094e33ff2878de9dbb6c6e5c5415089dcfd91。[逐次耗时](lru-walk-9522a38.csv)的中位数如下。

|逻辑 CPU|候选|毫秒|
|---|---|---:|
|2|llvm_lru_columns|407.196|
|2|walk|340.219|
|2|m1thin_rflat|352.038|
|2|fatrwalk|280.733|
|2|thinrwalk|291.299|
|2|fatrbi|297.343|
|2|thinrbi|295.194|
|8|llvm_lru_columns|409.669|
|8|walk|326.532|
|8|m1thin_rflat|346.943|
|8|fatrwalk|283.092|
|8|thinrwalk|266.196|
|8|fatrbi|282.309|
|8|thinrbi|277.727|

llvm_lru_columns 和 walk 是原 K 分列版和新 K 版。m1thin_rflat 是原 Rust 分列版。rbi 在 Rust 分列版中换用相同的双向遍历，rwalk 在此基础上把后继和值合存。两者使用 wrapping 运算，fat 和 thin 标识 LTO 类型。临时 Rust 参照未入库，rbi 源文件摘要为 cc8375683821b361d9666c1c801c0e73e79efa2c386229eb0fd6356e2b83cfb3，rwalk 为 070637757423d78b8a2b8f5b4742b122b11b4130c0fd98a9bb5ca6a4f621ebee。

新 K 版比原 K 版分别少用 16.4% 和 20.3% 的时间，仍慢于本轮最快的同布局 Rust。虚拟机负载未隔离，本轮绝对时间与此前不同，仅比较同轮中位数。未替换主表或修改默认基准。
