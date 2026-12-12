# 203 程序统一复测

**4 项通过，1 项只需复测，11 项不达标。** 详见[三平台比值与判定](results.csv)。出现中位数落后或跨度超过 10% 时，即使同时需要复测，也计入不达标。5 项的置信区间含 1，其中 4 项还违反了其他门槛。

|结论|负载|
|---|---|
|通过|strlist、scene、calc、respond|
|中位数和跨度合格，区间含 1|sexp|
|至少一个平台的最快 K 落后，同时跨度过大|push、graph、words、lru|
|三平台最快 K 均领先，跨度过大|sum、records、tree、interp、particles、bintrees、blur|

## 范围与复现

使用 6d57c58 的统一名单和运行器。三平台均在编译前核对了 133 个源码文件的组合摘要，所有 203 个可执行文件均通过输出预检。每个程序预热三次，正式轮数为至少 30 且能完整轮换的最小值。每平台 7713 条正式记录，合计 23139 条。每次都检查完整输出的 SHA-256。Rust 采用 opt-level=3、target-cpu=native、codegen-units=1、panic=abort，分别测 Fat 和 Thin LTO。K 采用 -O3 --cpu=native --lto，栈保留参数由[统一运行器](../../../bench/diagnostics/run_medium.k)设置。三平台均用 --blocking，在进程外限制总时长。

|环境|编译工具|最快 K 中位数领先|单平台区间含 1|
|---|---|---:|---|
|[macOS 27.2.1 ARM64](macos/report.csv)|Apple M6，Apple Clang 21.0.0，rustc 1.100.0|16/16|push、graph、sexp、lru|
|[Linux ARM64 容器](linux/report.csv)|同一台 M6，GCC 15.2.0，rustc 1.100.1|13/16|graph、lru|
|[Windows x86-64](windows/report.csv)|SSH 4090，Xeon w5-2445，Clang 22、LLD，rustc 1.98.1|15/16|push、tree|

K 编译器源码最后变更在 b2420eb。macOS 使用已有 ede40af 本机构建，Linux 使用已有 b2420eb 构建，Windows 从 55be728 源码加本次运行器重建 Release 编译器。三者运行时标识均为 ad0b647c1a57。三套编译器的构建环境各异。macOS 与 Linux 依次运行，Windows 在独立主机上运行。没有为测试关闭后台任务或锁定频率。整个矩阵使用固定名单，另测的 words 位图、粒子和 LRU 初筛未混入成绩。原始外部 Rust 对照未纳入仓库，重建需要完整的外部输入目录。

从仓库根目录按[运行说明](../../../bench/diagnostics/run-medium.md)编译检查器。以下三个报告应与各目录 report.csv 相同。三平台命令预期返回 1，并在 CSV 后输出 `failed 11/16, retest 5/16`。

```sh
d=verification/platforms/6d57c58
for os in macos linux windows; do
    "$dir/check" --matrix-report "$d/$os" | diff - "$d/$os/report.csv"
done
"$dir/check" --matrix-platforms "$d/macos" "$d/linux" "$d/windows"
```

## 影响解读的因素

- Linux 的 words 比值为 0.967，95% 区间为 0.900 至 0.988。Linux graph、lru 和 Windows push 的中位数也落后，但区间含 1。
- Windows 的 interp 和 blur 中，336 条 Rust 记录全部超过一秒，138 条 K 记录均低于一秒。最快 Rust 的中位数分别为 2111.46 和 2118.09 毫秒。保留所有时间，未做扣减。此前[独立调查](../../particles-screen/horizontal/phases/README.md)在部分程序上发现输出后的退出延迟。本次未对这两个负载插桩，不能直接归因。
- 每个平台分别选择最快 K 和最快 Rust。通过表示名单中至少有一种 K 实现达到要求，并不保证单个固定实现跨平台均领先。历史分批汇总与本次结果使用不同的测量时段，不应据此推断编译器版本发生回归。
