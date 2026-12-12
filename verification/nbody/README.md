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

## 分坐标更新顺序

[axes.k](axes.k)在参考程序的每次交互内部，按指定顺序计算位移、更新速度和推进位置。距离平方的加法顺序、权重表达式、双循环范围保持不变。body 先完成一个天体的三个分量，axis 在处理一个坐标时依次更新双方。工具按参考源码的行结构生成程序，参考内核变更后需重新检查行号和依赖。

```bash
set -e
dir=$(mktemp -d)
k build --offline --stdlib stdlib -O3 -o "$dir/axes" verification/nbody/axes.k
for mode in axis body; do
    for order in xyz xzy yxz yzx zxy zyx; do
        "$dir/axes" "$order" "$mode" check > "$dir/check.k"
        k build --offline --standalone --stdlib stdlib -O3 --lto --cpu=native -o "$dir/check" "$dir/check.k"
        "$dir/check"
    done
done
"$dir/axes" yxz axis bench > "$dir/axis.k"
k build --offline --standalone --stdlib stdlib -O3 --lto --cpu=native -o "$dir/axis" "$dir/axis.k"
"$dir/axis" 5000000
```

12 种组合均通过上述 35 字段逐位检查。对生成的 bench 源码核对位移语句集合、距离表达式、速度更新方向和坐标归属。临时 CBMC 驱动提取 12 种顺序的速度和位置更新序列，非确定选择一种，在相同的升序双循环内为每个天体的每个坐标单独记录进入的伙伴和权重来源。复用上文的 N1 至 N4 规则和 CBMC 参数，195 项检查全部通过。覆盖了 xyz axis、yxz axis、zyx body 三个见证点。重复更新某速度分量、取错质量、漏掉一次更新、重复推进某坐标四个独立变异均触发断言。驱动未入库，K 逐位测试可直接重跑。见[机器码与计时](../../bench/diagnostics/nbody-axes.md)。

## 跨步切分

在 early 模式追加切分点 1 至 9。令 A 为前若干次交互及其紧随的位置更新，B 为剩余部分。零步直接返回。正步数 n 时生成 A (B A)^(n−1) B，展开即 (A B)^n。任意相邻两段之间不插入其他算术。每一段从完整调度重新计算伙伴计数，仅发出区间内的语句，所以在 B 中完成第四次交互的天体也会及时推进。该恒等式适用于任意正步数，CBMC 的机器检查范围见下文。

[冻结规则](rotation.md)沿用原 N1–N5，[逐组合记录](rotation.csv)列出两个生成源码的 SHA-256。原有 24 个 early 和 late 计时程序逐字节保持一致。使用上文的 gen 和 dir，以下命令可重建 108 对源码并验证 35 个状态分量的位模式。

```bash
set -e
for j in {0..11}; do
    for n in {1..9}; do
        for mode in check bench; do
            "$dir/gen" "$j" early "$mode" "$n" > "$dir/t${j}_$n.$mode.k"
            shasum -a 256 "$dir/t${j}_$n.$mode.k"
        done
        k build --offline --stdlib stdlib -O3 --standalone --lto --cpu=native -o "$dir/compare" "$dir/t${j}_$n.check.k"
        "$dir/compare"
    done
done
```

临时 CBMC 模型从每份 bench 的循环前、循环内和循环后读回 pair 和逐坐标更新语句。检查首段交互数等于切分点，循环体等于末段接首段。每个天体记录当前时间、已交互次数和下一位置分量。交互必须同一步且均无部分更新，双方按伙伴升序计数。第四次交互后依次推进 x、y、z，完成 z 后清零计数并进入下一步，检查与所有天体的时间差。退出时检查交互总数为 10n、所有时间为 n 且计数及分量归零。

CBMC 6.11.0 对 n 取 0 至 3，--unwind 6 --unwinding-assertions。每组合 27 项检查零失败，另用 dmoka bmc-run.sh 检查四种 n 的可达性，合计 432 个覆盖点全部可达。调度 0 切分 1 的三次独立变异分别删去末段、重复循环体、将首对改成 (0,2)，均检出。临时模型未入库，表中记录不能直接重跑 CBMC。模型只检查调度，浮点正确性另由 K 差分测试覆盖。[独立性能复测](../../bench/diagnostics/nbody-rotation.md)。
