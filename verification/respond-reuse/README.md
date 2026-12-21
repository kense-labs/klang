# JSON 响应缓冲区复用

[复用候选](../../bench/klang/respond_reuse.k)将[流式版](../../bench/klang/respond_stream.k)的局部输出缓冲区移至请求循环外。每次进入 handle 后在第一次写入前清空长度。生成、转义、数字输出及 FNV 函数保持原样。请求返回两个整数，调用方在下一请求前已汇总长度与哈希。Rust 流式版也跨请求复用缓冲区。

## 验证范围

按 dmoka bounded-model-check 复核 [冻结规则](rules.md) 的哈希。运行 `z3 verification/respond-reuse/buffer.smt2` 得到四次 unsat 和一次 sat。模型按字节检查空前缀、追加时保持相等、FNV 步骤与调用方汇总。最后一个查询允许两个缓冲区在有效前缀后保留不同字节。模型假设清空长度和顺序追加符合数组语义，写入成功且长度可表示。相同写入序列和调用先后关系由代码差异检查，未建模编译器、分配器或并发共享。

在 macOS 原生 -O3 LTO 临时副本中，于两个流式版返回前加入 `print(out[..]);`。比较 400000 条响应及最后三行统计，两个文件逐字节相同，共 92200272 字节，SHA-256 为 `3690891e93d7d9eaabb303210b9084f46a1917d5a2a2192a8b6768e8e4a8ad96`。其中 197406 次响应短于上一条。未插桩程序输出的总字节数为 91800236，校验值为 8685297199210497210。重放器拒绝篡改首个槽位及重复使用同一平台数据。

## 同场复测

按[复测说明](../../bench/diagnostics/run-medium.md)使用 --respond-reuse 和 --blocking。macOS 与 Linux ARM64 在同一主机先后运行，Windows x64 在 SSH 4090 实机运行。[输入清单](inputs.csv)逐字节一致。每平台七个程序各预热三次，正式轮换 35 轮。下表为毫秒中位数，比值为最快 Rust 除以最快 K。重采样按轮进行。

| 平台 | 原流式 K | 复用 K | 最快 Rust | Rust/K | 95% 区间 |
|---|---:|---:|---:|---:|---:|
| [macOS](macos.csv) | 120.716 | 123.116 | 165.894 | 1.374 | 1.337–1.406 |
| [Linux](linux.csv) | 130.639 | 125.405 | 158.086 | 1.261 | 1.225–1.321 |
| [Windows](windows.csv) | 202.619 | 210.416 | 261.647 | 1.291 | 1.263–1.319 |

各平台最快 K 的比值差距为 9.01%。固定复用版时差距为 8.36%，三平台区间依次为 1.299–1.380、1.225–1.321、1.212–1.275。两种方式均通过。复用版仅在 Linux 缩短中位数，保留为独立候选。上述区间比较 K 与 Rust，不能直接推断两个 K 版本的差异显著。

```sh
d=verification/respond-reuse
v=bench/diagnostics/verify_0ac0f59.k
k --jit --stdlib stdlib "$v" -- --respond-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
k --jit --stdlib stdlib "$v" -- --respond-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv" --fixed
```
