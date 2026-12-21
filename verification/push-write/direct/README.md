# 逐项写入与分组读取

在 4090 上检查 push_block 的 Clang 22 优化产物，内层已有四项展开，64 项小计使用向量指令。为隔离写入成本，三个候选的读取部分从 total 初始化到输出逐字节沿用 [push_block](../../../bench/klang/push_block.k)。每轮先调用 xs_next，向增长数组追加一个元素，在全局下标为 64 的倍数时保存该元素引用。原组首先写、到回绕点分段的方式仍保留作对照。

- [direct](direct.k) 使用 push_packed 的写入方式，以 i64 下标对 97 取余。
- [direct32](direct32.k) 在取余前将下标转为 u32。
- [reset](reset.k) 保持一个已左移 20 位的 u32 字段，每次追加后加 1048576，到 97 对应的值时清零。

## 复核

沿用[紧凑记录规则](../../push/bmc-rules.md)和[分组写入规则](../rules.md)，已核对两个冻结摘要。重跑 push 目录的 packed、groups，以及 push-write/step 和 push-block/subtotal 模型。在已有的打包、分组覆盖和累加上界检查之外，field.smt2 对 0 到 64000000 的长度检查任意有效迭代的下标转换和计数器归纳步。起始值为零，每次成功追加后字段等于下一下标模 97 左移 20 位，临时加法不越过 u32 上界。模型假设引用在增长后仍有效。

在仓库根目录执行 `z3 verification/push-write/direct/field.smt2`，预期 unsat、sat、sat。可达例覆盖尾组最后一次追加后清零和新组首值为零。将清零位置从 97 改为 96 时首项出现反例。另将[差分脚本](../../push-block/differential.md)中的 bench/klang/push_block.k 分别替换为三个候选路径，在 macOS 原生构建下均输出 ok。逐项检查打包记录、组首引用所读内容、最终随机状态、计数与两个累加和，覆盖 0 至 6209、100 万、1600 万和 6400 万项。

## 性能

沿用[上次测试](../tags/README.md)的规模、工具链、计时器和五个对照二进制，仅前三个 K 候选变化。每个程序写入 1600 万项。按 check.k 列出的顺序向[计时器](../../particles-screen/compare.k)传入路径，预热八轮，再轮换四十轮，每次核对退出状态和完整输出。macOS 与 Linux 在同一 ARM64 主机先后测试。Windows x64 由 SSH 直连 4090 测试，控制台记录转换为 LF。每个候选固定，按轮配对重采样 2000 次，每次重选四个 Rust 构建中耗时中位数最低者。结果限于本次筛选。

```sh
d=verification/push-write/direct
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

缺行、错位、零耗时、替换程序及混用上轮名单均被拒绝。下表为毫秒中位数。

|平台|push_block|direct|direct32|reset|最快 Rust|
|---|---:|---:|---:|---:|---|
|macOS|32.256|34.729|34.859|32.367|Fat prstop 32.496|
|Linux|33.153|44.945|42.907|35.013|Thin prstop 34.194|
|Windows|104.461|105.853|101.165|103.446|Thin prblock 93.504|

三个平台的 JIT 与原生重放结果逐字节一致。Windows 共有 84 条记录超过 1 秒，全部保留。direct32 的中位数比 push_block 低 3.15%，但与最快 Rust 的耗时仍相差 7.66 毫秒。该版本在 Windows、macOS、Linux 的 Rust/K 比值及 95% 区间分别为 0.924 (0.863–0.969)、0.932 (0.897–0.957)、0.797 (0.753–0.853)。这些区间比较 Rust 与 K，不能证明两个 K 实现之间的差异显著。两台 ARM64 环境均由原版领先，保留原实现。不同批次的 Windows 时延波动较大，未跨批比较绝对耗时。
