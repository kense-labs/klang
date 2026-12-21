# push 十九程序同场复测

## 设计

沿用 [push_block 的十五程序名单](../push-block/README.md)，加入两个此前单独测试的 Rust 实现各自的 Fat、Thin LTO。prblock 按 64 个键计算 u32 小计，prstop 同时按 97 回绕点分段写入。保留先前全部对照。每个程序写入 1600 万项，所有结果行检查同一输出摘要。K 保存引用，Rust 预留容量并保存下标。补充 Rust 输入是外部文件，重新构建需要[清单](inputs.csv)所列的相同源码。

使用[复测工具](../../bench/diagnostics/run-medium.md)的 --push-matched 和 --blocking。各程序先预检，预热三轮，正式轮换 38 轮，每批 722 次计时。macOS 原生 ARM64 与 Linux GCC 15 ARM64 在同一台设备先后运行。Windows 为 SSH 4090 机器，K 使用 Clang 22、LLD 和动态运行库，在单独的构建与复测进程环境中设置 K_CC 为 clang、CCC_OVERRIDE_OPTIONS 为 +-fms-runtime-lib=dll。Windows 的这项实验改变运行库依赖，不改变仓库的默认构建。没有从总时间扣减启动、输出或退出阶段。

## 验证范围

复核 [push](../push/bmc-rules.md)、[分组追加](../push-write/rules.md) 与 [轮换](../graph-51/rules.md) 的冻结 SHA-256。重跑 packed、groups、step、runs、subtotal 和 rotation 六份 SMT 模型，共十四个 unsat 和四个 sat。验证适用范围仍为原始算术、分组和位置性质，不覆盖系统运行库或调度耗时。检查器拒绝旧十五项名单、删除 fat/prstop.rs、篡改输出摘要、错误槽位、重复程序及跨平台重复文件。旧 --push-block 仍可回放。

## 结果

每列耗时为进程毫秒中位数。比值为最快 Rust 除以最快 K。95% 区间按完整轮次重采样 2000 次，每次重新选择两种语言各自最快的实现。另用 --fixed 约束 K 为 push_block，Rust 仍可在所有对照间重选。

|平台|最快 K|K 毫秒|最快 Rust|Rust 毫秒|Rust/K|95% 区间|
|---|---|---:|---|---:|---:|---:|
|[macOS](macos.csv)|write|33.876|fat/prstop|33.896|1.001|0.957–1.018|
|[Linux](linux.csv)|stop|31.807|thin/prstop|31.698|0.997|0.921–1.034|
|[Windows](windows.csv)|block|125.230|thin/plocal|127.889|1.021|0.987–1.036|
|[macOS 重建](macos-repeat.csv)|block|32.540|thin/prstop|32.602|1.002|0.973–1.022|
|[Linux 重建](linux-repeat.csv)|block|32.066|thin/prblock|35.151|1.096|1.062–1.119|
|[Windows 重建](windows-repeat.csv)|split|125.125|fat/plocal|124.325|0.994|0.953–1.007|

首轮最快 K 的比值跨度为 2.47%，Linux 中位数落后，三平台的区间均跨 1。固定 push_block.k 的首轮比值分别为 0.990、0.994、1.021，跨度 3.18%，三个区间均跨 1。两种方式均未通过。

Windows 首轮 91 条记录超过 1900 毫秒，K 占 9 条，Rust 占 82 条。全部纳入中位数与重采样，未调整进程耗时。dumpbin /dependents 核对七个 K 程序均引用 VCRUNTIME140.dll。Windows 同样配置重跑[逐项检查](../push-block/differential.md)通过，检查数量 0 到 6209 以及 100 万、1600 万和 6400 万，含保存引用和所有累加值。首批与重建批次分别比较，不拼接各平台的最佳批次。

重建批次最快 K 的跨度为 10.33%，Windows 中位数慢约 0.64%。固定 push_block.k 后 Windows 为 126.167 毫秒，比值 0.985，区间 0.942–1.001，跨度 11.25%。两种口径均超过 10% 上限，macOS 与 Windows 区间均跨 1。Windows 复测中超过 1900 毫秒的记录共 67 条，K 占 4 条，Rust 占 63 条。两批均未通过加强后的验收。

## 回放

在仓库根目录用[说明](../../bench/diagnostics/run-medium.md)构建检查器后运行。验收失败返回非零，仍可按文件单独重放。

```sh
d=verification/push-matched
for suffix in '' '-repeat'; do
    for os in macos linux windows; do
        "$dir/check" "$d/$os$suffix.csv" --push-matched
    done
    "$dir/check" --push-matched-platforms "$d/macos$suffix.csv" "$d/linux$suffix.csv" "$d/windows$suffix.csv"
    "$dir/check" --push-matched-platforms "$d/macos$suffix.csv" "$d/linux$suffix.csv" "$d/windows$suffix.csv" --fixed
done
```
