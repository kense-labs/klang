# push 完整分组求和

[候选](../../bench/klang/push_block.k)沿用 push_split.k 的逐项追加、随机状态和引用保存方式。每次读取保存的引用后处理对应的连续分组。恰好 64 项时先用 u32 累加低 20 位，再将小计加入 i64。尾组仍按原方式逐项累加。输入 1600 万项的正式复测没有尾组，尾组行为另由差分测试覆盖。

## 规则和证据

复用经确认并冻结的[紧凑记录规则](../push/bmc-rules.md)与[追加规则](../push-write/rules.md)。依赖成功追加且引用仍有效的原假设。以下检查在仓库根目录执行。

```sh
z3 verification/push/packed.smt2
z3 verification/push/groups.smt2
z3 verification/push-write/step.smt2
z3 verification/push-split/runs.smt2
z3 verification/push-block/subtotal.smt2
z3 verification/graph-51/rotation.smt2
```

前四组模型合计给出十个 unsat 和两个可达性 sat，检查打包读回、分组覆盖、首项引用、全局累加边界和写入回绕。新增 [subtotal.smt2](subtotal.smt2) 对 P3、P4 做局部归纳检查。任意完整组处理 i 项后小计在 0 到 i × 999999 之间。第零项之前该约束强制小计为零。再加入一个合法键后，上界为 (i + 1) × 999999，最大 63999936。32 位取模保持原值，加到此前前缀后得到原来的逐项和。Z3 返回 unsat，随后证明最大规模最后一组的上界可达，返回 sat。将模数改为 65536 会使第一项返回 sat。轮换模型覆盖 1 到 51 个程序，得到三次 unsat 和一次 sat。

模型只检查算术和分组，实际实现另有[差分测试](differential.md)。覆盖 0 至 6209 的全部长度和 100 万、1600 万、6400 万项。逐项对照字段、引用读数、随机状态、长度及累加器。macOS、Linux 和 Windows 结果均为 ok。

## 复测

按[运行说明](../../bench/diagnostics/run-medium.md)启用 --push-block 和阻塞等待。原 14 个程序全部保留，增加一个纯 K 候选。三平台的[输入清单](inputs.csv)逐字节一致。每平台 3 轮预热后记录 30 轮，合计 1350 条正式记录。macOS 和 Linux ARM64 在同一宿主机上先后运行，Windows x64 使用 SSH 4090 实机。以下均为进程耗时中位数，单位毫秒。

|环境|原分段版|完整块小计|最快 Rust|最快 Rust / 最快 K|95% 区间|
|---|---:|---:|---:|---:|---|
|macOS ARM64|31.797|31.266|34.630|1.108|1.077–1.131|
|Linux ARM64 GCC 15|27.591|27.261|31.914|1.171|1.158–1.183|
|Windows x64|133.097|136.747|122.415|0.920|0.901–0.946|

三平台最快 Rust 均为 fat/plocal.rs。每次抽样重选最快 K 的比值跨度为 27.29%。固定 push_block.k 时，Windows 的 Rust/K 为 0.895，95% 区间 0.845–0.928，三平台跨度 30.78%。Windows 有 31 条计时超过 1900 毫秒，全部保留。两种口径均未通过，不替换原有基准。

```sh
d=verification/push-block
check=bench/diagnostics/verify_0ac0f59.k
k --jit --stdlib stdlib "$check" -- --push-block-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
k --jit --stdlib stdlib "$check" -- --push-block-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --fixed
```

新模式拒绝旧的 14 项名单、重复的平台文件及首行槽位改动。原 --push-split-platforms 和完整 --platforms 模式仍可重放原数据。

## 补充对照

另用两个临时 Rust 输入。prblock.rs 只把 plocal.rs 的完整分组读取改成同样的 u32 小计。prstop.rs 还将写入改为每组首项保存索引，按值是否回绕分成两段。两者均保留逐项追加、预分配和原校验和，每个分别测 Fat、Thin LTO。三平台使用相同源文件。额外源码未提交，哈希如下。

```text
4352a7c0875a680df3962bb4dd4e606ac072b90b6880c55a3301124235b06b28  prblock.rs
cfac076771a0924c237814701727acfb28e6f0ab70cb10316260839f00e3a6dd  prstop.rs
```

每平台使用[四列计时器](../particles-screen/compare.k)预热 8 轮、正式测量 40 轮，记录程序名、轮次、位置和纳秒数。两项 K 使用正式复测中的二进制，六个 Rust 程序包括原 plocal 和两份新增源码的 Fat、Thin LTO 版本。每次运行和本机首个参考输出比较，未单独保存跨平台摘要。补充实验仅用于检查更强的对照是否改变结论。95% 区间在每次配对重采样时重新选择最快 K 和 Rust。

|环境|分段版|完整块小计|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---|---:|---:|
|macOS|33.359|32.451|prstop Thin 32.300|0.995|0.970–1.011|
|Linux|31.564|30.614|prblock Thin 35.099|1.147|1.129–1.167|
|Windows|135.007|159.023|plocal Thin 125.822|0.932|0.886–0.947|

macOS 的优势在加强 Rust 对照后不再明确，Linux 本轮仍领先，Windows 仍落后。Windows 的 320 条补充记录中有 65 条耗时超过 1900 毫秒，其中完整块小计占 18 条，原分段版占 4 条。全部保留，未从总耗时推断算法本身的开销。补充名单的三个数据文件可独立重放。

```sh
d=verification/push-block
for os in macos linux windows; do
  k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/matched-$os.csv"
done
```

共用[配对重采样模块](../paired_screen.k)后，原有 12 份粒子筛选数据的结果均与提取前逐字节相同。补充检查器拒绝错误的平台名单和重复槽位。

## Windows 动态运行库对照

在 4090 上单独设置 Clang 的 CCC_OVERRIDE_OPTIONS 为 +-fms-runtime-lib=dll，原编译器不变，使用 --push-block 和 --blocking 重新构建全部 15 个程序。两轮的 inputs.csv 与原清单一致。首批七个 K 程序均以 dumpbin /dependents 确认引用 VCRUNTIME140.dll。只在临时构建进程环境中指定这一选项。此配置引入额外依赖，不是默认发布配置。不同批次存在环境差异，不能将所有变化归因于链接方式。

固定 K 为 push_block.k，各批均 450 条数据，分别搭配同一份原 macOS 和 Linux 记录回放。将上面三平台命令的 windows.csv 替换为对应文件即可重放。

|数据|K 毫秒|最快 Rust 毫秒|Rust/K|95% 区间|三平台跨度|
|---|---:|---:|---:|---:|---:|
|[首轮](windows-dll.csv)|117.675|126.243 fat/plocal|1.073|1.038–1.105|9.12%|
|[重建复测](windows-dll-repeat.csv)|118.157|126.468 fat/ppush|1.070|1.034–1.083|9.38%|

首轮和复测分别有 18 和 20 条超过 1900 毫秒的记录，均为 Rust，全部保留。选最快 K 的跨度分别为 9.12% 和 9.32%。这两轮只证明原 15 程序名单下的结果。更强的两种 Rust 对照见 [19 程序同场复测](../push-matched/README.md)。
