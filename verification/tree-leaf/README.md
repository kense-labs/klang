# 树遍历直接读取叶子

[候选](../../bench/klang/tree_leaf.k)沿用原始构建器、12 字节节点和自相对引用。遍历从根深度开始，每次进入子树时减一。剩余深度为 1 时，构建器传给左右两次构建调用的深度均为 0，得到的两个孩子都没有后继。因此直接读取各自的值并异或轮号即可。两个链接独立判空，仍按根、左、右的顺序累加。深度 0 的树只有根。保留全部八轮遍历，每轮独立计算。

在清单的最大深度 24 下，共有 33554431 个节点。值在 0 到 999 之间，与 0 到 7 的轮号异或后小于 1024。即使每次贡献都达到 1023，八轮总和也小于 2³⁸。该分析只适用于原构建器产生且传入正确深度的树。

三平台均通过[逐轮差分](differential.md)。[结果文件](depths.csv)各列为深度、节点数及八轮和。0 到 24 的 25 行逐字节一致。差分使用种子 12345，没有穷举所有可能树或完成整个实现的形式化证明。

## 同算法对照

从仓库根目录运行以下命令可在新临时目录生成两个外部 Rust 对照。只在遍历中传入剩余深度，保留构建、原有链接检查和销毁。随后按[运行说明](../../bench/diagnostics/run-medium.md)启用 --tree-leaf。复测工具检查深度替换后的源文件哈希。三平台和 Linux Clang 补测的[输入清单](inputs.csv)完全相同。

```sh
RUST_DIR=$(mktemp -d)
sed -e 's/const DEPTH: i64 = 16;/const DEPTH: i64 = 20;/' \
    -e 's/n: u32, p: i64)/n: u32, p: i64, depth: i64)/' \
    -e 's/sum_tree(pool, t\.\([lr]\), p)/if depth == 1 { (pool[t.\1 as usize].v as i64) ^ p } else { sum_tree(pool, t.\1, p, depth - 1) }/' \
    -e 's/sum_tree(\&pool, root, p)/sum_tree(\&pool, root, p, DEPTH)/' \
    bench/rust/tree_arena.rs >"$RUST_DIR/tree_arena_leaf.rs"
sed -e 's/const DEPTH: i64 = 16;/const DEPTH: i64 = 20;/' \
    -e 's/p: i64) -> i64/p: i64, depth: i64) -> i64/' \
    -e 's/sum_tree(\([lr]\), p)/if depth == 1 { (\1.v as i64) ^ p } else { sum_tree(\1, p, depth - 1) }/' \
    -e 's/sum_tree(\&root, p)/sum_tree(\&root, p, DEPTH)/' \
    bench/rust/tree_box.rs >"$RUST_DIR/tree_box_leaf.rs"
```

## 结果

每个环境测量深度 20 的同一棵树。每个程序预热三轮，十项轮换 30 轮，共 300 条正式记录。每次都核对完整输出哈希，节点数 2097151，八轮和 8377899684。macOS 与 Linux 在同一 ARM64 主机依次执行。Windows 使用 SSH 4090 实机。以下是进程耗时中位数，单位毫秒。区间为固定 K 候选后按轮重采样 2000 次、每次重选最快 Rust 的 95% 区间。

|环境|K 原版|K 直接读取叶子|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---|---:|---:|
|[macOS](macos.csv)|22.312|16.667|Arena 叶子 Fat 18.610|1.117|1.068–1.152|
|[Linux GCC 15](linux.csv)|21.268|18.235|Arena 叶子 Fat 23.432|1.285|1.219–1.333|
|[Linux Clang 21](linux-clang.csv)|21.523|15.836|Arena 叶子 Thin 19.220|1.214|1.175–1.244|
|[Windows](windows.csv)|152.993|152.326|Arena 原版 Fat 149.016|0.978|0.936–1.010|

K 候选在所有环境中位数均低于原版，但 Windows 的 Rust/K 区间跨 1。Windows 有一条 Box 叶子 Fat 记录超过 1900 毫秒，保留原值。Linux 使用 GCC 或 Clang 时，三平台比值跨度分别为 31.35% 和 24.07%，均未通过。未替换原始基准。

```sh
d=verification/tree-leaf
for os in linux linux-clang; do
  k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --tree-platforms "$d/macos.csv" "$d/$os.csv" "$d/windows.csv" --fixed
done
```

原始五项数据仍按 --case-platforms tree 重放。新名单拒绝旧数据、被改动的槽位和输出哈希，以及重复使用同一平台的计时文件。

## 后续初筛

以下三项只用于筛选，采用[四列计时器](../particles-screen/compare.k)比较六个程序。与 tree_leaf.k 同场的另外五项分别为先取两个链接再判断剩余深度的 trboth、直接处理最后两层的 trlast、构建时也直接追加叶子的 trleafb，以及原版和直接读取叶子的 Rust Arena Fat。各程序预热六轮后测量 30 轮。仅为原构建器生成的完整二叉树测试。没有加入同样展开两层的 Rust 对照，不能据此认定优势。

|环境|tree_leaf|trboth|trlast|trleafb|
|---|---:|---:|---:|---:|
|[macOS](screen-macos.csv)|22.396|20.348|17.910|20.243|
|[Linux GCC](screen-linux.csv)|19.565|18.774|15.836|16.476|
|[Windows](screen-windows.csv)|147.332|152.876|147.863|148.506|

两层展开加快了 ARM64 的遍历，在 Windows 上没有复现。未将初筛程序纳入正式名单。
