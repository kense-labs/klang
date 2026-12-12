# 分块生成并累加掩码求和

[候选](b16.k)仍生成并保存 1600 万个 i32，随机状态逐项推进。每次向数组追加最多 16 项，随后在新增切片上执行原有的八轮异或累加。完整数组保留到程序结束。只用于探索生产与读取间隔对性能的影响。原 [sum 控制基准](../../../bench/klang/sum.k)先生成全部数据再扫描，保持不变。没有修改编译器或完整矩阵。

## 结果与限制

使用 [compare.k](../../particles-screen/compare.k) 按 check.k 中的程序顺序预热六轮并轮换 30 轮，逐次检查完整输出和退出码。每行包含路径、轮次、位置和耗时纳秒。三个候选只在块宽上有差别。原 K 和两种 Rust 构建复用原矩阵二进制，保留原优化参数。macOS 和 Linux 在 ARM64 主机上先后测量。Windows 在 4090 主机上测量，原 K、32 项和 128 项分别有 4、4、3 次超过一秒，全部保留。

|平台|原 K|16 项|32 项|128 项|最快 Rust|Rust/16 项|95% 区间|
|---|---:|---:|---:|---:|---:|---:|---|
|macOS|31.928|31.053|31.149|31.499|40.273 Thin|1.297|1.252–1.340|
|Linux|34.871|31.660|34.372|34.387|35.341 Fat|1.116|1.081–1.150|
|Windows|133.023|134.956|130.448|132.023|152.776 Fat|1.132|1.103–1.156|

表中耗时为毫秒中位数。区间固定 16 项候选，按轮配对重采样 2000 次，每次重选最快 Rust。Linux 中位数较原 K 低约 9.2%，Windows 高约 1.5%。16 项候选的跨平台比值跨度约 16.2%，未达到 10% 门槛。未改变验收名单。

从仓库根目录执行以下命令。三份数据在 JIT 和原生检查器上的输出逐字节一致。

```sh
d=verification/mask-sum/blocks
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

## 差分与证明范围

核对上级目录的 bmc-rules.md 摘要并重跑 pair.smt2 与 fold.smt2，结果分别为 unsat、sat、sat 和 unsat、sat。两者检查连续掩码分组的算术，只覆盖每个切片内部已有的优化。没有证明分块调度。Linux 生成代码仍含低三位掩码清除，GCC 15 的 16 项写入循环展开为连续的随机状态推进。

以下命令使用相同的生成和累加代码。另逐项重放随机数，验证内容、最终状态和长度，按原顺序扫描全数组计算参考和。macOS 上三个宽度在 JIT 和原生构建均输出 ok。覆盖 0 至 512、65537 和 16000000 项。归档候选只更新了文件开头的注释。

```sh
set -eu
d=verification/mask-sum/blocks
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for n in 16 32 128; do
    sed -e '/^let N =/d' -e 's/^fn main() {/fn verify(N: i64) {/' \
        -e "s/< 16 /< $n /;s/else { 16 }/else { $n }/" \
        -e '/    print(data.len);/,$d' "$d/b16.k" >"$tmp/check$n.k"
    cat "$d/reference.k" >>"$tmp/check$n.k"
    k --jit --stdlib stdlib "$tmp/check$n.k"
    k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto \
        -D K_STACK_RESERVE=2147483648ull -o "$tmp/check$n" "$tmp/check$n.k"
    "$tmp/check$n"
done
```
