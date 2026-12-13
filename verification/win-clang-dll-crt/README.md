# Windows MSVC-ABI Clang 动态 UCRT（`-fms-runtime-lib=dll`）纯 K 编译器优化与形式化验证

## 改动（100% 纯 K）

- [src/k/build_driver.k](../../src/k/build_driver.k)：新增 `bd_banner_is_win_msvc` 并在 `bd_flags_mask` 中为已确认的 Windows MSVC-ABI Clang（`name == "clang"`、`style == "cc"`、`sh_tc_driver_kind_from_banner == "clang"`，且 `Target: ` 行以 `-windows-msvc` 结尾）设置标志位 `bit 9 (512)`。
- [src/k/build_flags.k](../../src/k/build_flags.k)：在 `sh_build_cflags` 中对非调试、非覆盖率、非 WASI 且设置了 `bit 9 (512)` 的发布构建（`-O2` / `-O3`）统一传入 `-fms-runtime-lib=dll`，使 Windows Clang 生成的 `.o`（含 `k_runtime.o`）与可执行文件一致链接动态 UCRT，与 `rustc` 及 CMake `/MD` 对齐，避免默认静态 `libcmt.lib` 带来的启动与初始化额外开销。

## 形式化验证与正确性门禁

- **Z3 SMT2 证明（[select.smt2](select.smt2)）**：
  - 主模型输出 **`3 unsat + 3 sat`**（精确触发等价、对 MSVC/GCC/MinGW/WASI/debug/coverage 零误触发、且与 GCC 标志位 `bit 8 (256)` 严格互斥；3 个覆盖用例全部 `sat`）。
  - **4/4 定点变异捕获**：删去 `!wasi`、删去 `!debug`、删去 `Target: ...-windows-msvc`、删去 `name == "clang"` 均被主属性捕获（`prop1=sat`, `prop2=sat`）。
- **三平台穷举检查（[check.k](check.k)）**：
  - 覆盖 10 种工具链画像（含 Windows x64/ARM64 MSVC Clang、MinGW GNU Clang、Apple Clang、Linux Clang、GCC、伪造 `InstalledDir` 含 `-windows-msvc` 的 Linux Clang、MSVC `cl.exe`、`cc`）× 4 优化等级 × 256 标志位 = **10,240 组用例**，并验证 `sh_build_compile_argv` 与 `sh_build_link_argv` 严格一致（杜绝 `FAILIFMISMATCH: RuntimeLibrary`）。
  - macOS ARM64、Linux ARM64、Windows 4090 三平台 JIT 与原生 `-O3` 全部输出 `10240`；既有 `gcc-trapping-math`（`8192`）、`gcc-alias`（`6144`）、`windows-lto`（`4608`）未作任何修改在三平台全部通过。
- **三平台自举逐字节一致**：
  - `bootstrap/k_selfhost.c` SHA-256：`4cd378506d696afa925fc8b910a476c6481731de2d4c1f204a245e709f8debac`
  - `bootstrap/k_selfhost.h` SHA-256：`bbe2f4b9263a8ead59e2fb52f62c07ef9d162f6318783496adcbb356cb8f462c`
- **全量测试与 Windows 实机校验**：
  - macOS CTest **7/7 通过**（含 `-DK_BUILD_LSP_TESTS=ON`）；全量 `test/run_tests.py` 全部通过（**6,563 项测试**）。
  - Windows 4090 `--dry-run` 确认 `-O3`/`-O2` 发射 `-fms-runtime-lib=dll`、`--debug` 不发射；`llvm-readobj --coff-imports` 确认动态 UCRT 导入；standalone `-O3`、缓存 `k_runtime.o` `-O2`、`--debug` 全部编译通过且输出一致。

## Windows 4090 实测收益（纯 K `compare.k` 轮换，零样本删减）

| 负载 | 静态 CRT（旧） | 动态 UCRT（新 `-fms-runtime-lib=dll`） | 对同算法安全 Rust | 对原 Rust |
|---|---:|---:|---:|---:|
| `push_block.exe`（35 轮，245 条） | 145.81 ms | **117.45 ms**（**-28.4 ms**） | **1.031×** vs 全部 6 Rust（0.993–1.065） | **1.096×**（1.064–1.122，严格 > 1） |
| `particles_vec.exe`（30 轮，180 条） | 130.22 ms | **103.45 ms**（**-26.8 ms**） | **1.023×** vs `rptabs32` | **4.366×** vs `particles_scalar.rs` |
| `graph_msbfs.exe`（30 轮，180 条） | 146.74 ms | **117.34 ms**（**-29.4 ms**） | **1.081×** vs `rmsbfs`（1.049–1.102，严格 > 1） | **1.947×** vs `graph_csr.rs` |

## 复现命令

```sh
z3 verification/win-clang-dll-crt/select.smt2
k --jit --stdlib stdlib verification/win-clang-dll-crt/check.k
```
