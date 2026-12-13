# 单提交三平台 16 项端到端验证规则（探索性草案）

> 本规则文件尚未获人工冻结确认，按探索性候选规则归档，核心门槛严格继承 [platforms/rules.md](../rules.md)，未作任何放宽。

1. **同一提交单编译器构建**：三平台（macOS ARM64、Linux ARM64 默认 GCC 15.2、Windows 4090 x64 Clang 22）全部使用同一份自举逐字节一致的纯 K 编译器（`bootstrap/k_selfhost.c` SHA-256 `4cd378506d696afa925fc8b910a476c6481731de2d4c1f204a245e709f8debac`）以及 [run_e2e.k](run_e2e.k) 一次端到端构建与计时（Linux 容器使用容器本地 `/tmp` 作为工作目录，避免宿主机 virtiofs 共享挂载在 `execve` 与 stdout 重定向中引入跨 VM 文件系统 RPC 畸变）。
2. **输入与输出完整性**：全部 16 项负载沿用 [bench/diagnostics/linux_medium.k](../../../bench/diagnostics/linux_medium.k) 的标准 `BENCH_N` 规模与期望标准输出 SHA-256；三平台 [macos/inputs.sha256](macos/inputs.sha256)、[linux/inputs.sha256](linux/inputs.sha256)、[windows/inputs.sha256](windows/inputs.sha256) 全部 43 个源码文件逐字节一致；每次运行均校验完整标准输出 SHA-256。
3. **编译参数对等**：K 统一使用 `--offline --standalone --stdlib stdlib -O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull`；Rust 统一使用 `-C opt-level=3 -C target-cpu=native -C codegen-units=1 -C panic=abort` 并同时测 Fat LTO 与 Thin LTO，取较快者作对照。
4. **原始样本零删改与 fail-closed 判定**：每负载至少 30 轮完整轮换（`rounds = ceil(30 / n) * n`），保留全部原始墙钟纳秒样本，不删异常值、不扣减任何固定延迟；[check.k](check.k) 以固定种子 `3419` 执行 2,000 次配对重采样，逐项对照 `Rust/K >= 1.0`、`lower95 > 1.0` 及跨度 `max/min - 1 <= 10%`，任一项未全过即返回退出码 `1`。
