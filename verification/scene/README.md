# 场景树逐帧更新

[原版](../../bench/klang/scene.k)先扫描池，再递归合成变换。[步长版](../../bench/klang/scene_stride.k)从帧号模 7 开始，每隔 7 个节点修改一次局部平移。[融合版](../../bench/klang/scene_fused.k)在递归访问中按原条件修改当前节点的局部平移。保留每个节点的子列表、矩阵计算顺序和 16 帧工作量。

## 验证

按 dmoka bounded-model-check 流程用 freeze-rule.sh --check 核对[规则](rules.md)。执行 `z3 verification/scene/update.smt2` 返回四个 unsat、两个 sat。检查追加时写入的编号、等差下标与余数条件双向对应、前序访问每一步的局部变换状态以及相同父变换下的合成结果。两个见证覆盖第零帧根节点与末帧未移动的非根节点。

每次 build 先向只增长的池追加一个节点，再依次递归构造各子树，并且仅将每次调用返回的根追加到本节点一次。由剩余深度归纳，各子树占不相交的连续区间，遍历次序与池下标一致。深度 14 且最多四个子节点时，上界为 357913941 个节点，编号适合 i32。证明以成功构建且引用有效为前提，不保证每棵理论上可能的树都能装入相对引用的地址范围。

模型以不透明值表示一次局部修改后的载荷，以相同的函数表示两路矩阵合成。父节点在子节点之前合成，本节点只读自己的局部值和父节点的世界变换。相同操作数和运算顺序使世界变换及有序求和一致。模型不验证浮点后端、内存分配器或完整递归代码。

macOS JIT 和原生 -O3 对照深度 0、1、3、6、14。临时副本在每帧前将访问计数清零，在合成前断言当前编号等于计数并递增，递归返回后断言计数等于池长度。深度 0 至 6 的四个样本额外输出每个节点的编号、子节点编号、局部与世界矩阵和平移。各版本每个深度的记录逐字节相同。深度 14 的[逐帧记录](frames.txt)前三列为帧号、访问数和累计和，最后两行是原始输出。

## 性能复测

按[运行说明](../../bench/diagnostics/run-medium.md)使用 --scene-update 和 --blocking，沿用[原平台和工具链](../platforms/688aff5/README.md)。macOS 与 Linux 顺序执行。Windows 通过 SSH 4090 直接运行，观察到并发的 rustc 进程。三个平台[输入摘要](inputs.csv)逐字节相同，每台机器预检七个程序，预热三轮后正式轮换 35 轮。每次核对输出摘要。Rust 保留 Box 和 Arena 的 Fat、Thin LTO。按轮配对重采样 2000 次，每次重新选择最快 Rust。表中耗时为毫秒中位数。

| 数据 | 原版 | 步长版 | 融合版 | 最快 Rust | Rust/融合版 | 95% 区间 |
|---|---:|---:|---:|---:|---:|---|
| [macOS](macos.csv) | 48.734 | 43.207 | 44.933 | 51.636 | 1.149 | 1.060–1.222 |
| [Linux](linux.csv) | 48.313 | 43.052 | 43.018 | 49.854 | 1.159 | 1.103–1.213 |
| [Windows](windows.csv) | 177.333 | 165.443 | 156.512 | 185.727 | 1.187 | 1.162–1.211 |

共 735 条正式计时，包括 Windows 一条超过 1900 毫秒的记录。固定融合版时三平台比值差距为 3.26%，固定步长版时为 6.46%，按最快 K 时为 3.12%。三种方式均通过这个负载的验收。融合版在 Linux 和 Windows 上的中位数较低，且无需依赖节点编号与下标相等来选择更新目标。原版和两种候选均保留。

```sh
d=verification/scene
v=bench/diagnostics/verify_0ac0f59.k
k --jit --stdlib stdlib "$v" -- --scene-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
k --jit --stdlib stdlib "$v" -- --scene-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --stride
k --jit --stdlib stdlib "$v" -- --scene-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --fused
```
