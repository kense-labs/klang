# 默认工具链求和复测

使用原代码生成器。沿用[同一份输入清单](../inputs.csv)，三平台逐字节比对相同。用 --only sum --blocking 各测 1600 万元素，预热三轮，正式轮换三十轮，保留 Fat、Thin LTO 两个 Rust 版本。macOS 和 Linux ARM64 在同一台设备先后执行，Windows 使用 SSH 4090。主机存在其他编译任务，不能将两批时间变化归因于代码差异。

|平台|K 毫秒|最快 Rust 毫秒|Rust/K|95% 区间|
|---|---:|---:|---:|---:|
|macOS|33.185|46.067 Thin|1.388|1.347–1.424|
|Linux GCC 15|41.807|39.135 Fat|0.936|0.900–0.961|
|Windows|126.930|156.665 Fat|1.234|1.199–1.258|

跨度 48.30%，Linux 区间低于 1，未通过。先前 Linux Clang 的单批通过结果保留。本轮不跨批选择数据。参见[局部变换实验与证明](../../mask-sum/README.md)。

从仓库根目录以[检查器](../../../bench/diagnostics/run-medium.md)重放。单项检查应各接受 90 行，三平台验收应报告 failed 1/1。

```sh
d=verification/sum-toolchain/repeat
for f in "$d"/*.csv; do
    "$dir/check" "$f" --linux-ffd7a64 --only sum
done
"$dir/check" --case-platforms sum "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
```
