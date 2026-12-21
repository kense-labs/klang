# 粒子写回与校验和合并

在上级 linear.k 的 40 项分组内，同步写回坐标和垂直速度，再把同一粒子的三项贡献用 i32 相加，按粒子顺序累加到 i64。只考察此基准的有限生成范围。水平分量放大 16 后绝对值至多 41968，[垂直单轴穷举](../../fused/README.md)观察到的截断后最大值为 21668。因此单粒子贡献的绝对值上界为 105604，一百万项累计上界为 105604000000。这里只记录程序差分与初筛，不作为整程序形式化证明。

## 逐位与累计结果对照

以下命令从实测文件生成检查副本，在写回后独立逐粒子重放原始 200 步。对照六个浮点字段和使用 i64 逐项求和的参考值。三平台输出一致，均为 0 至 120 各一行，最后一行为 1000003。

```sh
set -eu
d=verification/particles-screen/horizontal/joint
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
{
  sed -e '/^let N = /d' -e 's/fn main() {/fn verify(N: i64) {/' -e '/^    print(ps.len);/,$d' "$d/jlinear.k"
  echo '    var expected = 0;'
  sed -n '/^```k$/,/^```$/p' "$d/../../state.md" | sed '/^```/d
    /same(p.vyz.y, dz);/a\
        expected += (x0 * 16.0) as i64 + (y0 * 16.0) as i64 + (z0 * 16.0) as i64;
    /print(ps.len);/i\
    assert(ps.len == N && expected == total);
  '
  echo 'fn main() { for n in 121 { verify(n); } verify(1000003); }'
} >"$tmp/jcheck.k"
k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull -o "$tmp/jcheck" "$tmp/jcheck.k"
"$tmp/jcheck"
for os in macos linux windows; do
  k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

## 计时

使用 [compare.k](../../compare.k)，8 个程序轮换预热 8 轮，测量 40 轮。Rust 对照包含 32 和 40 宽度同步写回加 i32 局部和的版本，以及独立遍历的 axis32，各使用 fat 和 thin LTO。完整进程计时，不扣减启动和退出开销。每次检查完整标准输出，CSV 仅用于回放耗时。固定 jlinear，按轮重采样 2000 次，每次重新选择最快 Rust。临时 Rust 对照只记录摘要。

|环境|jlinear 毫秒|linear 毫秒|最快 Rust 毫秒|Rust/K 和 95% 区间|
|---|---:|---:|---:|---|
|macOS ARM64|31.967|32.764|31.161|0.975 [0.933, 0.996]|
|Linux ARM64 GCC 15|29.699|28.282|27.697|0.933 [0.889, 0.960]|
|Windows x86-64 4090 主机 Clang 22|2144.906|2142.890|2129.904|0.993 [0.992, 0.995]|

三平台中位数均落后于本组最快 Rust，保留原实现。Windows 全组整进程时间均在两秒量级，参见[独立的退出延迟调查](../phases/README.md)。本组未插入时间戳，不能据此断言每条样本的慢因。三平台结果仅适用于此处的八程序名单。
