# 表达式树取余候选

保留完整树、八轮分派和乘法取余。叶值加轮次最多为 1006，低于模数 1000003。两个已归约的子树结果相加最多为 2000004，因此最多减一次模数。取负时单独处理零。候选仅用于筛选，未替换基准。

在每个平台把 reduce.k 与 bench/klang/rng.k 置于同一临时目录，用本机 K 编译器及下方原生构建选项构建。用 [compare.k](../../particles-screen/compare.k) 按 check.k 中的平台顺序传入六个程序，外层限制总运行时间。五个对照来自 [原矩阵](../../platforms/6d57c58/README.md)。预热六轮，再轮换三十轮。计时从启动前到等待返回，逐次检查退出码和完整标准输出。CSV 记录程序、轮次、位置和纳秒数，不含构建清单或输出哈希。Windows 控制台记录转换为 LF。

下表为毫秒中位数。每次配对重采样都从四个 Rust 构建中重选最快者。

|平台|原 K|候选 K|最快 Rust|Rust/K 候选|95% 区间|
|---|---:|---:|---:|---:|---:|
|macOS|6.242|4.536|7.169|1.581|1.463–1.734|
|Linux|4.097|3.292|5.067|1.539|1.290–1.665|
|Windows|2111.354|2111.985|2113.288|1.001|0.997–1.003|

候选在 macOS、Linux 分别缩短约 27% 和 20%。Windows 在 4090 机器通过 SSH 直接复测，180 次中 179 次超过一秒，含两个 K 版本全部 60 次。候选比原 K 多用 0.631 毫秒，和最快 Rust 的比值区间跨 1。三平台比值跨度约 58%，未通过。保留全部计时。

早先的[分阶段测量](../../blur-exit/matrix/README.md)中，只有 Rust 出现输出已可读后等待超过 1900 毫秒的情况。本次仅记录总耗时，无法据此判断延迟发生的阶段或原因。不得用前一批的间隔修正本批成绩。

## 重放

```sh
d=verification/interp-exit/reduce
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

## 差分

三个平台的 JIT 和原生版本各通过 840 次根结果比较，覆盖深度 0 到 20、五个种子和八轮求值，并比较最终累加值。这里只验证有限样例，逐节点全范围等价尚未证明。以下命令在仓库根目录构造测试。

```sh
set -eu
d=verification/interp-exit/reduce
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
{
    sed '/^fn main()/,$d' "$d/reduce.k"
    sed -n '/^recursive fn eval/p' bench/klang/interp.k | sed 's/eval(/reference(/g'
    cat "$d/compare.k"
} >"$tmp/test.k"
k --jit --stdlib stdlib "$tmp/test.k"
k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto \
    -D K_STACK_RESERVE=2147483648ull -o "$tmp/test" "$tmp/test.k"
"$tmp/test"
```
