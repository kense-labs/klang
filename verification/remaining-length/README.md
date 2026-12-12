# 剩余长度判断验证

提交 `8e4ea8549ea7`。当 `data` 和 `pos` 都是简单标识符、位置为可证明非负的 i64、`n` 为正整数字面量时，K 编译器可将 `data.len - pos < n` 改写为无符号的 `pos + (n - 1) >= data.len`。前者检查剩余长度，后者检查最后一个必需元素的下标。即使 pos 已超过长度，两个条件仍然都成立。和的最大值是 2⁶⁴ − 3，可用 u64 表示。判断前不会访问该下标。

## R1 与算术安全

[冻结规则](bmc-rules.md) 的基线为 a0f9bb4。CBMC 6.11.0 检查了任意三个有符号 64 位输入，仅假定长度与位置非负、n 为正。以冻结的两百万行 logscan 对应的 main.k 为源，在其目录执行 `k --stdlib "$STDLIB" -O3 -o log.c main.k`，文件 SHA-256 为 `2f1c500ec42203bf7354028d544af47fd46df4c9e6079157fa99edc0f44da06f`。外部验证驱动提取第 2487 行条件，用符号化的无符号 n − 1 代替常量 4ULL，与原有符号判断对照。该驱动未纳入仓库。

- R1 等价性、两处有符号减法和一处无符号加法的溢出检查全部通过。驱动无循环，启用无符号溢出与展开断言。
- 独立覆盖运行检查空输入、位置超过末尾、恰好足够、少一个元素、n 为 1、三个输入均为最大值、和超过有符号上限，以及判断为真与为假。dmoka 的 bmc-run.sh 判定 VERIFIED，9/9 可达。
- 在驱动副本中将大于等于改为严格大于，plant-mutant.sh 检出了 R1 违规。相对基线检查没有新增绕过项。

CBMC 证明的是算术等价性。选择改写位置依赖编译器已有的数据流分析。检查 `test/codegen/remaining_length.k` 的生成代码可见，未证明非负的动态位置仍执行有符号减法，已证明的位置在常量 1、5、最大 i64 下使用无符号比较，常量零保留原判断。

```sh
set -eu
bash "$SKILLS/skills/bounded-model-check/scripts/freeze-rule.sh" --check verification/remaining-length/bmc-rules.md
d=$(mktemp -d)
k -o "$d/len.c" --standalone --stdlib stdlib -O3 test/codegen/remaining_length.k
clang -O2 -fsanitize=address,undefined -fno-sanitize-recover=all -o "$d/len" "$d/len.c"
"$d/len" | cmp - test/expected/remaining_length.out
```

原生消毒器检查通过。另对 125 个输入进行差分测试，包含空文件、合法行、截断、状态码越界、超过四位的数值和 CRLF。旧 K、新 K、Rust fat LTO 与 thin LTO 的退出码、标准输出及错误输出均一致。
