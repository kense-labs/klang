# 移除纯 K 编译器对浮点零比较循环的全局 `#pragma clang loop vectorize(disable)`

## 根因与纯 K 改动

原自举编译器 [cg_body.k](../../src/k/compiler/cg_body.k)（`cg_begin_loop_header`）与 [cg_values.k](../../src/k/compiler/cg_values.k)（`cg_float_zero_cmp`）沿用历史 C++ 编译器启发式：只要循环体（及任意外层嵌套循环）内出现浮点与字面量 `0.0` 的比较（`<`/`<=`/`>`/`>=`），即无条件输出 `#pragma clang loop vectorize(disable)`。该指令直接封死了 Apple Clang 21、Linux Clang 21 和 Windows Clang 22（AVX-512）对全部连续浮点 SoA 循环（包括粒子分块内核、clamp/ReLU/反弹等）的自动向量化，导致此前 `verification/particles-screen/matched` 中 `pa12/pa16/pa32` 在 Windows 4090 上退化至 277–312 ms、在 macOS/Linux 上退化至 131–231 ms。

本次仅修改纯 K 编译器源码（零 C 运行时、零 C/C++ 编译器源码、零 CI 改动）：
1. 从 `src/k/compiler/cg_body.k` 的 `cg_begin_loop_header` 移除 `#pragma clang loop vectorize(disable)` 发射，并从 `src/k/compiler/cg_values.k` 移除无用的 `cg_float_zero_cmp`。
2. 完成三平台自举重建与不动点核对，更新纯 K 自举产物 `bootstrap/k_selfhost.{c,h}`。
3. 新增 100% 安全纯 K 32 宽分块 SoA 粒子候选 [particles_vec.k](../../bench/klang/particles_vec.k)（保留完整 `ps` 布局、RNG 初始化、200 步更新、写回与校验和；采用 `abs(y[i])` 与单次存储 `let nv = if bounce { vi * (-0.5) } else { vi }; v[i] = nv;` 避免双分支条件存储阻断向量化）及同布局安全 Rust 对照 [rptabs32.rs](rptabs32.rs)。

## 自举不动点与全量回归验证

- **三平台自举逐字节一致**：macOS Stage-2 与 Stage-3 生成的 `k_selfhost.c` / `k_selfhost.h` 逐字节一致；Linux ARM64 与 Windows x64（4090）由各自新建 `k` 生成的 Stage-2 `k_selfhost.c` 与 macOS `bootstrap/k_selfhost.c` 逐字节一致（SHA-256 `63EE5A17B68C22290DF397D6738E41B4F3DA198F881E42A595FE41FF29828831`）。
- **零非预期影响审计**：对 `bench/klang/*.k` 全部 80 个独立可编译基准使用旧/新编译器分别发射 C 代码，`78/80` 个程序逐字节完全一致，仅 `particles.k` 与 `particles_scalar.k` 发生变化；在原始 AoS 基准上无回退（Windows 4090 100 万粒子 `particles.k` 426.2 → 420.9 ms，`particles_scalar.k` 213.7 → 214.6 ms；macOS 20 万粒子 `particles_scalar.k` 26.16 → 25.32 ms）。
- **全量测试通过**：macOS 上 7/7 CTest 全部通过（`lsp_call_hierarchy`、`core_unit_test`、`selfhost_k_test`、`compiler_core_cov_test`、`cli_commands_test`、`scripts_test`、`runtime_unit_test`），`python3 test/run_tests.py` 全量回归通过（含 1834 项解析/类型检查、884 项 `-O0`/`-O2` 生成 C 运行、232 项 `K_DEBUG`、1074 项 TinyCC JIT、70 项 BCE 标注、2102 项类型拒收测试等，`all tests passed`）。

## 100 万粒子三平台复测（Clang 21 / 22）

使用[轮换计时驱动](../particles-screen/compare.k)（每平台 6 个程序、预热 6 轮、正式轮换 30 轮，每平台 180 条、合计 540 条正式计时；`N = 1000000`、`STEPS = 200`，每次核对完整输出 `1000000` / `19381529234`，**0 条 ≥ 1 s 样本**）。三平台构建前均核对 [inputs.sha256](inputs.sha256) 全部 5 项源码摘要一致。同一份 `particles_vec.k` 分别用旧编译器（`kold_pvec`）与新编译器（`knew_pvec`）构建，与原矩阵最快 Rust（`particles_scalar.rs`）及同布局 32 宽 Rust（`rptabs32.rs`）的 Fat/Thin LTO 同场轮换。macOS 与 Linux Clang 21 在同一 M6 宿主机先后执行（Linux Clang 21 临时包不含 `LLVMgold.so`，单文件编译使用 `-O3 --cpu=native`）；Windows x64 通过 SSH 4090 实机执行（Clang 22 + LLD + LTO，保留全部原始样本并将行尾转为 LF）。

下表为毫秒中位数与 2000 次按轮配对重采样 95% 区间（随机种子 `3419`，与 [paired_screen.k](../paired_screen.k) 一致）：

|平台|knew_pvec|kold_pvec|编译器加速 `kold/knew`|原最快 Rust (`particles_scalar`)|vs 原 Rust（95% 区间）|同布局最快 Rust (`rptabs32`)|vs 全部 Rust（95% 区间）|
|---|---:|---:|---:|---|---:|---|---:|
|macOS Clang 21|30.556|131.137|**4.292×** (4.166–4.360)|fat 118.008|**3.862×** (3.758–4.027)|fat 29.665|0.971× (0.955–1.005)|
|Linux Clang 21|34.259|146.129|**4.265×** (4.206–4.474)|thin 124.426|**3.632×** (3.581–3.667)|thin 31.748|0.927× (0.911–0.941)|
|Windows 4090 Clang 22|125.268|206.487|**1.648×** (1.635–1.694)|fat 474.552|**3.788×** (3.686–3.896)|thin 125.142|0.999× (0.970–1.023)|

- **纯编译器提速**：同一份 `particles_vec.k` 仅因移除 `#pragma clang loop vectorize(disable)`，在 macOS、Linux Clang 21、Windows 4090 上分别提速 **4.292×、4.265×、1.648×**（Windows 4090 上直接将此前 `0.606×` 落后同布局 Rust 翻盘至 `0.999×`，且快于 `fat_rptabs32.exe` 的 126.569 ms）。
- **相对原矩阵最快 Rust**：三平台 `Rust/K` 为 `3.862 / 3.632 / 3.788`，跨度仅 **6.33%**（≤ 10%），全部 95% 区间下界 ≥ 3.581。
- **诚实说明与剩余差距**：相对同布局 32 宽 Rust `rptabs32`，三平台比值为 `0.971 / 0.927 / 0.999`（跨度 7.80%），仍有 0.1–2.5 ms 差距（源自 `particles_vec.k` 块载入/写回循环中剩余 9 处 `K_IDX` 与校验和 3 处 `K_F2I`）；另外 Linux 默认 GCC 15 不受 `#pragma clang` 影响且不会自动 if-convert `if bounce` 浮点分支（`pab32` 约 132 ms）。因此本轮先归档编译器修复与独立 6 程序验证，暂不替换完整矩阵名单。

## 形式化验证与重放

[float_zero_vec.smt2](float_zero_vec.smt2) 在精确 IEEE-754 binary32 理论（`QF_FPBV`，`RNE` 舍入模式，匹配 K 生成的 `#pragma clang fp contract(off)`）下证明：
1. `cg_begin_loop_header` 在所有 `(has_forhead, has_flt_zero_cmp, ind0)` 下均发射 0 条 `vectorize(disable)` 指令，同时保持循环头与缩进更新不变。
2. 对全部 $2^{32}$ 个 IEEE-754 binary32 值 `x`（含 `+0.0`、`-0.0`、次正规数、`±Inf`、`NaN`），`x < +0.0` 与 `x < -0.0` 严格等价且 `-0.0 < +0.0` 为假。
3. 对全部满足不变式 `inv_y(y0)`（有限、非负且非 `-0.0`）与有限 `v0`（单步无溢出）的 binary32 状态，向量化无分支反弹公式（`fabs(y1)` + `v1 * -0.5`）与原版 `particles_scalar.k`（`if y1 < 0.0 { y1 = 0.0 - y1; v1 = 0.0 - v1 * 0.5; }`）**逐位完全一致**（区分 `+0.0` 与 `-0.0`），并归纳保持 `inv_y(y')` 对任意步数成立（补齐了此前 `verification/particles-screen/matched/README.md` 遗留的 `-0.0` 形式化证明缺口）。

本轮规则记录在 [rules.md](rules.md)（未经人工冻结批准，按探索性候选规则归档）。

```sh
d=verification/clang-float-vec
z3 "$d/float_zero_vec.smt2"
for os in macos linux-clang windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

- `z3 "$d/float_zero_vec.smt2"` 输出 `unsat`、`unsat`、`unsat`、`sat`、`sat`、`sat`（覆盖检查依次覆盖：带浮点零比较的自定义循环头、`-0.0` 不反弹而最小负次正规数 `#x80000001` 反弹、合法不变式下的真实反弹步）。
- 负向植入变异（5 项全部被对应主检查以 `sat` 捕获）：恢复 `pragma_count` 为 `ite fzc #b01 #b00`（Check 1 `sat`）、将 Check 2 中一侧 `fp.lt` 改为 `fp.leq`（Check 2 `sat`）、将反弹系数改为 `-0.25f` `#xbe800000`（Check 3 `sat`）、将 `simd_v` 条件改为 `fp.leq`（Check 3 `sat`）、去掉 `fp.abs`（Check 3 `sat`）。
- 三平台逐位状态差分测试：在 macOS、Linux GCC 15、Linux Clang 21、Windows 4090 上对 `N = 0..65` 及 `N = 1000003` 逐粒子逐位核对全部 6 个 `f32` 分量，与原标量参考 100% 一致。
- `check.k` 的 JIT 与原生编译输出在三平台逐字节一致；删行、错槽、零耗时、篡改程序名共 12 项负向 CSV 篡改在三平台全部被拒绝。
