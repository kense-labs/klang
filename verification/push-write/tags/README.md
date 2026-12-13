# 以打包值的高位控制 push 循环

沿用 [push_block](../../../bench/klang/push_block.k) 的 64 项分组、逐项 push、组首引用和分组求和。每个元素都推进一次随机状态，追加键和值，数组增长时仍保留全部组首的类型化引用。原 K 程序和四个 Rust 对照均保留。

- [tags](tags.k) 使用两个高位计数循环，先写回绕前的项，再从零开始写剩余项。
- [tagloop](tagloop.k) 复用同一个内层循环，第一次结束后从上限减去已到达的边界。首值为 96 时允许第一个内层循环为空。
- [tagmask](tagmask.k) 使用一个连续递增的计数器。未归约值 x 最多 159，故 (x+31) 右移 7 位只可能为 0 或 1，恰好指示是否需要减去 97。代码在左移 20 位后的字段上运算。

## 验证

核对[紧凑记录](../../push/bmc-rules.md)和[分组写入](../rules.md)冻结摘要，重跑 packed、groups、step 及 [subtotal](../../push-block/subtotal.smt2)。在组首已写的前提下，tags.smt2 检查任意合法组首值、组长和组内其余位置。两段长度之和必须为组长减一，第二段最多 63 项，因此 tagloop 最多两轮。验证两段和掩码公式与原值取余一致、左移后的量及加偏移量均在 u32 内。假设追加成功，交出的引用始终有效。

`z3 verification/push-write/tags/tags.smt2` 得到 unsat、sat、unsat、sat。两个可达例覆盖第一段为空的尾组及 x 为 159。把掩码偏移 31 改为 30 后出现反例。macOS 原生使用[逐项差分脚本](../../push-block/differential.md)，分别将脚本中的 bench/klang/push_block.k 替换为三个文件的仓库路径。三次均输出 ok，覆盖 0 到 6209、100 万、1600 万及 6400 万项，检查所有打包值、保存的引用所读内容、最终随机状态和两个累加和。

## 复测

每程序 1600 万项。候选与 rng.k 同目录，采用 -O3 --cpu=native --lto 和 2147483648 字节栈预留。四个 Rust 对照为 prstop 和 prblock 的 Fat、Thin LTO，连同原 K 均复用[原矩阵](../../platforms/6d57c58/README.md)二进制。按 check.k 对应平台的顺序向[计时器](../../particles-screen/compare.k)传入八个程序路径，外层限制总运行时长，预热八轮再正式轮换四十轮。每次检查退出码及完整标准输出。macOS 和 Linux 共用 ARM64 主机，依次测试。Windows 直接 SSH 到 4090 主机。CSV 记录程序、轮次、位置和纳秒数，无输出摘要。Windows 控制台记录转为 LF。

```sh
d=verification/push-write/tags
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

每次固定一个 K 程序，按轮配对抽样 2000 次，每次重选最快 Rust。报告依次为 tags、tagloop、tagmask、push_block。缺行、替换程序、错位和零耗时均被拒绝。以下为毫秒中位数。

|平台|原 K|tags|tagloop|tagmask|最快 Rust|
|---|---:|---:|---:|---:|---|
|macOS|29.882|29.919|29.954|30.421|Fat prstop 29.923|
|Linux|29.008|29.146|28.813|29.660|Fat prblock 32.615|
|Windows|134.119|138.921|138.156|134.610|Fat prblock 128.495|

Windows 共 62 个样本超过 1 秒，全部保留。四个 K 版本的 Windows Rust/K 区间上界均低于 1。最快 K 仍是原版，Rust/K 为 0.958，95% 区间 0.905–0.987。新方案在 macOS 上也没有降低中位数。Linux 上 tagloop 比原 K 耗时低约 0.67%，但不能从相对 Rust 的区间推断两个 K 版本存在显著差异。本轮不采用这些候选，不替换[原名单](../../push-matched/README.md)。
