# 分阶段读取 CSR

[graph_stage.k](../../bench/klang/graph_stage.k) 每批先读取 64 行的边界，再读取首边，随后直接遍历。[graph_mixed.k](../../bench/klang/graph_mixed.k) 把同批边按原顺序暂存后连续遍历。两者都保留标量尾批。暂不更改基准名单。

## 验证

用 dmoka bounded-model-check 的 freeze-rule.sh --check 核对 [冻结规则](rules.md)。在仓库根目录执行以下命令。

- `z3 verification/graph-first/batches.smt2` 返回 unsat、unsat、sat、unsat。整批与标量尾部按序覆盖本层，队尾写入不改变本层顶点。
- `z3 verification/graph-slice/rows.smt2` 返回 unsat、sat、unsat、sat。64 个槽是模型 128 个槽的子集。两次预读期间 CSR 和队列不变。不同槽的写入互不影响，空行即便读到哨兵也不会消费。
- `z3 verification/graph-stage/cache.smt2` 返回 unsat、sat、unsat、unsat、unsat、unsat。给定行前缀长度 p，追加第 k 项保持此前任意有效位置，且新位置等于参考序列对应项。对 k 和行数归纳即可覆盖全批。由[队列唯一性](../graph-layers/README.md)，同批行的边数和不超过全图边数。游标逐项前进，耗尽时清空，旧存储不影响下批。重复边不能再次推进队尾。相同的边序和标记更新保证下一层队列与距离贡献一致。

模型假定 K 数组按语义追加、遍历和清空，未验证分配器或编译器。macOS JIT 将每次实际消费的 depth 和 w、每次 BFS 返回前的有效队列及最终结果与 graph_index 逐字节比较。V 取 1、63、64、65、127、128、129、4096、16384，全部一致。两份提交源码默认 V 为 1000000，JIT 均输出 9000000 和 27635866。

## 局部复测

沿用[切片试验](../graph-slice/README.md)构建方式，V 为 500000。macOS 与 Linux 使用 compare.k 的七程序版本，把数量断言改为 7，循环总轮数改为 6 倍程序数，预热 7 轮后计 35 轮。Windows SSH 4090 分别使用原五程序工具测两个候选，各预热 5 轮再计 30 轮。每次比较完整输出。CSV 按程序、轮次、位置、纳秒记录，首轮即参数顺序。gs 和 g128 为 graph_slice。所有名单的末三项均为 Rust，包含各自[原矩阵](../platforms/688aff5/README.md)中最快 Rust。

按 verify_0ac0f59.k 的算法分别从种子 3419 开始，按轮配对重采样 2000 次，每次重新选择两种语言各自最快中位数。表中耗时为毫秒。

| 数据 | 最快 K | K | 最快 Rust | Rust | Rust/K | 95% 区间 |
|---|---|---:|---|---:|---:|---|
| [macOS](macos.csv) | stage64 | 67.217 | fat/rslice | 75.742 | 1.127 | 1.099–1.199 |
| [Linux](linux.csv) | mixed64 | 85.638 | fat/rpre64 | 87.956 | 1.027 | 0.978–1.063 |
| [Windows 暂存](windows-mixed.csv) | graph_index | 140.282 | thin/rinner | 151.126 | 1.077 | 1.033–1.101 |
| [Windows 直接](windows-stage.csv) | graph_index | 130.809 | thin/rinner | 137.004 | 1.047 | 1.008–1.074 |

Windows 暂存版 191.091 毫秒，直接版 180.604 毫秒，各自均落后于同场原 K。Linux 区间跨 1。各平台名单不同，不能据此判定跨平台一致或代替全矩阵验收。
