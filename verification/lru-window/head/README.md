# LRU 局部表头初筛

基于 [lru_tail.k](../../../bench/klang/lru_tail.k)。headtail 在局部变量保存表头，插入时仍同步写入哨兵。headlate 推迟到遍历前写回，只有摘除头节点时才读取刚被 unlink 更新的哨兵后继。头节点命中只更新值和命中计数，容量为一的淘汰先恢复空表。候选保留原分配、范围检查、请求流和双向遍历。

## 差分测试

沿用上级目录 zero.k 的参考序列及槽布局，直接抽取候选的更新代码，使用枚举请求替换随机输入。容量 1、2、3 分别穷举长度 7、7、6 的访问与失效序列。逐条序列结束时检查计数、有效节点数、头尾及双向链接和有效值。macOS 上两版各通过 16384、2097152、2985984 条序列。分别删除容量为一的恢复和表头失效更新，两个变异都被容量一的测试检出。这里是有限差分测试，未证明任意长度。

```sh
set -eu
d=verification/lru-window/head
tmp=$(mktemp -d)
for src in "$d/headlate.k" "$d/headtail.k"; do
for cap in 1 2 3; do
ref=verification/lru-window/zero.k
{
  sed -e "s/let CAP = 2;/let CAP = $cap;/" -e '/var count = 0;/a\
        var head = 1 as u32;
  ' -e '/let i = key + 2;/,$d' "$ref"
  sed -n '/let i = key + 2;/,/head = i as u32;/p' "$src" | sed 's/if xs_mod(r >> 40, 16) == 0 {/if drop {/'
  echo '        }'
  sed -n "/^    ffi::store_u32(entry(base, 1), head);/p" "$src"
  sed -n '/assert(ffi::load_u32(prev(base, 0))/,$p' "$ref"
} >"$tmp/hcheck.k"
k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/hcheck" "$tmp/hcheck.k"
"$tmp/hcheck"
done
done
for os in macos linux windows; do
  k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
  k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os-matched.csv" --matched
done
```

## 同场对照

每次 800 万个请求，使用 [compare.k](../../particles-screen/compare.k)。每组 6 个程序，预热 6 轮后正式轮换 30 轮，检查完整输出。第一组包含两个新候选、原 tail 和 heap、Rust revheap 的 fat 和 thin LTO。第二组保留 headlate、tail 和两项 revheap，另加入同样延迟写回的 Rust hrev 两种 LTO。临时 Rust 对照只记录源码摘要。各组独立比较，表中耗时为毫秒中位数，比值固定使用 headlate，按轮配对重采样 2000 次并重新选最快 Rust。CSV 不含输出摘要，仅限诊断。

|环境|组别|headlate|tail|最快 Rust|Rust/K 和 95% 区间|
|---|---|---:|---:|---:|---|
|macOS ARM64|第一组|88.731|87.060|87.772|0.989 [0.891, 1.133]|
|Linux ARM64|第一组|131.937|152.794|147.355|1.117 [0.990, 1.271]|
|Windows 4090 主机|第一组|235.604|234.433|228.719|0.971 [0.949, 1.004]|
|macOS ARM64|同算法|156.324|160.554|149.518|0.956 [0.878, 1.043]|
|Linux ARM64|同算法|171.480|196.521|172.052|1.003 [0.900, 1.063]|
|Windows 4090 主机|同算法|233.106|236.445|232.294|0.997 [0.968, 1.027]|

第二组的三个比值跨度约 4.90%，但 macOS 和 Windows 中位数仍落后，三个区间都跨 1。两组之间 ARM64 主机的绝对时间变化明显。保留原实现，不能据此认定 K 已领先。本次只覆盖指定对照，不能代替完整名单重测。
