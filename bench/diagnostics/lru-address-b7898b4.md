# 堆版 LRU 的基址分支

沿用[堆布局对照](lru-heap-9f12c90.md)的中等规模、校验、绑核和计时方法。heapwalk 是 b7898b4 的 K 堆版，dispatch 在分配后按基址最高位分支，内联相同的更新和遍历逻辑。低半区调用显式保留低 63 位，高半区直接传入原地址。Linux ARM64 上 LLVM 生成的低半区路径在首次加载前驱时不再判断地址是否为零。size 的 text 列从 9244 增至 10380 字节。未禁用下标断言。[地址与控制流验证](../../verification/dense-lru/README.md)。

[752 次正式记录](lru-address-b7898b4.csv)分三组，先测逻辑 CPU 2 再测 8。LLVM 两组的初始顺序均为 heapwalk、dispatch、fatrwalk、thinrwalk、fatrheap、thinrheap。Rust 沿用前轮的双数组和单块堆对照。random 用 Random(733) 逐轮重排，预热两轮后测 20 轮。rotation 用 Random(735) 每六轮从初始顺序重排一次，每次向左轮换一位，预热六轮后测 36 轮。gcc 仅测两个 K 版本，按 gccheap、gccdispatch 顺序使用 Random(735) 每两轮重排并轮换，预热两轮后测 20 轮。GCC 使用 -O3 -flto -march=native，text 从 10775 增至 15087 字节。每次均检查成功退出和输出摘要。

## 轮换组

|逻辑 CPU|候选|中位毫秒|
|---|---|---:|
|2|heapwalk|145.327|
|2|dispatch|125.074|
|2|fatrwalk|123.969|
|2|thinrwalk|132.988|
|2|fatrheap|134.688|
|2|thinrheap|126.233|
|8|heapwalk|114.360|
|8|dispatch|99.779|
|8|fatrwalk|97.268|
|8|thinrwalk|105.971|
|8|fatrheap|99.320|
|8|thinrheap|107.411|

分支版耗时比原版分别降低 13.9% 和 12.8%。用 Random(734) 依 CPU 顺序各做 2000 次整轮重采样，每次有放回抽取 36 轮，取中位数比值排序后第 50 和 1950 项。原版与分支版耗时比分别为 1.162 [1.059, 1.254] 和 1.146 [1.072, 1.227]。每次重采样重新取四个 Rust 中位数的最小值，最快 Rust 与分支版耗时比分别为 0.991 [0.901, 1.039] 和 0.975 [0.919, 1.055]。无法确认 K 领先。

## 随机顺序与 GCC 复测

|逻辑 CPU|候选|中位毫秒|
|---|---|---:|
|2|heapwalk|244.829|
|2|dispatch|207.466|
|2|fatrwalk|215.945|
|2|thinrwalk|222.395|
|2|fatrheap|217.112|
|2|thinrheap|223.760|
|8|heapwalk|212.896|
|8|dispatch|189.086|
|8|fatrwalk|190.234|
|8|thinrwalk|192.172|
|8|fatrheap|183.680|
|8|thinrheap|191.860|
|2|gccheap|117.710|
|2|gccdispatch|102.987|
|8|gccheap|110.157|
|8|gccdispatch|97.507|

虚拟机负载未隔离，各组绝对时间差异较大。只比较同一组内的结果，不用 GCC 复测与其他组的 Rust 计时直接比较。
