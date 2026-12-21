# 双向 LRU 命中路径复测

沿用[双向遍历实验](lru-walk-9522a38.md)的环境、编译参数、输出校验、计时与绑核方式。每组以 walk、detach、unsigned、fatrwalk、thinrwalk 为初始顺序，使用同一 Python Random(719) 逐轮打乱，先测 2 后测 8。预热两轮后各测十六轮。[160 条正式记录](lru-hit-7fd7c9a.csv)的中位数如下。

|逻辑 CPU|候选|毫秒|
|---|---|---:|
|2|walk|178.950|
|2|detach|174.810|
|2|unsigned|168.009|
|2|fatrwalk|134.376|
|2|thinrwalk|127.021|
|8|walk|176.641|
|8|detach|166.078|
|8|unsigned|155.565|
|8|fatrwalk|133.197|
|8|thinrwalk|136.943|

walk 是 7fd7c9a 的 K 双向遍历。detach 在初始化后断言两个数组的长度，命中时复用前驱并省去即将覆盖的清零。unsigned 在此基础上将两个链接改为 u32，保留有符号值字段。fatrwalk 和 thinrwalk 是上轮同布局 Rust 对照。

[新 K 实现](../klang/lru_bidirectional.k)采用 unsigned。两个绑核组比 walk 少用 6.1% 和 11.9% 的时间，仍慢于同布局最快 Rust。早期短测中 detach 曾快于 unsigned，未证明无符号链接在所有环境都有收益。虚拟机负载未隔离，不跨轮比较绝对耗时。[验证范围与结果](../../verification/dense-lru/README.md)。
