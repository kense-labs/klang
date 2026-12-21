# Windows 粒子程序耗时分解

4090 主机直连，未改系统配置。所有计时保留完整进程耗时，仅用于诊断，不修正验收数据。

## 原始程序

[process.csv](process.csv) 使用上级目录同一批四个程序。通过 Windows 的 System.Diagnostics.Process 启动，关闭 UseShellExecute，重定向标准输出。Stopwatch 从启动前计至 Start 返回和 WaitForExit 返回，另取 TotalProcessorTime。三列单位均为微秒，CPU 计时粒度较粗。每轮按名单循环左移一位，共 12 轮，包含首轮。每次检查退出码和两行输出 1000000、19381529234。

48 次中有 15 次墙钟时间超过 1 秒，linear、pg20、axis32fat、ptgroup20fat 各有 0、2、12、1 次。这些长样本的子进程 CPU 时间最大只有 46.875 毫秒。与上级目录的整进程测量相比，linear 没有稳定复现两秒延迟。启动接口和输出方式也有变化。

## 带时间戳的 K 副本

父子进程均通过 Windows QueryPerformanceCounter 计时。ptimer.k 在独立工作目录运行，仅用于这两个程序，会使用 out.txt。两轮预热后轮换 30 轮。每行依次记录程序、轮次、位置、父进程开始与等待结束时间、子进程进入 main、初始化结束、模拟结束和输出校验值后的时间，单位为纳秒。最后一次时间戳之后仍有诊断输出、清理、退出及父进程等待开销。

以下命令在仓库根目录生成计时副本。按上级目录相同参数构建 Windows 版本，在独立目录运行 `ptimer.exe linear-time.exe pg20-time.exe > ptimes.csv`，外部限制总时长。回放使用 `k --jit --stdlib stdlib "$d/phases/replay.k" -- "$d/phases/ptimes.csv"`。

```sh
d=verification/particles-screen/horizontal
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
cp "$d/linear.k" "$d/../group20/pg20.k" "$d/phases/ptimer.k" "$tmp"
for f in linear pg20; do
  sed '/^import std;/a\
import os;
 /^fn main()/a\
    let t0 = clock_ns();
 /var base = 0;/i\
    let t1 = clock_ns();
 /var total = 0;/i\
    let t2 = clock_ns();
 /print(total);/a\
    print(t0, ",", t1, ",", t2, ",", clock_ns());
' "$tmp/$f.k" >"$tmp/$f-time.k"
done
```

## 结果

各列为独立中位数，单位毫秒。逐行核对时间戳顺序、轮换和样本数量。

|程序|进入 main 前|初始化|模拟|校验和输出|末次时间戳至等待结束|整进程|末段至少 1 秒|
|---|---:|---:|---:|---:|---:|---:|---:|
|linear|79.310|8.379|20.086|3.144|2022.586|2136.617|29/30|
|pg20|75.376|8.356|35.369|3.388|6.731|130.612|2/30|

全部 31 次长延迟均出现在末段。linear 的模拟中位数缩短约 43.2%，整进程时间仍明显落后。此测量无法区分末次诊断输出、清理、进程退出和父进程等待，也不能直接外推到未插桩的所有程序。

## 未插桩程序的输出和退出

[exit.csv](exit.csv) 单独重复原始四程序轮换。启动后立即用 StandardOutput.ReadLine 读取两行，再等待退出并确认无剩余输出。start_us、output_us、wait_us 为同一 Stopwatch 的累计时间，exit_us 来自 Process.ExitTime 转 UTC 减去启动计时前的 UtcNow。跨时钟比较存在毫秒级误差，不能用来判断几毫秒内的先后关系。

全部 48 次都在 89.839 毫秒内读完两行。linear、pg20、axis32fat、ptgroup20fat 各有 0、4、12、0 次总耗时超过一秒。16 次长样本从读完输出到系统记录退出至少相隔 2015.877 毫秒。所有样本的退出时间与等待完成时间相差不超过 5.943 毫秒。数据支持延迟集中在输出完成到进程退出之间，尚未确定具体原因。
