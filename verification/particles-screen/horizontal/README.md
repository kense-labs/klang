# 粒子水平位移合并初筛

仅供诊断，未替换正式负载。固定 100 万粒子、200 步。水平速度恒定且为 1/16 的倍数，坐标放大 16 后绝对值上界为 1023 × 16 + 128 × 200 = 41968。每步水平位置和累计位移都在 binary32 精确表示范围内。垂直方向保留逐步更新速度、位置和碰撞处理。每块 40 个粒子，整块内分五段各 8 个，尾块按实际大小处理。

## 实测检查

三个平台分别运行 axis.k、bounce.k 及下方生成的状态检查。水平逐位对照 52690944 次，垂直状态对照 52428800 次，包含 818249 次碰撞。六字段逐位对照覆盖长度 0 至 120 及 1000003。这些是有限范围程序测试，未作整程序形式化证明。

```sh
set -eu
d=verification/particles-screen/horizontal
tmp=$(mktemp -d)
cp bench/klang/rng.k "$d"/*.k "$tmp"
{
  echo 'import binary;'
  sed -e '/^import binary;/d' -e '/^let N = /d' -e 's/fn main() {/fn verify(N: i64) {/' -e '/^    var total =/,$d' "$d/linear.k"
  sed -n '/^```k$/,/^```$/p' "$d/../state.md" | sed '/^```/d'
  echo 'fn main() { for n in 121 { verify(n); } verify(1000003); }'
} >"$tmp/lcheck.k"
for test in axis bounce lcheck linear; do
  k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull -o "$tmp/$test" "$tmp/$test.k"
  "$tmp/$test"
done
for os in macos linux linux-clang linux-mixed windows; do
  k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

## 计时

使用上级目录 compare.k，8 个程序预热 8 轮、正式轮换 40 轮，包含进程启动时间。逐次比较完整标准输出。CSV 只保留计时，不能替代含输出摘要的全量验收。按轮配对重采样 2000 次，固定 linear，每次重新选最快 Rust。inputs.sha256 记录三平台核对过的源码，临时 Rust 对照未随仓库发布。axis32 和 axis40 采用相同的水平位移合并、按块处理垂直状态，分别启用 fat 和 thin LTO，另保留两个逐步计算的 Rust 对照。

|环境|linear 毫秒|pg20 毫秒|最快 Rust 毫秒|Rust/K 和 95% 区间|
|---|---:|---:|---:|---|
|macOS ARM64|39.270|47.962|37.371|0.952 [0.881, 0.989]|
|Linux ARM64 GCC 15|31.439|143.222|30.376|0.966 [0.939, 1.007]|
|Linux ARM64 Clang 21|36.902|46.297|34.208|0.927 [0.880, 0.947]|
|Windows x86-64 4090 主机 Clang 22|2134.941|148.106|128.638|0.060 [0.059, 0.061]|

Linux 初次运行发现 pg20 为 Clang 产物，linear 为 GCC 产物。保留 linux-mixed.csv 供审计，表中 GCC 行使用重编 pg20 后的独立轮换。Windows 使用默认静态运行时，四个 axis 对照中位数也都在 2130 至 2142 毫秒，而逐步更新的 ptgroup20fat 仅为 128.638 毫秒。当前计时无法分离进程启动和内部计算开销，未扣除任何延迟。

三平台均未超过最快 Rust，Linux GCC 区间跨 1。保留原实现。
