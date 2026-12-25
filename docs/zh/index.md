# K 编程语言文档中心

K 是一门兼顾内存安全与极致系统性能的编程语言：无需堆分配器、垃圾回收器或繁琐的生命周期标注（参见[中文主页](../../README.zh-CN.md)）。本站点全部核心手册、编译器文档、基准报告与设计笔记均已提供完整简体中文版本。

## 语言学习（建议阅读顺序）

| 文档 | 内容说明 | 适合场景 |
|---|---|---|
| [中文项目主页](../../README.zh-CN.md) | 语言设计理念、系统架构全览与快速起步。 | 初次了解 K 语言、安装编译器并运行首个程序。 |
| [零基础交互式教程（Tutorial）](tutorial.md) | 面向编程新手的 16 章交互式课程：从计算机地基到 K 语言核心机制，配可操作图解、77 词大白话名词翻译器与内置可运行终端。 | 零基础或初次系统学习 K 语言。 |
| [快速上手与核心要点](quickstart.md) | 10 分钟速览：安装、常用命令、KStudio IDE 与 K 相比 C++/Rust/Go 的 5 大核心差异。 | 已有其他语言经验，希望快速建立整体心智模型。 |
| [生产实战手册（Cookbook）](cookbook.md) | 全部通过编译执行验证的纯 K 生产配方：HTTP/TLS 1.3 服务、异步 `task_scope` 与 OTLP 追踪、熔断/缓存/围栏租约、SQL 连接池、PKCS#8/CSR PKI、函数式管道与 CLI。 | 用纯 K 标准库落地真实后端、CLI 与安全系统。 |
| [惯用 K 最佳实践（Effective K）](effective_k.md) | 系统总结调用方缓冲区、`slot_pool`、UFCS 粘性错误链式构建器、错误处理选型矩阵、`checkfree`/`abortfree`/`total`/`nowrap` 安全证明、结构化并发与默认安全防护规范。 | 希望按业界最佳实践编写地道、高性能、内存安全的 K 代码。 |
| [原生数学形式化验证（`k verify`）](formal_verification.md) | 零外部依赖纯 K 数学定理证明器完整指南：覆盖 `checkfree`/`abortfree`/`total`/`nowrap`、`requires`/`ensures`/`invariant`/`decreases`、嵌套 `struct invariant`、良基归纳 `recursive fn`、零可信基 Houdini、可空 `T&?`、多返回值与 `as!`、子切片、带负载 `enum` ADT、有界浮点 `Real`（`--solver z3`）、`spec fn`/`forall`/`old`/`distinct`/`ghost`、无竞态 `par for`、`--freeze`、`--sarif`、`--proof-cert`、`--dir` 与 C11 `--emit-bmc`。 | 希望在编译期零依赖完成无溢出、必终止、无竞态与功能正确性数学证明。 |
| [语言参考手册（Reference）](reference.md) | 逐主题全面覆盖语法、类型、存储与 FFI 规则（含 `using`、`errdefer`、`?.`/`??`、`.Variant`、`..base`、解构、具名实参、`async`/`await` 及无 `main` 脚本），每节均附可编译例程与规范索引。 | 掌握基础后系统查阅特性与写法。 |
| [形式化语言规范（Specification）](k_spec.md) | 编译器实现级精准规则：尺寸分类、构造/收缩规则、底层表示与编译模型。 | 排查复杂编译报错或实现编译器时精确查阅。 |

## 标准库、工具链与实战示例

* [标准库指南（Standard Library）](stdlib.md)：完整收录 **210 个零外部依赖纯 K 模块**（含 100 个经 `k verify --solver builtin` 形式化验证的核心模块 / 502 条契约，覆盖 `embed` 单文件内嵌资产、`verify.model` 纯 K BFS 有限状态模型检测器、HTTP/1.1/H2/TLS 1.3（含 HRR 与 OCSP Stapling）/健康探针/幂等/防重放 Webhook/gRPC/SOCKS5/STOMP/CIDR/RESP/Redis Cluster 与 Sentinel/PGWire/PostgreSQL `COPY`/MySQL/连接池/MQTT/AMQP/Kafka、B-Tree 页/Cuckoo/WAL/LSM/键值存储、Raft/GCRA/CRDT/退避重试、FFT/几何/插值/卡尔曼、OAuth2 PKCE/RBAC/零泄漏密文/ABAC/SLSA 签名证明、现代密码学与 PKI/OCSP、纯 K 模糊测试器/审计链/SLO/CycloneDX SBOM/OTLP 追踪/看门狗、SQL/缓存/容错/租约/追踪/上下文、函数式组合子、编解码、集合与文本/CLI/测试（含 `ShrinkTape`、快照与密闭替身））及 4 个可选原生包（`gfx`/`audio`/`physics`/`ui`）。
* [命令行工具 `k`](command_line.md)：`k new`、`k run`、`k build`（含 `--embed`、`--target ape` 与 4 目标 `--backend=native`）、`k check`（含机器可应用 JSON `"fixes"`）、`k api`、`k ide`、`k claims`、`k verify`、`k query`、`k test`（`-j`、`--coverage`、`-u`/`--update` 内联快照、`--doc` 文档测试与 `prop_*` 属性缩减）、`k task`、`k format`、`k add`/`lock`/`vendor`/`publish`/`sbom`、`k symbolize`、`k doctor`、`k lsp` 与 `k dap` 详解。
* [包管理与多目标构建](packages.md)：Git 仓库或本地目录依赖、`.build` 原生 C 集成、多目标产物缓存与包发布规范。
* [编辑器、KStudio IDE 与 LSP 集成](editors.md) · [VS Code 扩展指南](vscode.md)
* [35 个精选实战示例](samples.md)：从语言导览、算法、JSON 解析器到 HTTP API、CLI 管道、异步 SQL/PKI 微服务与 GPU 小游戏。
* [C++ 与 Rust 开发者迁移指南](cpp_rust_guide.md)：常见系统编程模式在 K 中的对应写法。
* [图解内存字节布局（K, Byte by Byte）](byte_by_byte.html)：交互式逐字节动效图解，直观演示数据栈、数组族、内联记录、相对链接、变长枚举与性能基准。

## 架构图解与编译器内部实现

* [Kense OS 架构与原理图解中心](diagrams.md)：全部 **18 张中文 Kense OS 架构图解**（数据栈、BCE、并发、基准、前后端、WASI、Cordis）。
* [K 语言架构设计](architecture.md)：限界上下文、资源所有权、Cordis 组件微内核与宿主目标装配。
* [编译器实现笔记](implementation.md)：逐阶段解析前端加载、类型检查根分析、优化器、边界检查消除（BCE）、代码生成与运行时。
* [发展路线图](roadmap.md) · [LTS 长期支持政策](LTS.md) · [安全审计简报](../security_audit_brief.md) · [测试套件指南](testing.md) · [声音性证明台账（Soundness Record）](../SOUNDNESS_RECORD.md) · [自举测试 `k_in_k`](k_in_k.md) · [文档站生成器说明](site.md)

## 性能与内存基准报告

* [基准总结报告（Summary）](bench/summary.md)：16 项大型工作负载对比惯用 C++、专家 C++ 与安全 Rust 的速度与峰值内存结论。
* [完整基准数值表（Results）](bench/results.md)：三档尺寸与 JIT 全量测速/内存数据明细。
* [基准设计原则](bench/design.md) · [诊断实验记录](bench/notes.md) · [迁移与采用评估](bench/adoption.md) · [优化计划](bench/plan.md)
* 存储池专题：[Pool 工作负载](bench/pool_workloads.md) · [Slice Pool](bench/slice_pool.md) · [Slot Pool](bench/slot_pool.md)

<a id="design-notes"></a>
## 设计笔记（34 篇）

记录 K 语言核心特性的权衡依据与前沿研究提案：

* 索引与边界证明：[索引类型与 `checkfree` 函数](design/index_types.md) · [编译器分析清单](design/analysis_inventory.md)
* 存储、所有权与布局：[独立所有权动态数据](design/owning_dynamic_data.md) · [作用域退出清理](design/scope_exit_cleanup.md) · [嵌套容器就地增长](design/nested_growth.md) · [根结构体](design/root_structs.md) · [结果就地构造](design/result_construction.md) · [列式存储（SoA）](design/soa.md) · [字符串常量与只读保护](design/string_constants.md) · [无析构函数所有权](design/ownership.md) · [相对引用](design/relative_references.md) · [序列化](design/serialization.md)
* 元编程与语言特性：[`const for`](design/const_for.md) · [命名空间](design/namespaces.md) · [调用点源码位置](design/call_location.md) · [标准库设计](design/stdlib_design.md) · [先驱工作对比](design/prior_art.md)
* 并发、异步与运行时：[异步函数与装饰器](design/async_and_decorators.md) · [协程](design/coroutines.md) · [子线程与并行循环](design/child_threads.md) · [一等函数与 TypeScript 运行时](design/functions_and_typescript_runtime.md)
* 系统集成、目标与 Cordis：[Cordis 微内核](design/cordis_microkernel.md) · [嵌入式语言块](design/embedded_languages.md) · [动态 `extern`](design/dynamic_externs.md) · [进程内 TinyCC 后端](design/jit_backend.md) · [WebAssembly 目标](design/wasm.md) · [构建与包设计](design/packages.md) · [语言服务器架构](design/language_server.md) · [源码级调试](design/debugging.md) · [面向 LLM 的可验证契约](design/llm_frontier.md)
* 多媒体标准库设计：[图形 `gfx`](design/gfx.md) · [音频 `audio`](design/audio.md) · [物理 `physics`](design/physics.md) · [界面 `ui`](design/ui.md)
