# 快速上手与 K 语言核心特性

本指南面向希望快速安装 K 编译器，并在 10 分钟内掌握 K 语言与 C++、Rust、Go 关键差异的开发者。如果你以前没有写过代码、希望从零一步步轻松学会 K 语言，请直接阅读 [K 语言零基础入门教程](tutorial.md)；如需查阅全部语法细节，可随时翻阅 [语言参考手册（Reference）](reference.md) 与 [形式化语言规范（Specification）](k_spec.md)。

---

## 1. 一键安装工具链

### macOS / Linux

```bash
curl -fsSL https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.sh | bash
```

### Windows (PowerShell)

```powershell
irm https://raw.githubusercontent.com/kense-labs/klang/main/scripts/install.ps1 | iex
```

验证安装：

```bash
k --version
```

---

## 2. 运行、编译与发布命令

命令行工具 `k` 将即时运行、优化编译、格式化、包管理与语言服务器整合在统一入口中：

| 命令 | 用途 |
|---|---|
| `k new myapp` | 初始化带 `k.kcl` 项目清单的新工程 |
| `k hello.k` / `k run hello.k` | 通过进程内 TinyCC JIT 即时运行程序 |
| `k build -O3 --lto --cpu=native app.k` | 开启最高级别优化、LTO 与本机指令集构建原生发布产物 |
| `k build --target wasm32-wasip1 app.k` | 编译为 WASI Preview 1 WebAssembly (`.wasm`) 模块 |
| `k check app.k` | 执行完整类型、生命周期、`checkfree`/`abortfree`/`total`/`nowrap` 与契约静态校验（不生成可执行文件） |
| `k claims app.k --json` | 审计逐函数安全声明、越界消除证明与可达 FFI 假设清单 |
| `k verify app.k` | 运行内置零外部依赖纯 K 数学形式化证明引擎（默认 `--solver builtin`，可选 `--solver z3`） |
| `k api src/` / `k ide outline app.k` | 导出确定性 `.ki` 契约摘要（`--check` 校验 API 漂移）或执行无状态无头 LSP 语义导航 |
| `k test -j auto --doc` / `k task <name>` | 并行运行单元测试、属性测试 `prop_*`、内联快照（`-u`）与文档测试，或运行 `k.kcl` 任务配方 |
| `k format --check .` | 按官方规范格式化或检查 `.k` 源码排版 |
| `k add <repo>` / `k lock` / `k vendor` | 管理 Git 依赖、锁定校验和并离线打包 |
| `k doctor` / `k update` | 诊断本机工具链健康状态或一键自升级 |

如需开箱即用的桌面 IDE（内置 `.k`/`.kcl` 语法高亮、补全诊断与 `k lsp`/`k dap`），推荐下载 **[KStudio](https://github.com/kense-labs/kstudio/releases/latest)**，其他编辑器见 [编辑器与 LSP 指南](editors.md)。

---

## 3. K 语言最核心的 6 项设计差异

### 3.1 数据栈（Data Stacks），而非垃圾回收或手写释放

在 K 中，固定大小标量与结构放在普通调用栈帧中；长度可增长或尺寸可变的数据（`String`、动态数组 `[T]`、变长 `enum`）存放在与词法作用域绑定的**地址稳定数据栈**中：

- 无需扫描全局堆的 GC 停顿；
- 无需像 Rust 那样在所有接口签名上手写生命周期参数 `'a`；
- 在数组增长时（依托分段数据栈），已有元素的引用依然保持地址稳定（详情见[图解数据栈](diagrams.md)）。

### 3.2 数组家族与显式存储控制

K 把容器按照所有权与可变性清晰划分为多个轻量形态：

- `T[>..]`：可增长、独占拥有的动态数组（存放在当前作用域数据栈）；
- `T[:]`：不拥有存储的连续借用切片视图；
- `T[N]`：固定长度数组（可放在栈帧或结构体字段中内联存储）；
- 通过 `return ... from` 直接把结果构建在调用方目标槽位上，避免构建期大对象多次搬运；
- 通过 `defer`、`errdefer` 与类 C# 的 `using`（`using let x = open();` / `using (let x = open()) { ... }`）配合 `own Handle`，在零隐式析构器的前提下实现确定性与错误回滚资源释放；
- 支持隐式枚举前导点 `.Variant`、结构体更新 `..base` 与解构 `let { a, b } = cfg`、可选链 `?.` / 空合并 `??` 与具名函数实参，让日常表达保持紧凑清晰。

### 3.3 类型化索引与 `checkfree` 编译期无越界检查

性能敏感的内循环（如图遍历、图像卷积、字节解析）不应反复在运行期检查下标越界。K 允许你把索引约束提升到类型系统：

- `u32 in graph.dist` / `u32 upto table.len` 将合法范围写进变量类型中，在数据入口一次性验证；
- 为热路径函数标上 `checkfree fn`，编译器的边界检查消除器（BCE）会验证函数体内**所有数组下标都已在编译期证明安全**；哪怕漏掉一处证明，编译也会直接拒绝通过。

### 3.4 按载荷布局的变长 `enum`

传统语言中的 Tagged Union 往往不得不按最大变体对齐，导致大量小节点或内联字符串浪费数倍内存。K 的可变模式 `enum` 允许每个实例只占用自己载荷所需的紧凑空间——这也是 [基准报告](bench/summary.md) 中 `records` 与 `interp` 内存大幅低于 Rust 的关键原因。

### 3.5 结构化 `async`、无 `main` 脚本与零共享工作线程

- `async fn` / `await`：编译为显式状态机任务帧，并在词法任务作用域结束时确保全部子任务取消与排空（原生与 WASI 均可用）；支持 `async fn main()`、独立 `async [-> T] { ... }` 任务块以及无 `main` 直接执行的顶级语句与顶级 `await`；
- **原生工作线程**：每个线程拥有彼此隔离的私有数据栈，仅允许通过**类型化通道**转移所有权值，语言层彻底消除跨线程数据竞争。

### 3.6 零依赖原生数学形式化证明与无竞态 `par for`

- **逐级安全限定符**：在 `checkfree` 之上原生提供 `abortfree`（无中止）、`total`（必终止）与 `nowrap`（无整数溢出），并支持文件级 `default abortfree;` / `default nowrap;` 与显式 `may_abort` 豁免；
- **内置纯 K 定理证明器（`k verify`）**：零外部软件依赖即可静态证明 `requires`/`ensures`、嵌套 `struct invariant`、循环 `invariant`/`decreases`（含早退 `return`/`break`/`continue` 与零可信基 Houdini）、良基归纳 `recursive fn`、可空 `T&?` 空安全、多返回值与 `as!`、子切片、带负载 `enum`、`spec fn`/`forall`/`old`/`distinct` 与零运行时开销的 `ghost` 证明块，并支持 `--freeze`、`--sarif`、`--proof-cert`、`--verify-cert`、`--emit-smt2` 与 `--dir`；
- **静态证明无竞态 `par for`**：编译器静态验证单射仿射写入与切片无别名，直接生成 OpenMP / Clang / GCC 并行向量化指令。详见 [原生数学形式化验证指南](formal_verification.md)。

---

## 下一步阅读

- 阅读 [原生数学形式化验证指南（`k verify`）](formal_verification.md)（零依赖数学证明、契约与无竞态并行）
- 查阅 [K 语言生产实战手册（Cookbook）](cookbook.md)（全部示例自动编译执行验证）
- 浏览 [210 个纯 K 标准库模块指南](stdlib.md) 与 [18 张中文 Kense OS 架构图解](diagrams.md)
- 查看 [35 个精选实战示例](samples.md)
- 阅读 [零基础入门教程（Tutorial）](tutorial.md) 与 [性能基准报告](bench/summary.md)
