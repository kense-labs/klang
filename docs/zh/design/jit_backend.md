<a id="the-in-process-c-backend-jit-mode"></a>
# 进程内 C 后端（JIT 模式）

<details>
<summary>目录</summary>

- [它是什么](#what-it-is)
- [如何构建](#how-it-is-built)
- [测试](#testing)
- [后续工作](#follow-up-work)

</details>

本文档介绍 TinyCC 后端的工作原理及其尚存的局限性。

<a id="what-it-is"></a>
## 它是什么

编译器的常规输出是 C 代码，将其写入文件以供另一个编译器构建。编译器还内嵌了 TinyCC。在不指定 `-o` 时，它会将同一份 C 代码直接编译到自身进程中，并在其中调用程序的 `main`。整个过程不会写入任何文件，也无需安装 C 工具链。

    k 01_tour.k            # 在同一进程中编译并运行
    k -o tour.c 01_tour.k  # 与之前一样输出 C 文件
    k --jit prog.k         # 效果相同，显式指定 JIT 模式

如果一个程序仅通过名称绑定共享库来使用 C（即 `extern "SDL2" { ... }` 代码块，规范 §7.10），那么它同样不需要工具链：无论是在本后端下还是在编译后的程序中，运行时都会在程序启动时打开该库。只有包含自身待编译 C 代码的包或程序才需要 C 工具链。

两种模式为程序生成的 C 代码完全一致。JIT 模式与默认的 `-o` 输出都会将大部分运行时声明为 extern，仅将内联辅助函数保留在生成的编译单元中。AOT 会链接由 `--emit-runtime` 生成的运行时目标文件（`docs/implementation.md` §7）；JIT 则将这些函数绑定到内置于 K 的运行时。`--standalone` 仍然会将整个运行时写入 AOT 编译单元中。`-D` 会向生成的 C 源码写入宏定义。`--` 会将剩余参数传递给程序。

程序与编译器共享同一进程：程序的退出状态码即为编译器的退出状态码，其输出也进入相同的标准流，而编译器自身的进度信息会转移至 stderr，以便 stdout 仅输出程序内容。但它不共享编译器的栈：编译过程运行在拥有 64 MB 栈的独立线程上，TinyCC 对 C 代码的编译也是如此（其解析器的递归深度与 C 代码的嵌套深度相同）；而程序本身运行在主线程上。在 Windows 和 macOS 上，编译器在链接时为主线程栈预留了 64 MB 空间，与编译阶段获得的栈大小相同；而由同一份 C 代码构建出的可执行文件在启动时，Windows 上默认只有 1 MB 栈，macOS 上只有 8 MB 栈。在 Linux 上，两者均沿用进程启动时的栈限制（`ulimit -s`）。

<a id="how-it-is-built"></a>
## 如何构建

TinyCC 的源码已内置在 `third_party/tinycc` 目录下，其中的 `README.md` 记录了上游提交版本；每次构建编译器时都会包含这些源码。TinyCC 原生提供的是 configure 脚本和 makefile，而 CMake 无法在三大平台上通用地调用它们，因此由 `cmake/libtcc.cmake` 来生成它们原本会产生的构建产物：

* 包含版本号及内置目录内各路径的 `config.h`；
* 库本身，采用 TinyCC 的 `ONE_SOURCE` 构建方式将其编译为单个翻译单元；
* `tcc` 驱动程序，在此仅用于构建下一项，因为支持库的部分代码是用 TinyCC 汇编编写的，只有 TinyCC 能够汇编；
* `libtcc1.a`，即每个由 TinyCC 编译的程序都会链接的编译器支持例程库，由上述驱动程序根据 TinyCC 各自目标平台的对象列表构建，并剔除了仅独立可执行文件或 DLL 才需要的部分。

这些产物、TinyCC 的运行时头文件以及（在 Windows 上的）导入定义文件都会被归集到同一个目录中。打包者可以在 CMake 中将 `K_TCC_LIB_PATH` 设为对应的安装目录。运行时可通过 `K_TCCLIB` 覆盖该设置，而位于编译器二进制文件旁边的 `tcclib` 目录优先级高于配置路径。普通 JIT 程序仅使用内置的 `tccdefs.h` 和 `libtcc1.a`；其所需的少量 C 声明已直接内嵌。显式引入的 C 代码则可以使用额外归集的头文件。

`RunJit` 会禁用默认的头文件和库搜索路径，注册宿主运行时的符号，显式加载内置的支持归档库，重定位生成的编译单元，并通过宿主运行时调用其入口点。系统头文件、SDK 以及平台的动态加载接口在构建 K 本身时即已解析。运行时启动阶段会提供程序参数与资源根目录；销毁阶段则会释放程序的内存区域并恢复宿主的错误处理程序。

<a id="testing"></a>
## 测试

`test/run_tests.py` 和 `samples/run_samples.py` 会通过本后端再次运行每一个程序，并将其输出与相同的预期输出进行比对。基准测试框架也会通过本后端测量每一行 K 基准项，并在单独的表格中报告这些结果。参见 `docs/testing.md`。

TinyCC 为测试生成的 C 代码提供了第三种 C 实现，能够暴露出对特定编译器或 C 库的意外依赖。首次运行就发现了两个运行时缺陷：挂钟时间使用了 C11 的 `timespec_get`，而 TinyCC 的 Windows C 库并未提供该函数，且 glibc 也会对声明支持 C99 的编译器隐藏它；此外，在 TinyCC 所链接的较旧版 Microsoft C 运行时下，浮点数会打印为 `1e+016`，而 C99 要求指数部分为两位数字。这两个缺陷都导致 K 值的文本表示依赖于后端，违背了语言规范的要求。

<a id="follow-up-work"></a>
## 后续工作

尚存的局限性与潜在改进方向，大致按其对项目的影响程度排序。

<a id="included-c"></a>
### 包含的 C 代码

宿主运行时会直接调用重定位后的入口点。被包含的 C 代码中的构造函数和析构函数仍需要接入这条入口/退出路径。其归集的标准头文件别名仅暴露了 K 所使用的 C 声明，因此依赖额外 libc 函数或 SDK 头文件的任意 C 代码都需要显式定义接口。

<a id="threads"></a>
### 线程

JIT 支持 K 工作线程和类型化队列。TinyCC 仍无法在内存中重定位 `SHF_TLS` 节。生成代码通过 `k_jit_tls()` 访问当前线程的数据栈、全局变量指针及入口和返回状态。任务状态和非局部返回通道按声明地址获取宿主 TLS 中独立的零初始化存储。故障处理程序继续使用宿主原生 TLS。

工作线程结束时释放这些存储，包括受控中止的情况。如果主程序退出时还有工作线程，进程会直接结束，避免等待阻塞的队列读取或提前卸载执行中的代码。每个 K 工作线程都在自己的数据栈之外为两层嵌套的原始回调预留空间。外部线程结束时，POSIX 线程键或 Windows FLS 析构函数会释放栈和 TLS 存储。

原生库可能保留回调指针。对于原始导出和已注册的 `atexit` 处理函数，CLI 在 C 运行时正常退出期间保留代码、参数和主线程状态。宿主负责外部线程的清理，系统析构函数无需进入生成代码。宿主在请求系统创建原始线程前就开始计数，包括分离线程。如果退出时仍有工作线程或已接入的外部线程，CLI 会刷新标准输出和错误流并调用 `_Exit`，避免等待锁。需要保证清理、终止处理或输出完成时，应显式等待线程。

通过 `ffi::thread_spawn_raw` 启动的线程会在执行用户代码前将启动计数交给宿主析构函数。动态库自行创建的线程在首次访问 JIT 的 C TLS 或进入 K 回调时登记。同一线程重复回调或先访问 TLS 再回调都只登记一次。正常返回、`pthread_exit` 和 `ExitThread` 都会触发清理，即使线程从未进入 K。强制终止线程可能绕过系统析构函数。

### C 头文件中的 TLS

通过 `--include` 引入的头文件支持 C11 `_Thread_local`、GNU `__thread`，在 Windows 上还支持 `__declspec(thread)`。

```c
static _Thread_local int64_t counter = 40;
static int64_t next_value(void) { return ++counter; }
```

内存后端将完成重定位的初始值保存为模板。每个线程在首次访问时获得独立且满足对齐要求的副本，此后取地址和读写都指向同一副本，直至线程退出。零初始化对象也可继续使用 `K_C_TLS(int64_t, counter)` 和 `*counter()`。

首次求值前必须给出完整定义。不能用 TLS 地址初始化静态指针。访问独立动态库的原生 TLS 时，需要由该库导出在调用线程上读取 TLS 的函数。JIT 不直接导入其他模块的原生 TLS 重定位。

ELF 的 TLS 偏移、Mach-O 的线程局部变量描述符和 Windows 的模块 TLS 索引都需要在当前线程中解析。不能把一次查到的地址缓存后供所有线程共用。JIT 会拒绝直接使用仅有 `extern` 声明的 TLS 对象。

<a id="native-math"></a>
### 原生数学库

内嵌 JIT 会从宿主 C 运行时绑定数学函数，包括 Windows 上的 `log2`。`test/stdlib/stdlib_math.k` 允许跨平台的超越函数计算结果存在细微舍入差异，并在原生后端和 JIT 后端上均可运行，无需 `no-jit` 标记。

<a id="the-sanitizer-profile"></a>
### Sanitizer 配置

在 ASan/UBSan 配置下会跳过 JIT 运行。程序本身并未经过插桩。宿主运行时会在正常返回或 K 退出/中止后释放其内存区域以及生成的栈指针数组，但这条路径尚未在 sanitizer 下经过验证。常规编译路径则具有 sanitizer 测试覆盖。

<a id="backtraces-and-bounds-checking"></a>
### 回溯与边界检查

`config.h` 在全部桌面平台启用了 `CONFIG_RUNMEM_RO 1`（将 RX 可执行代码页与 RW 数据/BSS 页分离，消除 Linux/Windows 上的默认 RWX JIT 内存），并为内存运行模式启用了 `CONFIG_TCC_BACKTRACE`（无需 `bt-exe.o` 或 `bt-log.o`，因此在暂存的 TinyCC 目录中不依赖 Windows SDK 头文件），同时保持边界检查（`CONFIG_TCC_BCHECK`）关闭。在 Windows x64 下，`tccrun.c` 会保存已注册的 VEH 句柄并在最后一个回溯上下文卸载时调用 `RemoveVectoredExceptionHandler` 释放。宿主运行时（`src/jit_runtime.c`）使用指针稳定的开放寻址哈希表保存线程 JIT TLS 槽位，并通过不可逆的 `k_jit_torn_down` 标记防止析构阶段后重复注册。在 `k run --debug` 下，TinyCC 会根据 `#line` 记录内存中的行号与函数表，在 K 运行时检查失败（`k_fail`/`k_panic`）和原生崩溃时均输出 K 源码调用栈回溯，且 K 自身的数据栈缺页/溢出处理程序依然优先执行；普通发布模式 `k run` 不启用 `-bt`，保持零额外开销。

<a id="macos"></a>
### macOS

构建过程遵循 TinyCC 针对各目标平台的对象列表，且 CI 会在三大平台上执行构建，但 macOS 路径尚未在本地实际运行验证。Apple Silicon 是三者中验证最少的一个：它需要 Mach-O 输出，且 JIT 必须向内核请求先可写后可执行的内存。

<a id="compilation-is-not-cached"></a>
### 编译未缓存

每次 JIT 运行都会重新编译生成的程序以及内联运行时辅助函数。运行时的其余部分已经预编译进了 K 中。TinyCC 对内存中的编译结果没有序列化格式，因此实现缓存需要大量工作。
