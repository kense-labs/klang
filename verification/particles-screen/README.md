# 粒子模拟初筛

> 浮点勘误。历史源码注释称所有运算均可由 binary32 精确表示，这一说法有误。反弹会改变速度的分母，后续加法可能舍入。详见[第 192 步的反例与单轴穷举](fused/README.md)。历史输入按原哈希保留。逐粒子分组依据粒子相互独立且各自更新顺序相同。

保留筛选时的源码快照。ptsm8.k 以 particles_scalar.k 为基础，先按原序生成一百万个粒子，再把相邻粒子拆成六个分量数组，按组完成 200 步，最后写回原数组。宽度 4 的版本只有常量 B 不同。两个版本都保留不足一组时的短循环。

每个 CSV 的列依次为程序、轮次、位置、耗时纳秒。compare.k 以文件中第零轮顺序接收可执行文件名，每轮轮换一位，预热八轮后计时 40 轮，逐次检查完整标准输出与首个程序相等。前两项为原来的两个 K 程序，后两项 K 为组宽 4 和 8，另外四项为原 Rust 两种写法的 Fat 和 Thin LTO。共 1280 条记录。另附 ptclang.csv，为六程序 GCC 与 Clang 探索性对照，预热六轮，测量 30 轮，不计入表格。

| 环境 | 原 K 最快 ms | 组宽 4 ms | 组宽 8 ms | Rust 最快 ms | Rust / 组宽 8 |
|---|---:|---:|---:|---:|---:|
| macOS ARM64 |150.625|145.925|78.564|171.083|2.178|
| Linux ARM64 GCC 15 |118.359|87.985|91.278|130.804|1.433|
| Linux ARM64 Clang 21 |135.390|137.010|73.665|152.153|2.065|
| Windows x64 4090 主机 |252.910|245.621|176.291|349.262|1.981|

固定组宽 8 时，Linux GCC 组合的三平台比值跨度为 51.96%，Linux Clang 组合为 9.92%。后者接近 10% 上限。macOS 和 Linux 在同一主机先后执行，Windows 通过 SSH 实测。原基准来自 688aff5 矩阵，Linux Clang 组另编译两个原 K 程序。所有比值仅用于筛选。计时器未保存各平台输出摘要，未做正式区间判定，Rust 也未增加同布局对照。不能据此认定跨平台验收通过。

## 重现状态检查

从仓库根目录执行。逐项比较所有位置与速度分量的二进制位，输入长度为 0 到 32 和 1000003。两种宽度在上述四个环境均通过。此处只覆盖固定种子下的最终状态，不构成形式化证明。

```sh
set -eu
d=verification/particles-screen
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for w in 4 8; do
  {
    echo 'import binary;'
    sed -e "s/let B = 8;/let B = $w;/" -e '/var total/,$d' -e 's/fn main()/fn compare_states(size: i64)/' -e 's/for i in N {/for i in size {/' "$d/ptsm8.k"
    sed '1,3d;$d' "$d/state.md"
    echo 'fn main() { for n in 33 { compare_states(n); } compare_states(1000003); }'
  } >"$tmp/test.k"
  k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull -o "$tmp/check" "$tmp/test.k"
  "$tmp/check"
done
```

计时可直接按上述构建参数编译 ptsm8.k 和替换 B 后的副本，另编译 compare.k。在空目录运行计时器，传入八个程序的路径。计时器使用 out.txt 暂存输出，需要外层限制总运行时间。原 K 与 Rust 的规模和构建方式见[原矩阵](../platforms/688aff5/README.md)。
