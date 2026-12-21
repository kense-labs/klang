# LRU 完整名单补测

原矩阵与两次独立补测合计每平台 102 轮。合并后最快 K 在三平台的中位数均领先，Rust/K 跨度为 2.42%。**macOS 和 Linux 的置信区间均含 1，判定仍为待复测。** 两次补测单独计算时 Linux 中位数均落后，合并结果不能说明每批都领先。

## 结果

每批在每个平台使用 8 个 K 程序及 13 个 Rust 程序各自的 Fat、Thin LTO 构建。每个程序处理 800 万次请求，预热三轮后正式轮换 34 轮。两次补测新增 6936 条正式记录。Windows 直接在 4090 主机上运行。macOS 和 Linux 在同一 ARM64 主机上依次运行。ARM64 主机有其他任务，四个批次开始和结束时的一分钟负载均值依次为 11.03、4.85、9.12、7.38、2.86。所有样本均保留。

表中为最快 Rust 与最快 K 的中位耗时比及 95% 配对区间。

|批次|macOS|Linux|Windows|跨度|
|---|---|---|---|---|
|原矩阵|1.096 (0.846–1.204)|0.994 (0.800–1.094)|1.028 (1.001–1.040)|10.27%|
|第一批|1.066 (0.915–1.135)|0.968 (0.823–1.047)|1.042 (1.022–1.056)|10.14%|
|第二批|0.966 (0.857–1.051)|0.992 (0.985–0.998)|1.027 (0.996–1.040)|6.33%|
|合并|1.010 (0.938–1.080)|1.006 (0.914–1.052)|1.031 (1.024–1.043)|2.42%|

|平台|合并最快 K|毫秒|合并最快 Rust|毫秒|
|---|---|---:|---|---:|
|macOS|lru_window|85.777|fat/revheap|86.596|
|Linux|lru_heap|61.071|thin/revheap|61.460|
|Windows|lru_tail|220.288|fat/revheap|227.057|

合并计算使用每个程序的 102 条原始记录重新取中位数。每次配对重采样在三批内部各抽取 34 轮，分别重选最快 K 和最快 Rust，共 2000 次。合并时的获胜程序可能与单批不同，合并比值也可能超出单批比值的范围。Linux 第一批的 lru_tail 最短 51.62 毫秒，最长 239.17 毫秒。批内负载变化和各程序分布差异会影响选出的程序和区间。

## 重放与验证

使用[复测工具](../../../bench/diagnostics/run-medium.md)的 `--lru-window RUST_DIR --blocking` 参数。六份输入清单均与[原名单](../inputs.csv)逐字节一致。每次检查输出摘要、槽位、顺序和轮数。以下命令中 check 从 bench/diagnostics/verify_0ac0f59.k 构建。

```sh
d=verification/lru-window/retest
for batch in first second; do
    for os in macos linux windows; do
        cmp verification/lru-window/inputs.csv "$d/$batch/$os/inputs.csv" || exit 2
        ./check "$d/$batch/$os/partial.csv" --lru-window || exit 2
    done
    ./check --lru-platforms "$d/$batch/macos/partial.csv" "$d/$batch/linux/partial.csv" "$d/$batch/windows/partial.csv"
done
./check --matrix-retest lru verification/platforms/6d57c58 "$d/first" "$d/second"
```

两次单批平台判定均返回 1。合并命令在 JIT 和原生检查器上输出逐字节相同，均返回 3。原始矩阵的验收记录不变。

重跑[稠密 LRU](../../dense-lru/README.md) 的 dmoka 源码锚点、冻结检查和两组 TLC。容量 2、3 分别遍历 10438、41103 个不同状态，剩余队列为零，容量、成员、链接和值检查通过。复查地址、布局、命中、遍历、尾节点及批次的六份规则摘要，重跑该目录的七个 SMT 文件和上级目录的 window.smt2、zero.smt2。局部检查结果与原记录一致。这些模型不覆盖任意容量的整个运行时，也不能证明性能。
