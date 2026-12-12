# 20 粒子分组复测

[候选源码](pg20.k)从[16 粒子版](../split/README.md)扩展而来。完整组的每一步按 8、8、4 处理，尾组按实际长度处理，保留原来的 200 步、写回和逐项校验。三平台的基准源码逐字节相同。原生状态检查拼接[参考计算](../state.md)，对长度 0 到 80 和 1000003 的六个分量逐位比较，三平台均通过。检查的是固定种子的最终状态，未完成形式化证明。

同场保留 16 粒子 K 和使用单循环的 16 粒子 Rust，加入 20 粒子 K、同样分三段的 Rust 和单循环的 20 粒子 Rust。每个 Rust 源文件均测 Fat、Thin LTO。每个平台共 8 个程序，预热 8 轮后轮换 40 轮，按[同布局复测](../matched/README.md)方法对每一轮的输出做本机对照，并按轮配对重采样 2000 次。Windows 使用 SSH 4090 实机。表内为进程耗时中位数，单位毫秒，未扣除任何时间。

|平台|K 16|K 20|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---|---:|---:|
|macOS ARM64|34.563|31.072|单循环 20 Fat 29.804|0.9592|0.9543–0.9611|
|Linux ARM64 Clang 21|35.234|31.639|单循环 20 Fat 30.294|0.9575|0.9167–0.9798|
|Windows x64|135.129|129.180|分三段 20 Fat 125.424|0.9709|0.9324–0.9842|

三平台比值最大值除以最小值减一为 1.40%。所有区间仍低于 1，未通过性能验收。这是同布局子集，未保存跨平台输出摘要，未替换原始基准。沿用原模式重放旧名单的结果不变。用新模式重放 16 粒子名单在首行被拒绝。

```sh
d=verification/particles-screen
for os in macos linux windows; do
  mode=arm
  if [ "$os" = windows ]; then mode=windows; fi
  k --jit --stdlib stdlib "$d/matched/check.k" -- "$mode" "$d/group20/$os.csv" --group20
done
```

新增输入的 SHA-256 见下表。外部 Rust 输入未提交，重放 CSV 无需这些文件。

```text
35c1a194c2706ca56381ea32ab4ec4ea57b5e965ad12dfa4ca254442721ed8a7  pg20.k
13d2f20207bd2bc1930e57830e5b864e67b082c30ccc6436c0dd72d8eb605bbf  ptgroup20.rs
0506afc950cbab541319a187880d9e68152dbd82c91b1ea37a2a240ffa883376  ptabs20.rs
```
