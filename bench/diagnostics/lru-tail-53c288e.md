# LRU 尾部淘汰与链接布局

固定 800 万次操作，容量 100 万。Linux ARM64 容器、apple-m1 目标、K 的 Zig cc -O3 -flto 与 Rust 的 opt-level=3、codegen-units=1、panic=abort、Fat 和 Thin LTO。用 monotonic_ns 从启动 taskset 到退出并读取输出，每次核对 4937489、2561689、329505、1000000、1009107182135619685、501925078 六行。[原始记录](lru-tail-53c288e.csv)包含两轮独立实验。

- k_lru_heap 是[原版](../klang/lru_heap.k)。k_evlru_heap 只把满表淘汰时读取尾节点后继改为使用哨兵 1。k_col0 只把前驱和后继合存，值移到单独的连续区。k_evcol0 合并两项变更。[验证规则和纯 K 枚举](../../verification/dense-lru/README.md)涵盖容量为 1、地址上界和满表重插。
- Rust rheap 与 rwalk 沿用[原始对照](lru-address-b7898b4.md)。revheap 和 revlink 分别对应两种布局，都使用哨兵直接淘汰并省去命中时清零。临时 Rust 源码未提交，不能仅凭仓库重建，SHA-256 分别为 `27e690020e1e3f6d8cc5b5b835345ddde8f7c1ab39bdf6756a16c803fef52736` 和 `84a4c6d7d040e200f6d0b2058f3d59290aaf460d119a2f9edda97f9b2239732a`。

各组独立用 Python Random 初始化。每次完整轮换开始前打乱当前列表，每轮计时前左移一位。第一轮按 CPU 2、8 顺序，以 712 为种子，预热 12 轮后正式测 24 轮。初始顺序为 k_lru_heap、k_evlru_heap、k_col0、k_evcol0、fat_rheap、thin_rheap、fat_revheap、thin_revheap、fat_revlink、thin_revlink、fat_rwalk、thin_rwalk。部分测量与本地验证重叠。第二轮按 CPU 8、2 顺序，以 84561 为种子，预热 6 轮后测 30 轮，顺序为 k_lru_heap、k_evlru_heap、k_evcol0、fat_revheap、thin_revheap、thin_revlink。第二轮缩小了候选集，不合并两轮的统计量。

中位耗时单位为毫秒。每组独立用 Random(7121) 的 choices 有放回抽取相同数量的整轮，重采样 3000 次，每次在各自语言内重新选择最快中位数。最后一列为 Rust/K 排序后的零基下标 75 和 2925。

|种子|CPU|原 K|省略尾读|相邻链接|两项合并|最快 Rust|Rust 耗时|Rust/K 区间|
|---|---:|---:|---:|---:|---:|---|---:|---:|
|712|2|167.802|160.135|169.517|171.352|thin_revlink|163.426|[0.928, 1.068]|
|712|8|151.727|160.222|153.588|153.542|thin_revheap|155.402|[0.956, 1.071]|
|84561|8|119.354|123.055|未测|125.166|thin_revheap|113.274|[0.871, 1.027]|
|84561|2|109.145|103.915|未测|112.559|thin_revheap|107.745|[0.976, 1.073]|

[省略尾读](../klang/lru_tail.k)在 CPU 2 的两轮中位数都较低，在 CPU 8 都较高。四组 Rust/K 区间均包含 1。该候选可单独构建，保留原默认名单与历史摘要。相邻链接布局未展现稳定收益，仅保留验证模型。macOS ARM64 JIT -O3 下对四种 K 实现分别设置 8、9、15、16、17、24、31、32、63、64、255、1024、100000、8000000 和 32000000 次操作，输出逐字节一致。
