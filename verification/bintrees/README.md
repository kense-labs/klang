# 二叉树底部构建

[纯 K 候选](../../bench/klang/bintrees_bottom.k)保留原来的局部节点池和全部遍历。深度 0 追加一个叶子，深度 1 顺序追加两个叶子及其父节点。深度 2 和 3 各使用两次前一级构建再追加父节点，分别产生 7 和 15 个节点。更高的树仍递归构建。每次都先写左子树，再写右子树，最后写父节点。没有复用树或以节点数公式替代遍历。

## 正确性检查

[结构检查](structure.md)分别在原版和候选的独立池中构建深度 0 到 20 的每一棵树。设根在下标 i、剩余深度为 d。若 d 大于零，紧挨根的右子树占 2ᵈ − 1 个节点，因此它的根在 i − 1，左子树的根在 i − 2ᵈ。检查器用引用字段比较每个真实链接和池中预期节点的地址，叶子必须双空。每个短期池返回后，再次逐节点检查保留的深度 17 长期树。三个平台的[深度与节点数](depths.csv)完全一致。将候选第一层的左右链接交换，优化版测试在深度 1 失败，一般的节点总数校验无法发现该错误。

这项检查覆盖清单所有深度及最深伸展树，未证明底层分配器或编译器对任意程序都正确。复用[轮换模型](../graph-51/rotation.smt2)验证名单调度。核对规则哈希后用 Z3 重放，三个反例查询均为 unsat，可达性查询为 sat。另约束 n 为 10、把可达性见证改为第 29 轮第 9 位，结果相同。轮换模型不证明树构建逻辑。

## 计时

按[复测说明](../../bench/diagnostics/run-medium.md)使用 --bintrees-bottom 和阻塞计时。MAXDEPTH 为 17。每个环境有十个程序，每个程序预热三轮，随后轮换三十轮。每次运行都核对完整输出哈希。保留 K 原版、Rust Arena 和 Box 两种原版的 Fat 和 Thin LTO，加上 K 候选与两种同样展开的 Rust 程序的 Fat 和 Thin LTO。临时 Rust 输入仅在 make 中加入相同的后三层构建，用强制内联函数构建深度 1 和 2 的子树。保留 Arena 的零号哨兵与逐树清空、Box 的逐节点分配与递归析构。外部源码没有提交，重新计时需要[输入清单](inputs.csv)中对应的文件，重放 CSV 无此要求。

表中为进程耗时中位数，单位毫秒。固定使用 K 候选，每次配对重采样重新选择最快 Rust。所有环境的最快 Rust 都是同样展开的 Arena 实现。

|环境|原 K|候选 K|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---:|---:|---|
|[macOS ARM64](macos.csv)|38.890|23.750|Thin 35.414|1.491|1.442–1.534|
|[Linux ARM64 GCC 15](linux.csv)|40.831|22.769|Thin 38.064|1.672|1.597–1.699|
|[Linux ARM64 Clang 21](linux-clang.csv)|39.056|23.702|Fat 36.825|1.554|1.509–1.585|
|[Windows x64 4090](windows.csv)|153.327|135.977|Thin 134.341|0.988|0.930–1.022|

macOS 和 Linux 共用硬件。[macOS 首轮](macos-first.csv)末段与 Linux 构建重叠，候选为 31.161 毫秒，最快 Rust 为 48.023 毫秒。表格采用 Linux 任务结束后重新运行的数据。Windows 通过 SSH 直接运行。Windows 候选有三条计时超过 1900 毫秒，原 Box Fat 有一条，均保留。Windows 区间跨 1。使用 GCC 与 Clang 的三平台比值跨度分别为 69.21% 和 57.26%，两者都未通过。候选仅供独立测量，原名单不变。

```sh
d=verification/bintrees
for os in linux linux-clang; do
  k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --bintrees-platforms "$d/macos.csv" "$d/$os.csv" "$d/windows.csv" --fixed
done
```

重放会打印 failed，表示未通过性能门槛。旧五项名单、首行测量槽位或哈希被修改、重复使用平台文件都被拒绝。原五项仍可通过 --case-platforms bintrees 单独重放。
