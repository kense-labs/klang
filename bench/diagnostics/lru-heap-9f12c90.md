# LRU 单块堆布局复测

沿用[双向遍历实验](lru-walk-9522a38.md)的环境、校验、计时与绑核方式，默认页策略，800 万次操作。按表中顺序使用同一 Python Random(721) 每轮重排，先测 2 再测 8。每组预热两轮，正式测二十轮。[240 条记录](lru-heap-9f12c90.csv)的中位数如下。

|逻辑 CPU|候选|毫秒|
|---|---|---:|
|2|unsigned|144.424|
|2|heapwalk|122.955|
|2|fatrwalk|107.302|
|2|thinrwalk|104.858|
|2|fatrheap|117.173|
|2|thinrheap|106.143|
|8|unsigned|158.770|
|8|heapwalk|130.912|
|8|fatrwalk|116.638|
|8|thinrwalk|124.229|
|8|fatrheap|115.915|
|8|thinrheap|109.650|

unsigned 是 9f12c90 的 K 数组版，heapwalk 是[单块堆版](../klang/lru_heap.k)。两者均为 K 源码。后者仅通过现有 ffi 模块访问内存，未新增外部绑定或替换运行时。rwalk 是上轮的双数组 Rust 对照，rheap 用单个零初始化的 u32 向量，split_at_mut 分出前驱列，其余用 as_chunks_mut::<2> 形成后继和值对，值在测试范围内非负。临时 Rust 源码摘要为 c325cfe61aaec98559f598a1eb1842ef00f0d77b4b79565d791ba2b2f7fae8dc。fat 和 thin 表示两种 LTO 配置。

相对数组版，K 堆版分别少用 14.9% 和 17.5% 的时间，两个绑核组仍慢于最快 Rust。另一次独立采样看到堆版 AnonHugePages 为 20 MiB。分配、初始化和寻址方式同时发生变化，不能将全部差异归因于大页。虚拟机负载未隔离，仅比较同轮结果。[验证与限制](../../verification/dense-lru/README.md)。
