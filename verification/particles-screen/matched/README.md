# 粒子模拟同布局对照

[上一轮](../README.md)的 Rust 程序逐步扫描整个数组。本轮把同样的分组方法用于外部 Rust 对照，测试结果明显变化。**三平台均未通过验收**。此处只比较同布局子集，未替换原基准。

|环境|最快 K 组宽|K 毫秒|最快 Rust|Rust 毫秒|Rust/K|95% 配对重采样区间|
|---|---:|---:|---|---:|---:|---|
|macOS ARM64|12|55.708|ra12thin|56.612|1.0162|0.9995–1.0460|
|Linux ARM64 Clang 21|12|52.861|ra12fat|52.238|0.9882|0.9540–1.0177|
|Windows x64 4090 主机|8|181.370|ra12thin|155.496|0.8573|0.8441–0.8662|

三个比值的最大值除以最小值减一约为 18.53%。两个 ARM64 环境共用设备，分开执行。两者区间均跨 1。Windows 通过 SSH 实测，K 明显落后。Windows 的组宽 12 对 K 尤其不利，耗时中位数达 301.505 毫秒。

## 方法

使用[计时器](../compare.k)，预热 8 轮，记录 40 轮，每轮轮换一次，每项在每个位置恰好出现五次。三个 CSV 各 320 行。每次执行都将输出与本机首个程序的输出逐字节比对。未保存跨平台输出摘要。检查器按完整轮次重采样 2000 次，每次分别重选最快 K 和 Rust。区间反映这次运行的轮间波动。缺行或篡改位置的样本会被拒绝。

从仓库根目录复算数值。

```sh
d=verification/particles-screen/matched
for os in macos linux windows; do
  mode=arm
  if [ "$os" = windows ]; then mode=windows; fi
  k --jit --stdlib stdlib "$d/check.k" -- "$mode" "$d/$os.csv"
done
```

## 输入与适用范围

pa8 和 pa12 从上级目录的 ptsm8.k 生成。组宽分别为 8 和 12。先记录更新后高度是否为负，再取绝对值，反弹速度乘以负二分之一。构建和状态检查沿用[初筛说明](../README.md)。在三个环境中，长度 0 到 32 和 1000003 的六个分量最终状态均与原算法逐位一致。负零的绝对值会变成正零，不能据此认定任意浮点状态都等价。未冻结新规则或完成形式化证明。

```sh
for n in 8 12; do
  { echo 'import std;'
    sed -e "s/let B = 8;/let B = $n;/" \
        -e 's/y\[i\] = if bounce .*;/y[i] = abs(y[i]);/' \
        -e 's/0.0 - v\[i\] \* 0.5/v[i] * (-0.5)/' verification/particles-screen/ptsm8.k
  } >"pa$n.k"
done
```

对照保留 particles_scalar.rs 的生成、存储和校验逻辑，仅在临时副本中将更新改为分组。每次读取六个分量数组，完整组使用固定上界，尾组使用实际长度，运行 200 步后写回位置和纵向速度。ra8 和 ra12 与 K 使用同样的绝对值和乘法，pm12 保留条件取反。每个 Rust 源文件分别用 Fat 和 Thin LTO、opt-level 3、native、单 codegen unit、panic abort 构建。外部 Rust 输入未提交，复算现有数据无需这些文件，重新计时需要提供匹配的外部源码。以下五份输入在三平台逐字节相同。

```text
0771790db0ba888d77926cb4852a0e2059b61986836e6d4e084749fd50056a25  pa8.k
f7e8a767b4bbef2e0c1e77594c8fa8f145f4628734150f41fdad1b1fded02b92  pa12.k
e900c4ccb731acc7891e07506e2f46cfa0c48876bbae2340702b06655741a6ef  ptmatch12.rs
dca56fca7296bfa0d5222b49e0bbdb528ff7ce070693f5ae67be36b330dc2b66  ptabs8.rs
8c55ec09dc336b144fe0e374293492be475f79b42374ef91e40bd2d9e5ff1cff  ptabs12.rs
```

## Windows 组宽补测

[补测数据](windows-wide.csv)单独使用五个程序，预热五轮后测量 25 轮。pa8、pa16、pa24、pa32 的中位数依次为 185.607、312.520、312.040、311.123 毫秒，ra12thin 为 150.961 毫秒。更宽三组仅替换 B，并通过本机计时器的输出对照。此补测未计入上表区间，check.k 只接受上表的八程序名单。
