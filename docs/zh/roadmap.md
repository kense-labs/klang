<a id="k-development-roadmap"></a>
# K 语言开发路线图

K 旨在成为操作系统组件、云服务与高可靠系统基础设施的首选语言。托管参考路径聚焦有界网络/存储服务与锁定提供者热替换；可启动的裸机（freestanding）目标在无操作系统硬件约束下验证同一套核心语义；随着 Node.js 兼容性要求逐步满足，可选的 Cordis 运行时配置将通过运行现有 TypeScript 项目来进一步扩大适用范围。面向特定领域的 AI/GPU 计算推理后端与张量框架不属于 K 语言内核与标准库职责，应由外部生态包通过 K 的 C FFI 与包管理体系接入。
[架构设计](architecture.md)

<a id="design-principles"></a>
## 设计原则

1. **通过 Cordis 微内核进行组合。** 将语言语义与安全检查保留在编译器核心中。为用户提供项目配置机制，用于选择版本化的编译器扩展、宿主服务与客座语言运行时，并随构建产物发布已解析的选择结果。支持裸机部署的静态组合与托管部署的动态组合。
2. **显式声明资源契约。** 内存、文件、套接字与外部句柄均具有明确的所有者、生命周期以及容量或访问策略。编译器检查所有权与有效借用。宿主负责核算动态配额，并通过类型化句柄授予访问权限。外部调用必须明确声明其对资源执行的是复制、借用还是保留。
3. **向编译器提供足够的信息以校验行为。** 在闭包、挂起与 C 调用之间保持引用与数据栈规则。区分正常完成、取消与可恢复错误。要求操作在使用完资源后才允许回收，即使在调用方已被取消之后也是如此。
4. **面向显式目标进行构建。** 裸机程序可使用启动时提供的固定内存区域。托管服务可使用虚拟内存与事件循环。可选组件承载客座语言运行时。每个目标的可用设施与原生依赖均在其构建配置中清晰可见。
5. **在执行边界上实施信任隔离。** 托管组件获取显式授予的能力权限。原生库与宿主共享特权。不受信任的扩展则跨越进程或 Wasm 边界执行。
6. **通过稳定边界复用现有生态。** 利用 C 头文件与 ABI 检查实现原生集成，利用外部生态包承载特定领域的运行时或加速器，并利用符合规范的 JavaScript 引擎支持 TypeScript。通过真实工作负载与显式兼容性测试验证每一个边界。

<a id="execution-priorities"></a>
## 执行优先级

1. **保持资源存活直至其最后一次使用。** 借用必须在其所使用的每一次挂起操作期间保持有效。套接字、外部缓冲区以及提供者世代在所有使用它们的操作完成之前必须一直存活，即便调用方已经取消也是如此。这决定了任务帧、宿主 I/O 与外部运行时的构建顺序。
2. **使组合过程显式且可复现。** 通过 Cordis 选择提供者，并将所选版本、配置及受追踪输入绑定到构建产物中。在静态链接与动态加载的提供者上验证同一套契约。运行中的 K 应用程序需要具备可观测的激活与拆解路径，才能作为各类适配器的集成接入点。
3. **限定使用 K 的资源成本。** 核验全新安装所需的字节数与工具集。跨项目复用不可变输入，并让用户能够控制磁盘占用。分别测量构建过程与运行时工作负载，以便将变化准确归因于编译器、后端或具体服务。

以托管网络与存储服务作为这些契约的参考工作负载：有界队列、取消机制与锁定提供者替换检验了 TypeScript 运行时与外部生态包所依赖的同一套边界。同时使用一个小型裸机镜像并行验证目标布局与静态组合。

<a id="current-implementation"></a>
### 当前实现状态

| 领域 | 已验证切片 | 下一边界 |
| --- | --- | --- |
| 发布与度量 | 桌面 CI 矩阵覆盖 Linux、macOS 与 Windows 上的原生与 TinyCC 验证，并新增 Linux WASI（`wasm32-wasip1` + Wasmtime）执行与 M0 可复现核心发布验证（`scripts/reproduce_core.py --profile core`，支持 macOS 与 Linux）。重复构建校验两次干净构建产出字节一致的归档摘要、空 `K_HOME` 隔离安装冒烟测试，并记录输入摘要、体积与耗时。 | 扩展跨平台捆绑发布可复现性覆盖，并持续采集对照 Rust 参考实现的运行时样本。 |
| Cordis | LSP 与原生宿主共享激活、回滚及提供者退役生命周期；Cordis 已解耦至 `extensions/cordis/` 并在 CI 中独立与集成双轨验证。K 应用程序验证了携带队列策略依赖的 TCP 提供者在启动与替换时的锁机制：旧连接在替换版本服务新请求的同时保持两个世代均存活。`k check` 与 `k build` 会校验并记录编译期诊断图。 | 扩展可执行文件缓存覆盖率并持续加固独立 Cordis 组合能力。 |
| 具体函数与 C 资源 | 具体闭包可在受检捕获下存储与返回。借用型（`fn&`）与有界自有型（`fn[N]`）运行时可调用对象可在运行时切换不同捕获布局、检查只读引用捕获、支持 `own` 线性 C 句柄作为参数或单一返回值进行资源转移，并可跨 `await` 挂起与任务参数传递（自动传递式固定借用所有者）。受检 `pure fn` / `pure extern fn` 静态强制纯度效果（仅允许局部可变状态与只读不可变全局量，拒绝可变引用参数、可变全局量、I/O 与不纯调用）。同步 K `fn` 与 `extern fn` 均支持不逃逸的 `borrow` 句柄转发。`klang.h` 与 `stdlib/ffi.k` 提供带显式线程亲和性与重入策略的 C → K 回调门禁（`CallbackGate`、`k_cb_host_api`）及有界跨线程异步回调桥（`CallbackBridge`）。C ABI 夹具（`pkg_header_abi`）已在 64 位原生目标与 32 位 `wasm32-wasip1` 目标上覆盖线性句柄释放计数以及导入 C 头文件的编译期 `sizeof`/`offsetof` 布局一致性校验（并在 CI 中通过 Wasmtime 实跑）。特化尾随块保留其现有调用路径。 | 冻结 `v1.0` C FFI ABI 并扩展跨平台头文件导入覆盖率。 |
| 异步 | K 异步任务已支持泛型 `async fn`、多返回值 `async fn`、显式命名类型擦除任务类型（`task<T>`、`task<T, U>`、`task<>`、`own_task` 与显式 `.cancel()`，支持运行时多态任务选择）、非阻塞可嵌套异步组合原语（`task_join`、`task_select<E>` 与 `stdlib/tasks.k`：`join2`/`join3`、`timeout`/`timeout_any`/`timeout_void`/`timeout_bytes`、`race`/`race_any`、`select2`/`select3`）、`own` 线性句柄返回值（跨 `.join()`、`await`、`task_scope`、装饰器与取消路径静态检查无泄漏）以及可变大小与可变长返回值（`T[>..]`、带可变长尾部的结构体、变长数组与变长模式 ADT，通过任务结果数据栈存储并在取消或未 join 退出作用域时自动释放）。K 任务支持跨表达式、分支和循环挂起/等待，C 与 TCP 夹具验证了启动前输入清理及套接字关闭前原生排空；`stdlib/os.k` 已基于 ABI v1 外部完成句柄提供可取消异步定时器（`delay_ms`）、子进程（`spawn_async`）与文件 I/O（`read_file_async`、`write_file_async`、`write_file_atomic_async`），`stdlib/net.k` 已在 POSIX（`poll`/取消管道）与 Windows（Winsock2 `WSAEventSelect`/取消事件）均提供可取消异步 TCP 套接字（`accept_async`、`connect_tcp_async`、`wait_readable_async`、`wait_writable_async`、`read_async`、`write_async`），`stdlib/channel.k` 提供有界异步背压 FIFO 通道（`ByteChannel` 与泛型 `Channel<T>`，支持即时取消、级联唤醒与跨 OS 线程安全），覆盖 JIT、原生与 standalone 构建。 | 待 WASI Preview 2 套接字运行时稳定后扩展异步套接字支持。 |
| 包与磁盘 | 独立项目之间共享运行时目标文件（runtime object）与锁定的原生包输出。缓存同时统计这两类条目，并在保留活跃链接与 JIT 库的前提下应用单一清理预算。离线构建可从保留的输入中重建被清理的输出。 | 测量各发布配置下核心包与可选提供者的体积大小。 |

[构建与测试配方](testing.md) ·
[Cordis 生命周期](design/cordis_microkernel.md#shared-native-service-lifecycle) ·
[作用域读取器](stdlib.md#scoped-file-readers) ·
[自有 C 句柄](reference.md#owning-c-handles) ·
[具体闭包](reference.md#concrete-closures) ·
[可取消 TCP 接收](design/cordis_microkernel.md#cancellable-tcp-receive)

<a id="implementation-map"></a>
### 实现路线图

以下是各交付轨道及其退出测试（exit test）。请结合下一节从各轨道中选取增量变更。

| 步骤 | 依赖于 | 实现内容 | 退出测试 |
| --- | --- | --- | --- |
| **P0.1 可度量发布** | 当前测试套件与构建脚本 | 记录源码、工具链与 SDK 版本、依赖摘要、编译标志及归档时间戳。分别捕获核心发布与捆绑发布。在发布验证中加入重复构建检查。 | 同一配置与锁定输入的两次干净构建产出完全相同的归档摘要。隔离安装环境可运行其示例程序。按配置报告已知跳过项以及体积与耗时基线。 |
| **P0.2 第二宿主中的 Cordis** | 现有 LSP 原型 | 从诊断集成中抽离出宿主无关的激活与世代生命周期。在小型原生宿主中使用同一服务的静态注册版本与动态注册版本加以验证。 | 同一套生命周期检查在 LSP 与原生宿主中均可通过。新请求路由至替换版本，在途请求保留旧提供者，且失败的激活保留当前活跃世代。最小化构建可以仅使用静态提供者。 |
| **P1.1 具体闭包** | 当前可调用参数与引用检查器 | 在锁定语法之前先明确闭包捕获与返回语义。通过现有 C 后端降级固定大小的捕获环境及其调用。待按值捕获工作正常后添加借用捕获。 | 返回的闭包可被存储、传递给泛型函数，并在创建者返回后被调用。复制语义与闭包自身的 `return` 均可观测。检查器接受生命周期足够长的借用，并诊断出捕获已失效局部变量的借用。原生与 TinyCC 输出一致。 |
| **P1.2 可转移 C 资源** | 作用域 C 夹具 | 使用类型化单所有者、经校验的 C 布局以及显式外部借用或保留契约扩展该夹具。在 P1.1 就绪后支持将句柄移入闭包。 | 计数显示转移后无论正常完成、提前返回还是发生可恢复错误，均恰好执行一次释放。检查器拒绝转移后的二次使用以及逃逸的借用。同时覆盖 `k run` 与 `k build`。 |
| **P1.3 异步与取消** | P1.1、P1.2 与原生任务驱动器 | 将 `async fn` 降级为带有固定大小存储的受检轮询（poll）阶段。添加任务作用域、join 与取消机制，然后将真实的外部完成事件接入同一生命周期检查。 | 任务跨挂起点使用自有 C 句柄；成功、错误与取消均只释放一次。被取消的任务停止发起新工作，并保留资源直至外部操作完成。覆盖启动前取消、挂起中取消及停机期间取消。 |
| **P1.4 运行时可调用值** | P1.1 | 为不同闭包布局添加受检的借用可调用对象与显式有界自有存储。验证函数组合以及 `map`、`filter` 和 `fold`。 | 分支可选择不同布局的闭包。检查器拒绝签名不匹配、借用逃逸与存储不足的情况。复用的函数参数保留其特化原生路径。 |
| **P1.5 类型化装饰器** | P1.1，异步包装器另依赖 P1.3 | 结合普通提供者注册机制，使用受检函数包装器与名义元数据记录。将元数据扩展至类型与字段声明。 | 被装饰的调用保留其签名、可观测顺序及清理行为。无效应用在声明处报错。显式注册与装饰器注册结果一致。类型与字段元数据保留标识与布局。 |
| **P2.1 锁定 Cordis 图** | P0.2 | 为 `k check` 与 `k build` 解析一份选择结果，并在本次调用期间固定该快照。随构建记录提供者版本、配置与受追踪输入，并在产物缓存中使用相同标识。通过 CLI 以结构化数据形式暴露服务图与失败信息。 | 变更任一提供者输入将使其依赖产物失效。未变更的服务图可依据锁定输入完成离线构建。缺失或不兼容的提供者在激活前即报告其依赖路径。 |
| **P2.2 有界托管服务** | P0.2 与 P1.3；P2.1 为发布门控 | 实现一个有界流服务与可取消 I/O。按参考工作负载需求逐步扩展至文件、定时器、套接字与子进程。将资源与提供者所有权延续至操作完成。 | 慢消费者触及所配队列上限时会延迟生产者。当工作处于挂起状态时取消消费者并替换提供者，所有句柄均在完成后恰好释放一次。 |
| **P2.3 有界安装与缓存** | P0.1 与 P2.1 | 将核心与可选提供者分别打包。跨项目复用按内容与构建输入标识的不可变依赖和构建产物。添加缓存核算与清理功能。 | 核心在无可选引擎的情况下仍可运行。多个项目复用相同输入。清理操作满足配置的磁盘预算、保留正在使用的产物，并留下足以重建被逐出条目的信息。 |
| **P3 参考发布** | 下述各工作负载专属里程碑 | 推进托管网络/存储服务与跨平台原生后端里程碑；将 TypeScript 路径对接锁定外部 CLI；对照可启动目标推进裸机路径开发。 | 在全新安装环境下运行参考程序，并记录该配置的兼容性、资源上限及回归测试指标。 |

<a id="next-mergeable-changes"></a>
### 下一批可合入变更

持续将所有权边界扩展至 C 头文件导入、跨平台纯 K 原生机器码后端（`--backend=native`）与外部完成事件；客座语言继续作为核心编译器之外的可选 Cordis 源码转换驱动维护；将发布、基准测试与裸机验证保留在各自独立的轨道中。
[锁定检查与构建](design/cordis_microkernel.md#locked-checks-and-builds) ·
[托管就绪度](design/async_and_decorators.md#hosted-readiness) ·
[缓存占用与清理](command_line.md#cache-usage-and-pruning)

| 优先级 | 变更项 | 实现顺序 | 验收标准 |
| --- | --- | --- | --- |
| **已针对语句与绑定点实现** | **P1.3e. 检查跨挂起点的控制流** | 结构化轮询在 `if`、`while`、`loop` 以及整型 `for` 循环体内恢复执行。提前返回与取消沿用活跃路径上注册的 defer。 | 当分支跳过 await 或循环重复执行 await 时，两个后端在完成顺序与栈展开顺序上完全一致。取消操作会先排空活跃子任务，再执行该路径上的 defer。 |
| **已针对受检布局实现** | **P1.3f. 扩展挂起覆盖范围** | 类型化站点支持暂存值、局部借用以及可恢复的序列遍历。对整个数组的只读引用可在挂起后观测到追加操作。直接调用与词法任务作用域可通过可写输入调整独立局部数组的大小。转发的自相对链接会保留后备所有者的租约。复制的结构体与数组可从多个独立所有者处借用。直接与间接持有者视图保护可达的有限数组槽位，涵盖环路、复制输入及取消清理。外层调用中更早暂存的实参从已保存的值借用。共享租约覆盖独立的根组件，而传统 `reusable` 池在挂起期间保留元素与空闲列表。 | 在两个后端上检查求值顺序、边界、序列修改与取消语义。作用域写入者排除重叠借用。借用持有者在可增长数组追加与取消期间保持有效。有限数组写入可修改独立槽位，且必须拒绝在弹出持有者的借用仍存活时复用其槽位。初始存活分析样本将 C 帧从 2,620 字节缩减至 32 字节。 |
| **已针对固定提交原生构建实现** | **P2.3c. 管理锁定的原生包输出** | 使用 Git 修订版本与原生构建输入标识共享产物。在统一预算下统计运行时与原生条目。保留 Git 检出与 CMake 依赖源码。 | 两个项目复用同一份原生输出。清理操作保留活跃链接与 JIT 库。纯 C 与 CMake 构建可离线重建被清理的输出。 |
| **已在 macOS arm64 以及 Linux arm64 与 x64 本地验证** | **P0.1b. 复现核心与捆绑发布** | 核验原生依赖并记录各配置的工具链。macOS arm64 与 Linux arm64/x64 核心配置交付可复现的最小编译器与运行时归档。 | 每种配置的两次独立构建在载荷与归档摘要上完全一致。来自各隔离归档的程序可在 `K_HOME` 为空且无依赖拉取的条件下运行。按配置报告字节数与耗时。 |
| **已在 macOS arm64 验证基线** | **K 与 Rust 性能基线** | 配对运行器锁定工作负载输入与预期结果。对表达式解析进行性能剖析，并在冷构建中分离编译器耗时与 C 工具链耗时，然后在 Linux 上复现。 | 两种启动顺序下均产出等效输出并通过检查。报告记录耗时、峰值 RSS、构建成本、磁盘占用与不确定度，并单列 TinyCC 测试序列。 |
| **同步形式已针对受检签名实现** | **P1.4. 添加运行时选定的可调用对象** | `fn&` 借用命名环境，并在别名写入与泛型转发期间检查只读捕获。`fn[N]` 拥有内联环境，并追踪已知固定存储中的只读捕获。泛型 `map`、`filter`、`fold` 及组合夹具对这两种形式进行验证。 | 不同捕获布局可在同一签名下工作。负向测试覆盖逃逸借用、签名不匹配、不稳定捕获替换及存储不足。对比特化路径与运行时选定路径。 |
| **命名查找与作用域枚举已实现** | **P1.5. 添加类型化装饰器** | 类型化 `@` 元数据可按声明读取，或在显式命名空间或字段所有者中枚举。同步包装器使用受检调用，异步包装器则配合受检任务阶段使用单次 `await next()`。 | 显式注册与自动发现的 Cordis 注册结果一致。作用域枚举具有确定性并保留重载标识。多层叠加的包装器保持参数、返回值与清理顺序。 |
| **已实现一个锁定的原生转换** | **P2.4. 可选 Cordis 源码驱动** | 在核心编译器之外转换显式提供的源码。扩展宿主以组合客座适配器，并将同一份生成的源码树送入编辑器分析。 | 夹具产出多个 K 模块与一个二进制产物。离线检查与构建结果一致，诊断信息映射回原始文件，且锁定或编译失败时保留现有产物包。 |
| **已实现围栏 Python 代码块** | **P4.1. CPython 客座适配器** | 通过可选源码驱动降级类型化的 Python 输入与结果。在依赖图中锁定原生运行时桥接器并随产物包一并发布。 | 在不执行客座语句的情况下完成静态检查，运行重定位后的产物包，并验证 UTF-8 与二进制结果、映射后的语法错误、异常及溢出处理。 |
| **已实现围栏 TypeScript 代码块** | **P4.2. QuickJS 客座适配器** | 使用锁定的 TypeScript 编译器降级客座代码块，并保留生成的 JavaScript 与源码映射。随产物包发布独立的 QuickJS 运行时桥接器。 | 在没有 Node.js 的环境下运行重定位后的产物包，验证精确的 BigInt 与二进制转换、将错误映射回原始源码，并拒绝变更后的编译器输入。 |
| **已实现本地 ESM 运行器** | **P4.3. Cordis TypeScript 项目运行器** | 从同一张 Cordis 图中选择前端与引擎。加载项目相对路径模块并驱动 Promise 完成或拒绝。 | 静态导入与动态导入共享模块标识，顶层 `await` 无需 Node.js 即可完成，且依赖错误指向原始源码位置。 |

<a id="first-implementation-steps"></a>
#### 首批实施步骤

1. 以可复现的安全审计、跨实现互操作与三平台 7×24 长稳压测证据收口企业级 GA 门禁（**GA-1** 至 **GA-5**）。
2. 记录核心发布与可选原生提供者的冷构建成本、热构建成本、受管字节数以及保留输入字节数。

对于每项变更，运行指定的夹具及其适用的负向测试，然后再运行基线测试。随变更一并记录命令、平台、跳过路径以及产出的证据。如果某个夹具推翻了所有权、ABI 或存储假设，则重新审视依赖顺序。

<a id="early-target-probes"></a>
### 早期目标验证探索

保持这些依赖验证探测（probe）足够精简，以便在实现核心契约的同时并行运行。

- **C 头文件与多目标支持。** 以现有 C 库及头文件作为输入构建绑定原型，覆盖标量类型、固定布局记录、指针与函数声明。对照目标 C 编译器比对大小、对齐、偏移量与调用约定。在头文件位置诊断不受支持的声明，并在 K 边界处显式附加所有权与回调规则。在开发宿主与另一目标平台上验证 ABI。
- **纯 K 原生机器码后端。** 持续扩展 `--backend=native`（macOS ARM64 Mach-O、Linux x86_64 ELF64 PIE、Windows x86_64 PE32+），缩减剩余 fallback 范围并与 C11 后端保持精确语义一致。
- **TypeScript 与嵌入式语言。** 在可选的 Cordis 运行时配置中运行带有顶层 `await` 与源码映射的多模块夹具。分别运行包含类型化标量或字节结果的 `using "python" { ... }` 代码块与 `using "typescript" { ... }` 代码块。使用 Cordis 选择并锁定适配器。验证类型化转换、源码位置与取消机制，并对不受信任代码采用独立进程或 Wasm 边界。待托管服务组合可用后，先对照 Node.js 对比一个真实锁定的 CLI，再扩展至现有的智能体框架。
- **裸机（Freestanding）。** 使用固定启动存储链接一个 RISC-V QEMU 镜像，启动它并断言输出一行串口日志。检查是否存在对宿主 libc 的依赖。独立于托管 I/O 运行该冒烟测试，并用其在实现中断与驱动之前验证目标布局。
- **WebAssembly。** WASI Preview 1 命令目标可构建并运行具有 32 位布局与地址稳定数据栈的受检 K 程序。纯 C 包源码使用所选 WASI 工具链进行编译与链接，并采用按目标与工具链隔离的包缓存。下一步将验证可选的浏览器与组件模型宿主；工作线程、动态 extern 以及 CMake 和内置原生包目前仍不受支持。在超出入门示例的工作负载上测量固定栈容量与栈增长检查的开销。
  [WebAssembly 目标](design/wasm.md#wasi-command-target)

<a id="verification-commands"></a>
### 验证命令

在 macOS 或 Linux 的仓库根目录下配置 Debug 构建并运行基线测试与文档检查。基线运行器包含作用域 C 夹具以及正向和负向语言夹具。CI 会为各平台选用对应的可执行文件路径。

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug -DK_BUILD_LSP_TESTS=ON
cmake --build build --config Debug
ctest --test-dir build -C Debug -R '^(lsp_|cordis_)' --output-on-failure
python3 test/run_tests.py --exe build/k --profile baseline --cc native --require-clang
python3 docs/site/build.py --out build/site --check
```

使用发布配方依据锁定输入复现 macOS 与 Linux 核心/捆绑配置。每项新语言特性都应当为每条新生命周期规则补充一个通过夹具与一个失败夹具。通过常规入口覆盖解析器往返测试、源码诊断以及原生/JIT 一致性。对于可能影响内存所有权或 ABI 布局的变更，请运行 Linux sanitizer 配置。
[核心与捆绑发布配方](testing.md#rebuilding-core-and-bundled-releases) ·
[Linux 核心发布配方](testing.md#rebuilding-the-linux-core-release)

<a id="performance-and-disk-budgets"></a>
### 性能与磁盘预算

- 分别记录初始下载体积、核心安装字节数、每个可选提供者的安装字节数、依赖存储、单项目输出以及构建缓存。K 一侧计入所需的 C 工具链与 SDK，另一侧计入所需的 Rust 工具链。单独列出共享系统前置依赖。测量单项目与多项目共享输入下的干净构建与热构建。依据实测基线为每种配置设定体积预算，并验证并发构建与清理操作均能保留存活产物。
- 测量冷启动耗时、冷/热构建耗时、应用吞吐量与尾延迟，以及峰值 RSS。记录平台、锁定版本、优化标志、输入、预期输出与单个样本数据。将原生运行时测量与“编译 + JIT”测量分列在不同系列中。在评估变更时，使用 `bench/run_bench.py paired` 保存单次运行记录，并在同一宿主上交替运行候选实现与参考实现。
  [配对基准测试配方](testing.md#paired-k-and-rust-benchmark)
- 在预先声明的工作负载集合上，以 `Rust time / K time` 的几何平均数评估 1.10 原生吞吐量目标。覆盖数值计算内核、解析、数据结构以及端到端 I/O。要求输出完全一致且具备等效的资源与安全契约。将惯用写法实现与对齐算法实现分开追踪。每类工作负载预留一项用于调优后的留出验证（held-out validation）。每次优化后，先剖析开销、对照前序 K 构建测量变化，然后再重新运行 Rust 对比与留出工作负载。报告单项工作负载比值、置信区间与性能回退情况。在锁定宿主上以相反运行顺序重复测试。当重复测量在计入不确定度后仍支持至少 1.10 的加速比时，方可将结果确认为通过。历史报告单独记录了其自身所使用的工具链、样本与筛选方法。
  [基准测试报告](bench/results.md)

在 Apple M6 上进行的首次冻结对比中，两种启动顺序下的对齐算法得分比值分别为 1.092（95% 置信区间 1.011–1.187）与 1.053（0.994–1.121）。表达式工作负载包含生成、解析与求值，在两次运行中均处于落后状态。两个工具链在热构建时均保留了可执行文件；而在无依赖套件的冷构建上，K 的耗时大约为 Rust 的 2.4–2.5 倍。
[配对基准测试配方](testing.md#paired-k-and-rust-benchmark)

编译器跟踪分析显示，macOS 冷构建的大部分耗时来自编译公共原生运行时目标文件。目前 macOS 发布包已为匹配的 Apple Clang 配置预置了该目标文件。在涵盖求和、表达式解析、图遍历与日志扫描的交替对比中，中位耗时从 605 ms 降至 145 ms。本地构建与打包构建产出的运行时目标文件逐字节完全一致。
[原生构建与运行时缓存](command_line.md#3-building-an-executable)

<a id="milestones"></a>
## 里程碑

以下为计划中的里程碑。当前已提供的特性见[语言参考手册](reference.md)与[命令行参考手册](command_line.md)。

| 序号 | 可运行成果 | 关键依赖 |
| --- | --- | --- |
| 0 | 可从锁定输入重建并度量一个版本化发布产物 | 现有编译器、工具链与发布脚本 |
| 1 | 返回的闭包能够完成或取消任务，并恰好关闭自有 C 句柄一次 | 受检捕获布局、资源生命周期与任务帧 |
| 2 | 托管 K 服务运行有界 I/O，并在调用在途期间替换锁定的 Cordis 提供者 | 共享生命周期已在 LSP 与第二宿主中运行；生产 I/O 沿用里程碑 1 的资源规则 |
| 3 | 跨平台纯 K 原生机器码后端（`--backend=native`）与托管云/网络服务在有界内存与可观测性下稳定运行 | 纯 K AArch64/x86_64 后端、Cordis 生命周期与有界异步 I/O |
| 4 | 无需安装 Node.js，即可从锁定依赖树直接运行现有 TypeScript CLI | 早期嵌入式引擎原型与里程碑 2 的托管服务 |
| 5 | 裸机镜像启动、处理中断并运行驱动 | 里程碑 0 的 QEMU 冒烟测试以及显式的目标布局与存储 |

<a id="0-reproducible-baseline"></a>
### 0 可复现基线

- 记录受支持的宿主与编译器版本，确认干净源码构建与发布归档，并在持续集成中验证 JIT 与原生路径。保持机器可读的诊断信息与稳定的源码位置跨度。
- 锁定依赖内容与工具链版本。建立编译耗时、磁盘占用与运行时行为的冷/热测量基线。分别度量核心安装、可选组件、依赖存储与缓存。
- 退出条件：一台干净机器能够构建、检查并运行基线夹具，且使用相同锁定输入的另一次构建能够复现完全一致的发布产物。公开发布锁定配置与基准测试命令。[测试](testing.md)

<a id="1-first-class-functions-and-asynchronous-resource-ownership"></a>
### 1 一等函数与异步资源所有权

- 作用域文件读取器现已使用 `defer` 以及借用自调用方代码块的编译期操作。C ABI 夹具验证了正常完成、提前返回及可恢复错误下的释放行为。这在闭包与任务得以跨调用或跨挂起拥有句柄之前确立了句柄的作用域契约。[作用域读取器](stdlib.md#scoped-file-readers)
- 将已实现的固定大小闭包环境与受检捕获推广至不同捕获布局的运行时选择。保留 `map`、`filter` 与 `fold` 所使用的特化尾随块调用。待调用模型稳定后加入诸如纯度（purity）等受检效应。
- 将类型化资源句柄与作用域清理扩展至任务帧。实现 `async fn`、`await` 以及支持取消、join 与清理的任务作用域。添加带有元数据与保留签名包装器的类型化装饰器。在契合这些语义之处沿用熟悉的 TypeScript 与 C# 表层语法习惯。
- 对照已编译的头文件验证 C 布局与所有权。为回调添加带有明确线程与重入策略的类型化包装器。退出条件：两条执行路径在闭包行为上一致，且异步回调在成功、错误与取消时均恰好释放其资源一次。检查器必须拒绝逃逸借用。[函数](design/functions_and_typescript_runtime.md#first-class-function-values) ·
  [异步函数与装饰器](design/async_and_decorators.md)

<a id="2-cordis-and-bounded-host-io"></a>
### 2 Cordis 与有界宿主 I/O

- 将共享的 LSP 与原生宿主生命周期扩展至编译器与运行时扩展。通过版本化 ABI 加载原生 K 与 C 组件。为每次编译锁定组件集合，并将扩展版本、配置与受追踪输入纳入产物缓存键。
- 在锁定诊断之后，验证一个具有版本化输入格式与声明式文件输入的可选编译器分析。检查更新输入是否使依赖输出失效，以及激活失败时是否保持原有构建产物完好。将类型、所有权与边界校验保留在编译器核心中。
- 解析显式选定的提供者并随构建记录依赖图。分别测试带有自定义提供者的配置与默认提供者配置。最小化安装必须省略未选中的运行时引擎与后端。缺失或不兼容的提供者需报告其依赖链。
- 构建具有显式资源所有权的可取消文件、套接字、定时器与子进程操作。将有界流与背压作为库契约纳入。向编辑器与智能体框架集成暴露活跃服务图、权限及结构化失败信息。
- 退出条件：运行中的语言服务器可替换诊断组件，运行中的服务可热切换提供者。激活失败时保持前一个提供者处于活跃状态。已在途的调用完成或取消并在旧库卸载前释放其句柄。[Cordis 微内核](design/cordis_microkernel.md)

<a id="3-hosted-cloud-services-and-native-codegen"></a>
### 3 托管云服务与原生代码生成

- 持续完善跨平台纯 K 原生机器码后端（`--backend=native`：macOS ARM64 Mach-O、Linux x86_64 ELF64 PIE、Windows x86_64 PE32+），确保与 C11 后端语义完全一致。
- 在托管网络与存储服务上验证截止时间、有界队列、取消排空、OpenTelemetry 可观测性以及在途请求期间的 Cordis 提供者热替换。
- 面向特定领域的 AI/GPU 计算推理引擎与张量框架交由外部生态包通过 K 的 C FFI 与包管理机制承载，不再纳入 K 语言核心或标准库。

<a id="4-optional-cordis-typescript-and-guest-language-profiles"></a>
### 4 可选 Cordis TypeScript 与客座语言配置

- Cordis 项目运行器选择锁定的前端与 JavaScript 引擎，运行带有顶层 `await` 的本地 ESM 模块。随着参考夹具逐步覆盖，在显式配置能力权限下补充 Node.js 兼容服务。
- 扩展版本化源码驱动以组合客座适配器。它目前已接收扩展源码并将普通 K 代码送入 `k check` 与 `k build`。独立的 CPython 与 QuickJS 适配器支持返回类型化标量、文本与字节结果的围栏代码块。验证同时包含两种语言的项目，并在添加句柄与回调之前先验证隔离取消机制。验证核心安装能够在空扩展选择且无任何客座依赖的情况下构建普通 K 代码。
  [嵌入式语言设计](design/embedded_languages.md)
- 依托里程碑 2 的宿主服务，支持同时包含 ESM 与 CommonJS 依赖的现有 TypeScript CLI 所用到的模块解析与内置模块。在相同锁定依赖树下，对照锁定的 Node.js 发布版本比对 stdout、stderr、退出码、文件输出与错误。
- 将覆盖范围扩展至支持流式传输、子进程与取消的现有 TypeScript 智能体框架。在显式 Cordis 能力权限下验证有界文件访问与进程调用，并确认取消操作会排空子进程及其流。根据兼容性夹具需要逐步增加 worker、测试 API 与 Node-API 插件。发布已通过验证的运行时 API、配置选项与工作负载矩阵。
  [TypeScript 运行时设计](design/functions_and_typescript_runtime.md#runtime-architecture)

<a id="5-freestanding-and-operating-system-support"></a>
### 5 裸机与操作系统支持

- 在里程碑 0 期间启动单个 RISC-V QEMU 目标。基于固定内存启动环境链接一个小型 K 程序，验证其在不依赖宿主 libc 的情况下启动并向串口控制台写入输出。随着编译器与核心运行时演进，持续维护该冒烟测试。
- 添加显式目标布局、链接器段、MMIO、中断、原子操作与内存序。当目标能够提供内存页时提供分页支持（page-backed）存储；在无法分页的目标上使用带受检增长的固定区域。明确哪些调用在中断处理程序内部合法。
- 退出条件：QEMU 目标能够处理定时器中断、分配并回收内存页，并运行带有类型化所有权边界的小型驱动。将其扩展至真实硬件开发板并验证设备 I/O 与隔离机制，然后再承诺支持更广泛的硬件平台。

<a id="release-criteria"></a>
## 发布标准

- **安全性与正确性。** 运行覆盖所有权、运行时边界、C ABI 布局、后端一致性与异步拆解的正向及负向测试。在常规宿主入口上验证取消、替换失败、资源耗尽与缓存失效场景。
- **可采用性。** 当参考工作负载能够在仅含文档化依赖的全新安装环境中顺利运行时，推进对应受支持目标的阶段演进。按已验证工作负载与平台报告兼容性。
- **资源成本。** 对比初始下载体积、已安装字节数、去重后的依赖与缓存占用、冷/增量构建耗时以及运行时内存。利用内容寻址复用与缓存清理控制增长。对照各分发配置的实测基线设定预算。
- **兼容性。** 对语言规范、诊断模式（schema）、组件 ABI 与适配器契约进行版本化。发布经过测试的宿主与运行时组合。测试升级过程是否在激活前拒绝不兼容的组件版本，并在输入匹配时保持锁定构建一致。

<a id="path-to-enterprise-ga-v10"></a>
## 通往企业级 GA（v1.0）路线图

截至 **`v0.9.6`**（当前目标发行版），所有仓内可完成的企业级 GA 工程门禁（**Phase 0、GA-1、GA-2a、GA-3、GA-4、GA-5a、GA-5c**）已全部交付并验证通过：8 分片纯 K 三阶段逐字节一致自举（`FIXED_POINT_IDENTICAL`，刷新后的 `bootstrap/` 10/10 已在 macOS ARM64、Linux ARM64 与 Windows x86_64 原生校验）、**210/210** 个零外部依赖纯 K 标准库模块独立验证全绿（内置证明器锁定 **100** 个核心模块 / **502** 条 `SMT-Verified` 义务 / **142** 个目标组 + **13,329** 条自举编译器义务 / **4,648** 函数 / **47** `SMT-Verified`，0 反例/0 空真/0 弱规约/0 未知，`assumed_ffi=119`）、全桌面平台启用 `CONFIG_RUNMEM_RO=1` W^X JIT、真实 Docker 四引擎联调（PostgreSQL 16 TLS 1.3 `prime256v1` + SCRAM-SHA-256、MySQL 8.4 TLS 1.3 冷缓存 `caching_sha2_password` 完整认证、Redis 7、Apache Kafka 3.8.0 KRaft `ApiVersions` + `Metadata`）、OpenSSL 3.x + Go `crypto/tls` 双向及 mTLS（含 RFC 8446 `HelloRetryRequest`）矩阵、恒定时间汇编与 Welch's t-test 审计（`k_ct_eq` 与 X25519）、运行时 `ITIMER_PROF` 剖析器与 `k symbolize`、`k sbom` CycloneDX 1.5 + Cosign OIDC + `k update --verify-sig` Ed25519 + 离线断网签装演练、ASan+LSan+UBSan 全绿、**61** 条 Z3 定理 + 3 套真实 TLC 状态空间穷举（`ClaimsCacheProtocol`、`SupplyChainInstall` 与 `provide_det_async` 变异体全部捕获）、**75/75（100.0%）**规范引用（0 断链），以及 `v0.9.5` 四端合并 **100.00%** 源码行覆盖率（LLVM **`62,648 / 62,648`** 覆盖 256 个文件及 `S7`/`S8`；`v0.9.6` 将通过 GitHub Actions 复验）。

正式签发 **v1.0.0 企业级 GA** 由以下 5 项门禁跟踪工程交付与外部签收状态（详见 [LTS.md](LTS.md)、[security_audit_brief.md](../security_audit_brief.md) 与 `verification/ga-v1.0/README.md`）：

| 门禁 | 领域 | 当前状态 | 交付成果与退出标准 |
| --- | --- | --- | --- |
| **GA-1** | 数据库与中间件生产线协议驱动 | **已完成并实测四引擎** | 纯 K `net.pg`（SCRAM-SHA-256、纯 K TLS 1.3 + NIST P-256 ECDHE、`context::Context`、`sql::Params`/`TxState`）、`net.mysql`（TLS 1.3 + MySQL 8.4 `caching_sha2_password` 快速/完整认证 + `query_ctx`）、`net.redis`（TLS + `exec_ctx` + Pub/Sub）、`net.kafka`（`Client` + `ApiVersions`/`Metadata`/Produce/Fetch + `context`）与 `sql::ConnPool`（`acquire_ctx`/`release_or_discard`），已真实对接 `postgres:16`、`mysql:8.4`、`redis:7` 与 `apache/kafka:3.8.0` 容器验证（`test/ga1_live_containers.py`、CI `ga1_db_interop`）。 |
| **GA-2** | 密码学与 TLS 安全审计及互操作矩阵 | **GA-2a 完成 / GA-2b 外部审计待签收** | 已交付跨平台系统根证书加载原语（`k_os_load_system_roots` + `tls::TrustStore`，macOS Keychain / Linux PEM / Windows `crypt32.dll`）、NIST P-256 ECDH（`crypto::p256_ecdh`）、fail-closed CRL/OCSP `RevocationPolicy`、OpenSSL 3.x + Go `crypto/tls`（含 mTLS）互操作矩阵（`test/tls_matrix_interop.py`）、恒定时间汇编与 Welch's t-test 审计（`test/ct_sidechannel_test.py`）及安全审计交接文档。已知平台限制：Windows `k_tls_server_open` 返回 `0`（fail-closed，Schannel 服务端模式延后至 `v1.0` 之后）。`v1.0.0` 签发前待完成独立第三方安全审计（**GA-2b**）。 |
| **GA-3** | 生产级性能剖析、排障与模糊测试 | **已完成并通过 ASan/UBSan** | 已交付低开销 `ITIMER_PROF` CPU 采样器、数据区/任务区内存 JSON 快照、崩溃堆栈（`K_BACKTRACE=1`）、`k symbolize` DWARF 符号化子命令（`atos`/`llvm-symbolizer`/`addr2line`）及夜间 ASan+UBSan 持续模糊测试工作流（`.github/workflows/fuzz.yml` + `test/fuzz_corpus_gate.py`）。 |
| **GA-4** | `v1.0` 语法/标准库 API/ABI 冻结与 LTS 策略 | **已完成** | 已交付 Tier-1 稳定标准库 API 锁（`test/compat_v1/stdlib_api_v1.lock`，31 个核心模块）、自动化兼容性门禁（`test/compat_v1_gate.py`，覆盖 210 模块、C ABI、`k verify --json` 与 CycloneDX 1.5 SBOM）及正式 [LTS.md](LTS.md) 政策（C11 后端为 GA 默认，`--backend=native` 标注为预览后端）。 |
| **GA-5** | 供应链安全、离线演练与多平台长稳压测 | **GA-5a/5c 完成 / GA-5b 7×24 压测待归档** | 已交付发布 CycloneDX 1.5 SBOM + Sigstore Cosign OIDC 签名（`.github/workflows/release.yml`）、`k update --verify-sig` Ed25519 验签、`k publish --sign-key --registry`、`k sbom`、真实 TLC 验证通过的 `specs/tla/SupplyChainInstall.tla`、断网离线签装演练（**GA-5c**）与长稳压测工具（`test/soak/run_soak.py`）。`v1.0.0` 签发前待归档三平台 168 小时压测报告至 `verification/ga-v1.0/`（**GA-5b**）。 |

<a id="target-cadence"></a>
### 版本演进路线图（`v0.9.6` → `v1.0.0` GA LTS 与下一阶段）

| 版本里程碑 | 核心目标 | 规划范围与退出标准 |
| --- | --- | --- |
| **`v0.9.6`（当前目标发行版）** | 证明器声音性闭环、W^X JIT（`CONFIG_RUNMEM_RO=1`）、均衡 8 分片自举与运行时安全加固 | 1. **证明器声音性与缓存完整性**：`verify_native.k`/`verify_smt.k`/运行时全面统一欧几里得 `%` 语义（修复 `VN_DIV`/`VN_MOD` 配对与空真 UNSAT），`vsmt_has_fatal_error` fail-closed 诊断、`builtin-v10`/`k-vsmt-v4` SHA-256 原子缓存键（含传递嵌套结构体/不变量哈希与外提模块化前缀）、`ds_can_reach_fn`/`vn_struct_flt_fields_bounded` fail-closed 上限、`ClaimsCacheProtocol.tla` 新增 `lastBOk`/`lastZOk` 状态（TLC **47.7M** 状态 + 4 变异体），以及自举编译器 **4,648** 函数 / **13,329** 义务 / **47** `SMT-Verified`（`0` 未知）。<br>2. **JIT 安全、运行时与线程加固**：全桌面平台（macOS/Linux/Windows）启用 `CONFIG_RUNMEM_RO=1` W^X JIT、`_WIN64` `tcc_veh_handle` 在 `st_unlink` 中释放、指针稳定开放寻址 `k_jit_tbl`（消除 MSVC `C4200`）、双缓冲 `k_main_views[2]` 快照、异步信号安全 `SIGPROF` 帧指针回溯、`k_win_buf_reserve`/`k_gz_bw_grow`/`k_qput` 溢出防护、零双重分配 `k_cb_bridge_post`，以及 `k_threads_done_b[16]` 按 tid 关闭唤醒修复（ASan+LSan+UBSan 全绿）。<br>3. **均衡分片、编译器修复与工具链**：按字节均衡的 `sh_shard_cost`（Shard 0 `9.04 MB` → `8.10 MB`，`cc -O2` max/mean `1.36` → `1.23`）、Cordis CLI 元数据延迟加载、`const if &&/||` 短路求值、`ei * 4096 + variant_idx` 冲突修复、刷新 8 分片 `bootstrap/`（三平台 10/10 逐字节一致）、Windows `vswhere -products *` 与 UTF-8 子进程修复，以及移除 `coverage.yml` 全部 `|| true`。 |
| **`v0.9.5`（已发布）** | 并行 `--split-c` 构建、编译器/LSP/证明器 `4.6×–6.9×` 提速、声音性加固与 `--backend=native` Wave 1–3 对齐 | 1. **多核分片构建与编译器全链路提速**：支持 `--split-c <N>`（`1..64`）与多核 `k build --split-c <N> [-j N|auto]`（含内容寻址 `.o`/`.obj` 增量分片缓存）、8 分片并行自举（`bootstrap/k_selfhost_{common.h,h,00..07.c}`，10/10 三阶段逐字节不动点）、`k lsp` 提速 `6.94×`、`k check` 提速 `4.63×`、`k verify` 提速 `3.94×`、`k claims` 提速 `~50×`、零 TLS `K_GL` 与依赖追踪 BCE 全局不变量裁剪。<br>2. **证明器、标准库与运行时声音性加固**：修复 `k_end()` `fflush(NULL)` macOS `stdin` 死锁、修复 `stdlib/http/cookie.k` §5.1 别名问题（**210/210** 全部标准库单文件 `k verify` 全绿）、修补契约中未特化 `as`/`as!` 强转声音性与 `par for` 非无损转换竞态检查、补齐内置证明器四象限有符号/负除数 `/` 与 `%` 语义（**13,243** 条自举义务 / **37** `SMT-Verified`），并扩展 `k fix` 自动修复 `recursive` 与显式 `as <T>`。<br>3. **原生机器码后端 Wave 1–3 对齐**：覆盖四目标平台的 `B_STR`/`f"..."`、`format()`/`resize()`/`pop_n()`/聚合 `print()`、结构体逐元素运算、`.==`/`index_of`/`bytes_of`、`F(...)` 块参数、枚举多态分派、位/数学内建函数与自定义 `format(out, x)` 钩子——解锁 `01_tour`/`06_functions`/`08_bignum`/`11_maze`/`19_vm`/`20_life` 与 C11 逐字节一致（`diff_backends.py` **42/42**）。 |
| **`v0.9.4`（已发布）** | GA 前功能收齐：企业驱动、便携分发、密闭测试与 Vibe-Native AI 工具链 | 1. **便携分发与协议深化**：原生单文件 `k build --embed <dir>`（`stdlib/embed.k`）、可选 `k build --target ape`、PostgreSQL `COPY IN/OUT`、Redis Cluster/Sentinel，以及 TLS 1.3 在线 OCSP Stapling、服务端 P-256 回退与 RFC 8446 `HelloRetryRequest`。<br>2. **密闭测试、安全与证明深化**：跨线程安全 6 大能力 `provide`（`Fs`/`Clock`/`Env`/`Rand`/`Net`/`Console`，TLC `6/6` 变异体）、`fn prop_*` 选择流缩减（`ShrinkTape`/`--replay`）、并行 `k test -j`/`--coverage`、纯 K BFS 模型检测器 `stdlib/verify/model.k`、`@derive(Eq, Json, Debug, Hash, SqlRow, Default)`、`k.kcl` `capabilities` 能力上限、`errdefer` + 模块化 `fails`/`?` `--cross-check` 零分歧，以及 4 目标 `--backend=native`（含 Linux ARM64 ELF64）。<br>3. **Vibe-Native AI 工具链与语法人体工学**：内置纯 K `k mcp`（9 工具 + 内存热 LSP 缓存）、级联自动修复 `k fix`（`let`→`var`/拼写/缺失导入/`?`/`fails`/`needs`/`as T`）、`k api`（`.ki` 契约摘要与 `--check` 漂移门禁）、`k ide`（无头 LSP）、`k new --ai` 脚手架、内联快照（`k test -u`）、可执行文档测试（`k test --doc`）、`k test --json` 结构化 `"diff"`、`k verify --json` 修复 `"hint"`、`f"..."` 插值、`match` 守卫（`pat if cond`）与 `lo..=hi` 闭区间、字节切片 `match`、上下文 `readonly` 封装、LSP 稳定性修复（#1）与 `scripts/ga_audit_bundle.py`。 |
| **`v1.0.0`（企业级 GA LTS — 待外部签收）** | 冻结、外部安全审计与 7×24 压测签收 | 严格冻结破坏性语法与 Tier-1 API/ABI 变更；发布前 soundness 与运行时加固已在 macOS/Linux/Windows 原生复验（`CONFIG_RUNMEM_RO=1`、欧几里得 `%`、`builtin-v10`/`k-vsmt-v4`、`4,648` 自举函数 / `13,329` 义务 / `47` `SMT-Verified` / `0` 未知、`502` 核心标准库义务、`Stage-2 == Stage-3` 逐字节不动点）；四端 GitHub Actions（`ci.yml`、`coverage.yml` 100.00%、`ga1_db_interop`、`fuzz.yml`）全绿；将 **GA-2b** 第三方安全审计报告与 **GA-5b** Linux/macOS/Windows 168 小时压测报告（运行中）归档至 `verification/ga-v1.0/`；正式签发带 Cosign 签名的 `v1.0.0` LTS 版本（提供 24 个月安全与关键缺陷支持）。 |
| **下一阶段 LTS 规划（原生机器码后端转正与跨平台打包）** | 推动 `--backend=native` 达到生产稳定与 WASI Preview 2 | 1. 将纯 K 机器码后端（`--backend=native`：`mc_x64`/`mc_arm64` + `mc_elf`/`mc_macho`/`mc_pe`）从预览晋升为稳定，补齐与 C11 后端的全量语义差分门禁。<br>2. **纯 K 多载荷 Fat 打包器（`mc_ape.k` / macOS Universal Mach-O）**：在不重写跨 OS libc 的前提下，将多平台原生载荷与内嵌 ZIP 资产封装为单文件，摆脱外部 C 工具链依赖。<br>3. 待宿主运行时稳定后，补齐 WASI Preview 2 异步套接字与组件模型支持。 |
