# 每组至多一次回绕的追加实验

[原版](../../bench/klang/push_write.k)每组追加最多 64 个记录，值按 97 回绕。保留每组首项的类型化引用，首项之后最多还有 63 项。[双循环版](../../bench/klang/push_stop.k)在组首算出分界，依次写入回绕前后的区间。[分段版](../../bench/klang/push_split.k)将计数器保持在高位，递增至回绕前一项，单独追加零值项后继续。两个版本沿用原分组读取逻辑。

## 等价性

沿用 dmoka bounded-model-check 已确认的[分组规则](../push-write/rules.md)，使用 freeze-rule.sh --check 核对冻结哈希。运行以下检查。

```sh
z3 verification/push-write/step.smt2
z3 verification/push-split/runs.smt2
```

前者给出三次 unsat 和一次 sat，覆盖空输入、组数、尾组、首项和全局下标。后者给出两次 unsat 和一次 sat。双循环分界落在 1 和组长之间，前后区间互斥且连续。分段版从前一项的值开始，先写入半开区间 [lane, end)，若仍有项则在 end 写入零。每次推进至少一项且不超过组长，回绕后剩余项少于一个周期。最后一个查询可达首段为空、立即回绕且仍有后续项的短组。将回绕后下标减一或把分段终点常数 96 改成 97，分别使对应查询变为 sat。

每项仅调用一次 xs_next，分段保持下标顺序，所以随机状态和键按归纳一致。高位最大为 96 乘 2 的 20 次方，低位键小于一百万，见[字段与读取验证](../push/README.md)。模型假设成功追加保持引用有效，未验证编译器和分配器实现。

另在 macOS 原生 -O3 LTO 临时副本中将长度改为参数，保留候选写入和读取代码。用种子 12345 重新逐项生成，检查每个键、值、每组首项引用读出的完整字段、引用数量、最终随机状态和两个累加和。两个候选均通过 0 至 6209 的全部长度及 1000000、16000000、64000000。

## 同场复测

按[复测说明](../../bench/diagnostics/run-medium.md)指定 --push-split 和 --blocking。原 12 个程序全部保留，新增两个 K 候选。三平台[输入清单](inputs.csv)逐字节一致。macOS 和 Linux ARM64 在同一宿主机先后执行，Windows x64 在 SSH 4090 实机执行。每个程序预热三次，正式轮换 42 轮，每平台 588 条。下表为同场中位数，单位毫秒。按轮重采样，每次重新选择最快 K 和最快 Rust。

| 平台 | 原分组写入 | 双循环 | 分段 | 最快 Rust | Rust/K | 95% 区间 |
|---|---:|---:|---:|---:|---:|---:|
| [macOS](macos.csv) | 35.180 | 34.698 | 34.989 | 38.120 | 1.099 | 1.081–1.129 |
| [Linux](linux.csv) | 32.941 | 32.494 | 32.222 | 35.943 | 1.115 | 1.095–1.132 |
| [Windows](windows.csv) | 139.094 | 137.728 | 135.685 | 125.089 | 0.922 | 0.900–0.949 |

最快 Rust 为 macOS Thin 和其余平台 Fat 的 plocal.rs。三平台最快 K 中位数均低于原分组写入，但 Windows 慢于最快 Rust。最大与最小比值之商减一为 21.00%，超过 10%。下列重放命令预期返回 1。旧十二项数据和篡改首轮槽位的记录均被新模式拒绝。

```sh
d=verification/push-split
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --push-split-platforms "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
```
