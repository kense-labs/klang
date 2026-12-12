# 五体模拟的调度验证

按 dmoka bounded-model-check 流程冻结[调度规则](bmc-rules.md)。[参考实现](../../bench/plb/nbody/1.k)的循环顺序决定每个天体下一次应与谁交互。只有双方的下一位伙伴恰好是彼此时才能执行这次交互。[生成器](schedules.k)遍历所有满足此条件的选择，回溯时恢复双方进度。每个叶子覆盖十对，双方进度之和每步增加二，最终五个进度都等于四。遍历结果共 12 种，编号从 0 开始。

生成器直接读取 1.k 并截取原有的交互算术，依赖当前函数名和语句形式。early 在某天体第四次更新后立即推进其位置，late 在全部交互后统一推进。bench 输出独立的计时程序，check 同时包含原循环和待测循环，并附加[差分测试](compare.inc.k)。从仓库根目录用 Bash 复核。

```bash
set -e
dir=$(mktemp -d)
k build --offline --stdlib stdlib -O3 -o "$dir/gen" verification/nbody/schedules.k
for mode in early late; do
    for n in {0..11}; do
        "$dir/gen" "$n" "$mode" check > "$dir/check.k"
        k build --offline --standalone --stdlib stdlib -O3 --lto --cpu=native -o "$dir/check" "$dir/check.k"
        "$dir/check"
    done
done
"$dir/gen" 3 early bench > "$dir/wave.k"
k build --offline --standalone --stdlib stdlib -O3 --lto --cpu=native -o "$dir/wave" "$dir/wave.k"
"$dir/wave" 5000000
```

24 个程序均逐步比较前 10000 步，另从初态独立运行 16 种步数，包括 0、50 万和 500 万。每次使用 binary::bits_of_f64 比较全部 35 个字段。对分组候选另外验证前 256 步的每一位。差分结果限于参考太阳系初态和本机工具链。[性能与原始数据](../../bench/diagnostics/nbody-order.md)单独记录。

## 有界模型

临时 CBMC 驱动从 24 种显式调度和 15 个分组实验中提取每条事件序列，另纳入复测的 3 early 副本。分组实验在顺序 0、2、3、6、11 上分别取 2、5、10 个天体对为一组。每个序列含 10 次交互和 15 次坐标推进。驱动以非确定输入从 40 个序列中选择一个。交互记录两个端点、两次权重读取的来源编号。直接调用的权重是局部变量，按本对编号建模。分组版本由位移数组的 x 分量提取每个槽位的来源编号，再按质量乘法实际使用的组号和槽号查表。

对每次交互检查端点顺序、唯一性、两个来源编号、双方尚未移动以及各自的下一位伙伴。对每次坐标推进检查该天体已经交互四次且该坐标未移动过。终态检查每个天体完成四次交互和三次坐标推进。模型只验证调度和槽位来源，未证明浮点指令或所有初始状态的数值等价。

CBMC 6.11.0 使用 --function main --unwind 6 --unwinding-assertions --unsigned-overflow-check，基础运行 29 项检查全部通过。覆盖运行的提前推进、统一推进、分组和复测副本四类均可达。分别删除交互、重复交互、交换端点、颠倒伙伴次序、提前推进、重复坐标、串用权重的七个变异均触发断言。临时 C 驱动和分组实验源码未入库。上面的 K 命令可独立重跑 24 个直接调度的逐位测试。
