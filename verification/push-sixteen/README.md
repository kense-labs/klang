# 在回绕点之间每次追加 16 项

[纯 K 候选](../../bench/klang/push_sixteen.k)仅修改 push_block 的连续写入。每组的首项仍单独追加并保存引用。在每段无需回绕的区间中，至少剩 16 项时执行固定次数的循环，余项继续逐项追加。每项按序调用一次 xs_next。到达 97 时仍使用原来的回绕分支。保留原来的 64 项 u32 小计和尾组逻辑。

## 验证

沿用[追加规则](../push-write/rules.md)和[紧凑分组规则](../push/bmc-rules.md)，复核两份规则的 SHA-256。从[分段模型](../push-split/runs.smt2)的入口条件出发，令 lane 为待追加的位置，prev 为上一项的值。对任意合法段和任意块内位置，验证块和尾部连续覆盖，值对应全局下标模 97，高位、键和最后一次更新均可用 u32 表示。低位键小于 2²⁰，高位是 2²⁰ 的整数倍，所以模型中的加法和程序的按位或一致。随机数生成器由逐项差分覆盖，模型未证明生成器或编译器。

在仓库根目录运行 `z3 verification/push-sixteen/chunk.smt2`，依次得到 unsat、unsat、sat、sat。后两项覆盖紧接回绕的整块和不满 64 项的末组。将 (+ j 1) 改为 j 后第二项为 sat。[逐项差分指令](../push-block/differential.md)中的 push_block.k 替换为 push_sixteen.k 后在三个平台均输出 ok，覆盖 0 到 6209、100 万、1600 万、6400 万项。Windows 与计时使用相同的动态运行库选项。

## 局部筛选

复用[十九程序复测](../push-matched/README.md)首批设备和程序，1600 万项。Windows 通过 SSH 4090 执行，K 使用 Clang 动态运行库。另加两个纯 K 版本，pfix16 是本次候选，punr16 为将固定循环展开成 16 份独立推进、取模和追加语句的临时对照。每轮保留原 push_block 及 Rust prstop 的 Fat 和 Thin LTO、plocal 的 Fat LTO。采用[轮换计时工具](../graph-slice/compare.k)，移除固定五项断言，将循环次数设为名单长度的六倍，预热一个轮换后正式计时 30 轮，每次比较完整输出。CSV 依次为程序、轮次、位置和纳秒。Windows 超过 1900 毫秒的十条记录全部保留。

|平台|原版 ms|展开 ms|固定循环 ms|最快 Rust ms|Rust/固定循环|95% 区间|
|---|---:|---:|---:|---:|---:|---:|
|macOS|35.185|35.095|34.877|34.995|1.003|0.967–1.023|
|Linux|31.240|29.843|30.053|34.441|1.146|1.066–1.178|
|Windows|123.070|127.277|123.822|120.254|0.971|0.953–0.982|

固定循环相对原版的 Linux 中位数下降 3.8%，Windows 略慢，保留为独立候选。表中区间是 Rust 和固定循环的对比，无法据此判断两种 K 方案差异显著。名单只有六项，不能替代完整跨平台验收。

从仓库根目录重放，按轮次配对重采样 2000 次，每次固定 pfix16 并重选最快 Rust。对照新旧 paired_screen.k，三平台各自的 push-block/matched 和 particles-screen/matched 共六份历史文件输出逐字节相同。

```sh
d=verification/push-sixteen
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```
