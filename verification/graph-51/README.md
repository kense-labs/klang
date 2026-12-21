# 同名单图遍历验收

[运行说明](../../bench/diagnostics/run-medium.md)及[输入摘要](inputs.csv)。在 c8c6ce4 的 8 个历史 K 程序和 20 个 Rust 源程序各两种 LTO 的基础上，加入 graph_slice、graph_stage 和 graph_mixed。三平台 33 个输入文件的 SHA-256 清单逐字节相同。17 个临时 Rust 对照仅在复测目录，仓库只保存其摘要。

## 调度验证

用 dmoka bounded-model-check 的 freeze-rule.sh --check 核对 [rules.md](rules.md)。运行 `z3 verification/graph-51/rotation.smt2` 得到 unsat、unsat、unsat、sat。符号模型覆盖 1 到 51 个程序，正式轮数为 30 到 58，三个预热轮的偏移亦非负。固定轮的不同位置、同一轮换内固定位置的不同轮次均映射到不同下标。每轮换使用同一排列，重命名不影响单射。最后一项检查第 51 轮最后一个位置可达。

`k --jit --stdlib stdlib verification/graph-51/check.k` 枚举所有名单长度，累计检查 55704 个正式位置，另检验预热不计入结果。检查假设洗牌是排列，运行时回放另核对每轮成员与各位置次数。该模型不证明时钟精度或调度公平性。

负例覆盖冲突名单、缺少和修改 graph_mixed.k、以历史 48 个程序的结果验证新名单、损坏输出字段和跨平台重复文件。旧模式仍能回放 Linux 2304 条原图结果、432 条 push_write 结果以及原三平台 16 项矩阵。

## 实测

沿用[原矩阵](../platforms/688aff5/README.md)设备，Windows 在 SSH 4090 上使用支持异步 DAP 的自举编译器。三平台均使用阻塞等待，每项先独立核对输出，随后预热 3 轮，正式计时 51 轮。macOS 和 Linux 使用同一台硬件，前者结束后才启动后者。Windows 计时初期另有一个较早启动的 rustc 进程，可能带来负载干扰。每次重采样在同轮配对，重新选择各语言最快中位数。区间使用 2000 次重采样的第 50 和第 1950 个有序比值。

| 数据 | 最快 K | 毫秒 | 最快 Rust | 毫秒 | Rust/K | 95% 区间 |
|---|---|---:|---|---:|---:|---|
| [macOS](macos.csv) | graph_stage | 63.080 | thin/rslice | 74.919 | 1.188 | 1.027–1.221 |
| [Linux](linux.csv) | graph_slice | 59.464 | fat/rslice | 55.676 | 0.936 | 0.887–1.018 |
| [Windows](windows.csv) | graph_slice | 163.863 | fat/rpre16 | 176.293 | 1.076 | 1.007–1.103 |

三份数据各 2601 条正式计时，输出摘要相同。验收命令返回 1。最大比值除以最小比值减一为 26.85%，超过 10%。Linux 的 K 比最快 Rust 多用约 6.8% 时间，区间跨 1。此前[局部试验](../graph-stage/README.md)中暂存版的领先没有复现，本轮 Linux 暂存版为 63.591 毫秒。没有据此更改默认实现或其他 15 项的验收结论。

```sh
d=verification/graph-51
for platform in macos linux windows; do
    k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- "$d/$platform.csv" --graph-stage
done
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --graph-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
```

## Linux 更换编译器的复测

[Clang 21 数据](linux-clang.csv)单独保存。Ubuntu ARM64 容器以临时目录内的 Clang 21.1.8 和 LLVMgold 编译 K 输出，设置 K_CC=clang。11 个 K 二进制的 .comment 段均含 Clang 版本号。rustc 仍为 1.100.1，LLVM 23.1.5。沿用同一份输入清单，未变更 K 或 Rust 优化参数。重建全部程序后完成 2601 次正式计时。期间在宿主机执行过小规模 JIT 差分测试，两个编译器的批次未交错运行，不能将差异完全归因于工具链。

最快 K 为 graph_stage，91.443 ms。最快 Rust 为 thin/rslice，95.480 ms。Rust/K 为 1.044，95% 区间 0.896–1.060。将上述验收命令的 Linux 文件替换为 linux-clang.csv，配合原 macOS 和 Windows 数据，差距为 13.75%，返回 1。区间跨 1，且平台差距超过 10%，保留默认工具链。
