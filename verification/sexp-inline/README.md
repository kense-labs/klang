# 纯 K 叶子内联解析与尾递归遍历 S 表达式候选

[纯 K 候选](../../bench/klang/sexp_inline.k)（零 `ffi`、零 `unsafe`）在 [sexp_roots.k](../../bench/klang/sexp_roots.k) 基础上保持完全相同的 `Sexp` 变长枚举布局（内联 `u8[varint]` 符号、64 位 `v: i64`、4 字节自相对偏移链接）、`return from` 未闭合错误路径和逐根四轮遍历语义，并做三项结构性优化：

1. **列表内联叶子解析（`parse_list` + `scan_num` / `scan_sym`）**：仅遇到 `'('` 时递归调用 `parse_list`，将占节点总数约 75% 的数字与符号叶子直接在列表循环内解析并压入 `pool`，消除 570 万次递归调用、`pool` 指针回写及错误标记检查。
2. **只读切片与无符号游标**：`parse_all` 固定文本只读切片 `s = text[..]` 并传递局部 `u64` 游标，消除每次 `pool.push` 后对全局 `pos` / `text` 的重载；以无符号减法 `(ch - '0') <= 9` 与单分支守卫 `b <= ')'` 简化扫描循环。
3. **尾递归兄弟链遍历（`walk_chain` / `siblings` 累加器）**：通过 `acc` 累加器消除兄弟链非尾递归栈帧，并对 `n.name.len > 0` 保护消除 `n.name[0]` 的边界检查。

配套实现同算法安全 Rust 对照 [rsexp_inline.rs](rsexp_inline.rs)（对 `sexp_arena_roots.rs` 应用相同的 `parse_list` 叶子内联、`scan_num`/`scan_sym` 和迭代兄弟链遍历）。

## 10 万根三平台复测（全部通过 ≤ 10% 一致性门槛）

使用[轮换计时驱动](../particles-screen/compare.k)（每平台 6 个程序、预热 6 轮、正式轮换 30 轮，每平台 180 条、合计 540 条正式计时；`N = 100000`、`DEPTH = 4`、`PASSES = 4`，每次核对完整输出 `47939902` / `7609503` / `100000` / `0` / `547350405826`）。三平台构建前核对 [inputs.sha256](inputs.sha256) 全部 4 项源文件摘要一致。K 使用 `-O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull`，Rust 使用 `-C opt-level=3 -C target-cpu=native -C codegen-units=1 -C panic=abort`（Fat 与 Thin LTO）。macOS 与 Linux ARM64 在同一主机先后运行；Windows x64 通过 SSH 直连 4090 运行（0 条 ≥ 1 s 样本，行尾转为 LF）。

下表为毫秒中位数。按轮配对重采样 2000 次分别计算相对**原矩阵最快 Rust**（`sexp_arena_roots`）及**含同算法 `rsexp_inline` 在内的全部 4 个 Rust 对照**的 `Rust/K` 比值与 95% 区间。

|平台|sexp_inline|K_sexp_roots|原最快 Rust|vs 原 Rust（95% 区间）|同算法最快 Rust|vs 全部 Rust（95% 区间）|
|---|---:|---:|---|---:|---|---:|
|macOS|195.079|221.694|thin_arena_roots 226.944|1.163（1.157–1.171）|thin_rsexp_inline 217.744|1.116（1.110–1.122）|
|Linux|201.822|221.597|thin_arena_roots 245.786|1.218（1.213–1.225）|fat_rsexp_inline 237.411|1.176（1.170–1.183）|
|Windows 4090|465.520|501.858|fat_arena_roots 563.082|1.210（1.182–1.226）|fat_rsexp_inline 551.863|1.185（1.159–1.207）|

- 相对 `K_sexp_roots`，`sexp_inline` 在 macOS、Linux、Windows 上分别提速 **12.0%、8.9%、7.2%**。
- 相对原矩阵最快 Rust，三平台 `Rust/K` 为 `1.163 / 1.218 / 1.210`，跨度 **4.68%**（≤ 10%）；相对含同算法 `rsexp_inline` 在内的全部 Rust，三平台 `Rust/K` 为 `1.116 / 1.176 / 1.185`，跨度 **6.21%**（≤ 10%）。三平台全部 95% 区间下界均 ≥ 1.110，彻底消除原矩阵 macOS 区间跨 1 问题。本次为独立 6 程序复测，待统一合入完整矩阵名单。

## 形式化验证与重放

[sexp_inline.smt2](sexp_inline.smt2) 在 `QF_BV` 位向量模型下，对全部 256 个字节及全部 64 位整数证明：无符号字节减法数字判定与 `'0'..'9'` 区间完全等价、快速分隔符守卫 `b <= ')'` 与 `{' ', '(', ')'}` 完全等价，以及尾递归兄弟链单步更新在全部 4 种节点分支上满足 `tail-step(t, val, p, acc0) = acc0 + node-val(t, val, p)`（结合 64 位模加结合律归纳覆盖任意链表长度）。本轮规则尚未获人工冻结确认，按探索性候选规则记录。

```sh
d=verification/sexp-inline
z3 "$d/sexp_inline.smt2"
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

- `z3 "$d/sexp_inline.smt2"` 输出 `unsat`、`unsat`、`unsat`、`sat`、`sat`、`sat`（后三项为覆盖检查：`/` 边界下溢拒绝与 `'9'` 接受、非分隔符 `'!'` 不误停与 `')'` 停止、非零累加器下的 `List` 步进）。
- 负向变异：将数字上限 `#x09` 改为 `#x0a`、将分隔符守卫 `bvule` 改为严格 `bvult`、在 `List` 分支漏加 1、在 `List` 嵌套子调用重复累加 `acc`，4 种变异在对应主检查中均返回 `sat`（全部捕获）。
- 差分测试：与 `bench/klang/sexp_roots.k` 对照 `N = 0, 1, 2, 7, 16, 64, 500, 5000, 100000`（`DEPTH = 0..5`）及 6 组手工边界输入（空串、纯空格、64 位大整数 `999999999999`、含 `! * - _ / :` 与空表的复杂嵌套、两组未闭合括号触发 `return from` 错误路径）共 17 组用例，输出全部逐字节一致。
- `check.k` 的 JIT 与原生编译输出在三平台逐字节一致；删行、改错槽位、零耗时和替换程序名共 12 项负向篡改在三平台均被拒绝。
