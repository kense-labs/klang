# LRU 滚动窗口复测

保留窗口 8 作为独立诊断候选。三平台均有现有 K 版本更快，不替换原版。零号槽方案初筛未入选，未参加正式轮换。

每个程序处理 800 万次请求。三平台输入清单相同，8 个 K 与 26 个 Rust 程序预热三轮后轮换 34 轮，每个平台 1156 次正式运行。按[复测说明](../../bench/diagnostics/run-medium.md)重放三个 CSV。下表为毫秒中位数，括号给出 Rust/K 的区间。每个平台独立选择最快 Rust。

|平台|最快 Rust|最快 K|最快 K 比值|窗口 8|窗口比值|
|---|---|---|---|---|---|
|macOS ARM64|thin/revheap 82.668|bidirectional 89.532|0.923 (0.851–1.095)|90.291|0.916 (0.769–1.092)|
|Linux ARM64|fat/revheap 214.995|heap 222.893|0.965 (0.893–1.034)|247.730|0.868 (0.807–0.912)|
|Windows x86-64 4090 主机|thin/revheap 252.899|tail 251.810|1.004 (0.964–1.019)|265.031|0.954 (0.901–0.971)|

各平台最快 K 的比值跨度为 8.77%，三个区间都跨 1。固定窗口版跨度为 9.95%，Linux 和 Windows 区间均低于 1。两种口径都未通过。macOS 与 Linux 共用硬件，计时期间有短时验证任务，尤其 macOS 波动较大。复测应独占机器。Windows 使用 688aff5 编译器，另外两台环境使用 b2420eb，其间构建选项改动仅影响 GCC。

## 验证边界

按冻结的 rules.md 检查。Z3 对 window.smt2 应输出四次 unsat 和一次 sat，分别检查编码与窗口递推反例及可达性。每次先读旧槽，再在仍有请求时填入下一轮同槽操作。zero.smt2 期望一次 unsat 和三次 sat，比较摘除和插入后的链接与计数，并检查未满缺失、单节点命中与淘汰可达。改成覆盖后读取或把空操作槽改为 1 均会出现反例。

模型只覆盖局部转换。生成阶段不读取链表由源码检查，完整程序由输出摘要对照。下面从仓库根目录调用 K 检查四种窗口的请求序列和随机状态，并对容量 1、2、3 的零号槽实现分别穷举长度 7、7、6 的操作序列。requests.k 需要拼接到候选源码后运行。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for w in 4 8 16 32; do
  sed -e "s/let WINDOW = 8;/let WINDOW = $w;/" -e 's/fn main()/fn benchmark()/' bench/klang/lru_window.k >"$tmp/test.k"
  cat verification/lru-window/requests.k >>"$tmp/test.k"
  k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/check" "$tmp/test.k"
  "$tmp/check"
done
set -eu
tmp=$(mktemp -d)
for cap in 1 2 3; do
    sed "s/let CAP = 2;/let CAP = $cap;/" verification/lru-window/zero.k >"$tmp/test.k"
    k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/test" "$tmp/test.k"
    "$tmp/test"
done
```
