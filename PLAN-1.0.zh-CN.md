# Klang 1.0 验收计划（提案）

以开发者能从发行包安装、构建、调试、部署、升级并重现故障为终点。对照 [路线图](docs/zh/roadmap.md)、[测试说明](docs/testing.md) 和 [性能矩阵](bench/MODULE_PERF.md)。以下新增标准均为建议，冻结范围时确认。当前本地验证只能用于定位缺口。

## 完成规则

每项记录负责人、候选 Git SHA、发行包 SHA-256（如适用）、环境、命令、原始日志、预期及实测结果。状态为未验证、失败、通过或范围外。冻结后变更范围须记录理由和对用户的影响。失败、超时、缺报告、未经说明的跳过均不能计为通过。发布时所有必选行须在同一候选提交上通过，安装和升级测试使用将要分发的原物。修改代码后重新生成候选证据。

## G0 范围和可复现基线（先做）

- [ ] 列出平台 × 后端 × 语言特性支持表。建议默认 C 后端为稳定路径，Windows x64、Linux x64/arm64、macOS x64/arm64 对齐发行矩阵。JIT、WASI 按明示子集验收，直接 ARM64 后端暂标实验。为每项不支持能力指定诊断或文档及对应测试。
- [ ] 逐项审查未跟踪文件，优先核实 cmake/selfhost/、packages/gfx/cmake/、test/dap_mock_launcher.c 和新回归夹具。分开审查功能移除、编译器和运行时、性能、文档改动。每次编译器变更与对应引导种子一起交付。
- [ ] 从候选提交建立全新检出，空 K_HOME 执行下列命令。差异先定位，禁止直接覆盖种子以消除差异。
- [ ] 在 Linux 和 macOS 分别按固定输入独立构建两份 core 归档，同平台摘要相同。记录 SDK、编译器、依赖锁、下载与安装字节数。

以下为 macOS 或 Linux 上的本地验证。先进入已包含全部预期改动的干净候选检出。全内置库需要对应平台的原生依赖，参见 CI。

```sh
set -eu
test -z "$(git status --porcelain)"
git rev-parse HEAD
out=$(mktemp -d)
echo "$out"
export K_HOME="$out/home"
mkdir -p "$K_HOME" "$out/stage2"
b="$out/build"
cmake -S . -B "$b" -G Ninja -DCMAKE_BUILD_TYPE=Debug \
  -DK_BUILD_LSP_TESTS=ON -DK_ENABLE_CORDIS=ON -DK_BUILD_CORDIS_TESTS=ON
cmake --build "$b" --parallel 4
ctest --test-dir "$b" --output-on-failure
"$b/k" -o "$out/stage2/k_selfhost.c" --standalone \
  --header "$out/stage2/k_selfhost.h" --stdlib stdlib -O2 src/k/selfhost.k
for ext in c h; do
  cmp "bootstrap/k_selfhost.$ext" "$b/generated/stage1/k_selfhost.$ext"
  cmp "bootstrap/k_selfhost.$ext" "$out/stage2/k_selfhost.$ext"
done
python3 docs/site/build.py --out "$out/site" --check
cmake -S . -B "$out/all" -G Ninja -DCMAKE_BUILD_TYPE=Debug \
  -DK_BUILTIN_LIBS=all -DK_BUILD_LSP_TESTS=ON
cmake --build "$out/all" --parallel 4
python3 test/run_tests.py --exe "$out/all/k" --profile baseline --cc native --require-clang
python3 scripts/reproduce_core.py --profile core --out "$out/repro" --jobs 2
```

## G1 语言与资源正确性（依赖 G0）

- [ ] 对闭包捕获、跨 await 借用、数组增长、C 回调、句柄释放逐项补合法运行和非法拒绝样例。对比 O0/O2、JIT、WASI 支持交集的输出、退出状态或错误类别。非法输入验证诊断位置。跳过项逐一映射支持表。
- [ ] 在 test/async_io.py、test/channel_async.py、test/c_callbacks.py 及运行时夹具覆盖成功、错误、取消、并发关闭、分配失败、描述符复用。断言每个资源只释放一次、取消排空后无回调、无遗留任务。记录随机种子和超时。
- [ ] 三桌面平台 baseline、Linux ASan/UBSan、WASI 执行、Cordis 集成全部通过。五大发行目标均运行安装后冒烟测试。独立检查覆盖率工作流的每子系统 ≥99% 和豁免 <0.5%，检查缺失源码映射。不能用覆盖率采集替代测试退出码。

## G2 服务与应用（G0 后建夹具，G1 后签收）

- [ ] 用独立 K 项目从安装目录完成包锁定、离线重建、改依赖失效、并行构建与缓存清理。验证锁未变时使用原依赖，失效后不复用旧输出。录制 LSP 跳转、重命名和 DAP 断点、变量读取回归。
- [ ] 用有界 TCP 服务在 1、16、128 路下分别测试快读、慢读、队列满、断开、取消。持有旧连接切换 A 到 B，旧连接在 A 排空，新连接进入 B。注入无效 ABI 和激活失败，验证活动图不变。
- [ ] 建议先跑 30 分钟压力，再跑 24 小时浸泡。启动前锁定队列容量、取消时限、RSS 和 p99 预算。记录线程、描述符、队列高水位、RSS、错误和延迟。要求无崩溃、死锁、丢失已确认消息或超预算，排空后活动资源回到基线。

## G3 成本与性能（G0 后采基线，G1 后接受优化）

- [ ] 固定硬件、输入、版本、输出校验和留出集，先测候选再选热点。分别报告冷启动、冷构建、热构建、运行、峰值内存和安装体积。按 bench/MODULE_PERF.md 第 0 至 4 项逐项填入实际结果。
- [ ] 先分析跨线程容量 1/64/257 的阻塞、唤醒及复制成本，再测默认 await。每次只改一个因素，同时跑留出容量、取消和慢消费者。默认路径容量 64、25 万条要求 ≤100 ms 且 ≤同轮 Tokio 的 1.2 倍。显式快路径单列。
- [ ] 单列路线图 1.10 倍目标。按冻结套件双顺序复测并报告置信区间，未达到不宣称达标。建议在 G0 决定其是否阻断发布，保留独立目标状态。

## G4 兼容性与发布（依赖 G1、G2、G3）

- [ ] 冻结语言规范、标准库公开接口、诊断格式、包锁与 Cordis ABI。用上一支持版本的项目和锁文件验证升级及回滚。为移除的 Python、TypeScript 和推理网关能力提供迁移说明和明确错误。
- [ ] 在 .github/workflows/release.yml 的发布前增加同 SHA 的 CI、覆盖率、可复现性和安装验证汇总。缺失、失败、取消、错 SHA、错包摘要均阻断。模拟一次失败并确认不会发布。
- [ ] 在无源码目录的五个平台运行发行包，完成安装、编译运行示例、锁定依赖、离线重建、升级和回滚。发布支持表、已知限制、摘要和验证报告。无未解决的错误代码生成、内存安全、数据损坏、死锁和安装阻断缺陷。

## 验收记录模板

| 条目 | 负责人 | SHA / 包摘要 | 平台与工具链 | 门槛 | 实测 | 日志 | 状态 |
|---|---|---|---|---|---|---|---|
| G0 自举 | 待分配 | 待填 | 待填 | C 和头文件三阶段一致 | 待填 | 待填 | 未验证 |
