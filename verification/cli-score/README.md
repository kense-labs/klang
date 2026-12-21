# CLI 命令建议评分

[rules.md](rules.md) 经 dmoka freeze-rule.sh 冻结并复核。[结果](results.txt)来自 CBMC 6.11.0 的独立模型，使用 --unwind 10 --unwinding-assertions。第一次检查断言与数组边界，第二次用 bmc-run.sh 单独检查覆盖。最后三组 FAILURE 是预期的变异检测，分别去掉后缀保护、排除最后一对、把长度差上限改为 1。

模型取两个独立的 8 字节数组和 0 至 8 的有效长度。参考判断枚举交换位置并对每一位比较交换后的下标。实现模型按第一个不同位置检查相邻字节及剩余后缀。回退距离抽象为 0 至 8 的任意整数，约束为至少等于长度差的绝对值且仅相同串取 0。验证每个候选的得分相同或双方都大于 2，结合调用方严格小于才更新最优候选，保持接受范围内的排序与平局次序。覆盖空串、最长相同串、首尾交换、双向长度差 2 和 3、同长回退接受与拒绝。未验证原编辑距离内部实现或编译器，临时 CBMC 模型未入库。

独立差分检查直接抽取 K 函数，枚举由 0 和 255 构成的长度 0 至 8 的全部 511 个串，两两共 261121 对。参考实现实际交换相邻字节，回退使用完整距离矩阵。使用开启断言的默认构建。

```sh
dir=$(mktemp -d)
(echo 'import std;'
 sed -n '/^fn sh_command_score/,/^}/p; /^fn sh_edit_distance/,/^}/p' src/k/cli_help.k
 cat verification/cli-score/check.k) > "$dir/score.k"
k build --offline --standalone --stdlib stdlib -o "$dir/score" "$dir/score.k"
"$dir/score"
```
