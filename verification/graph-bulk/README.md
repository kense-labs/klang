# BFS 按行追加余边

[纯 K 候选](../../bench/klang/graph_bulk.k)从 graph_mixed 派生，每次只读当前层的 64 个已入队顶点。保持两次预读和首边处理，余边用一次切片追加替代逐元素 push。空行跳过，单边行追加空切片，未满批次保持原标量路径。原基准和 51 项图遍历名单保持不变。

## 局部验证

复核 [G1–G3](../graph-layers/rules.md)、[分批读取](../graph-first/rules.md)、[索引](../graph-index/rules.md)和[缓存拼接](../graph-stage/rules.md)的冻结摘要。重跑 graph-layers/replay、graph-first/batches、graph-index/index、graph-slice/rows 和 graph-stage/cache 的 SMT 模型。队列切片 offset 对应 head + offset，完整批次的上界不超过当前层末尾，不读取新追加的顶点。

在本目录运行 `z3 append.smt2` 得到 unsat、sat、sat。模型以任意非空行、任意缓存前缀和一个任意输出位置验证拼接后的长度、来源与边界。末行只剩一个元素时空切片可达。把起始位置错改为 lo 会重复首边，模型找到反例。假设 K 切片和 append 符合语言语义，未验证分配器或机器码。另见[九种规模逐边日志对比](check.md)。

## 局部计时

复用 [51 项名单](../graph-51/README.md)的可执行文件及构建参数，V 为 500000。qstage 用 graph_stage 同样改成整批队列切片，余边仍然直接遍历。qbulk 即本次候选。用[纯 K 工具](../graph-slice/compare.k)移除固定五项断言，把总轮数改为名单长度的六倍。每批预热一个完整轮换，然后计五个轮换。按记录首轮的程序顺序传参。每个进程使用阻塞计时，输出逐次与首个程序比较。CSV 无表头，依次为路径、轮次、位置、纳秒。

三平台各 320 次正式运行。对照包含 K 的 stage、mixed、slice、qstage 和 Rust 的 fat/rslice、thin/rslice、fat/rpre16。macOS 与 Linux 在同一 ARM64 设备先后执行，Windows 在 SSH 4090 上执行。主机有其他负载。这是筛选，缺少其他 Rust 和 K 对照，不计入三平台正式通过数量。

|平台|mixed 毫秒|qbulk 毫秒|最快 Rust 毫秒|Rust/qbulk|95% 区间|
|---|---:|---:|---:|---:|---:|
|macOS|96.222|83.268|105.053|1.262|1.219–1.310|
|Linux|105.608|102.074|100.645|0.986|0.889–1.045|
|Windows|158.884|152.753|119.673|0.783|0.774–0.797|

在本目录运行 `k --jit --stdlib ../../stdlib replay.k`。回放按固定名单检查轮次、位置和正耗时，用种子 3419 配对重采样 2000 次，每次固定 qbulk 并重新选择最快 Rust。区间针对 Rust 与 qbulk，不用于判断两个 K 版本之间的差异是否显著。

## Windows 批宽对照

[第二批](windows16.csv)七个程序各 35 轮。qbulk16 和 qstage16 仅将各自的批宽从 64 改为 16。qbulk 的中位数为 151.109 毫秒，qbulk16 为 154.211，qstage16 为 159.293。原 graph_index 和 graph_first 分别为 154.869 和 157.382。Rust rpre16 的 Fat 和 Thin LTO 分别为 120.145 和 162.610 毫秒。减小批宽没有追上 Fat LTO，保留 64 行候选。两批名单不同，单独分析。
