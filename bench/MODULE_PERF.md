# K 模块端到端性能评测

本轮验收对象是仓库当前保留的功能。测试从 Release 安装布局、公开 CLI、编辑器协议或包 API 进入，测到可校验的产物或应用结果。每条测试记录运行平台、工具链、参数、输入规模、结果校验、原始耗时和峰值 RSS。K 专有契约单独记录运行成本，K/Rust 倍率用于双方共同实现的用例。

## 测试矩阵

| 模块 | 正常路径 | 边界、失败和扩展用例 | Rust 对照 |
|---|---|---|---|
| 前端、导入与语义 | 96 和 768 个同构函数的解析、类型和借用检查 | 未定义符号定位、导入链和宽图、深表达式、泛型特化、变更一个依赖后重查 | rustc 元数据检查；解析阶段用同一 Tree-sitter 运行时分别测两种语法 |
| 优化器与 C 后端 | K 发射 C、空缓存编译链接并执行、已编译二进制运行 | BCE 开关对照、长表达式、循环和内联策略、拷贝数量、阶段耗时、机器代码与二进制尺寸 | rustc fat/薄 LTO；配对运行的输出校验相同 |
| 自举编译器 | 安装的编译器重新发射完整编译器的 C 和头文件 | 阶段间字节一致、全新构建、各阶段的时间和体积、不同宿主 C 编译器 | K 的自举产物和固定点单列 |
| TinyCC | 从源码到执行，两个项目规模 | 首次运行和缓存复用、递归与负例、长运行脚本和原生扩展装载 | 与 K AOT 和 Rust 编译后执行分列，Rust 的编译链接成本单独测量 |
| Apple Silicon 直接后端 | 空 PATH 生成 Mach-O 并运行整数归约 | 优化级别对照、已支持类型和调用、诊断不支持的语法、产物大小 | rustc 生成同一宿主的 Mach-O 和算法 |
| WASI Preview 1 | 相同数值输入，编译 wasm32-wasip1，在同一 Wasmtime 上执行 | 宿主启动与模块执行、预打开路径 I/O、固定栈容量、ABI 拒绝、不同模块规模 | 同一 Wasmtime 和目标，Rust WASI 标准库 |
| 目标运行时、资源所有权 | 64 容量有序通道、协作任务、原生程序启动、分配和结构扫描 | 空队列、满队列背压、取消排空、跨线程唤醒、1/2/4/8 工作线程、峰值 RSS | 同线程 Tokio 有界通道和跨线程 Crossbeam；配对数据结构参考程序 |
| 宿主 OS 与 I/O | 环回 TCP 传输 1/16 MiB、日志文件扫描、文件复制 | 半关闭和异常断开、短读短写、超时、磁盘缓存条件、大文件和多连接 | Tokio TCP、Rust 标准库文件 I/O；字节数及输出摘要对齐 |
| C ABI、FFI 与外部缓冲 | 同一独立编译的 C 函数调用 50 万/800 万次 | 结构体布局、指针回调、跨线程、共享库装卸、DLPack 所有权和释放、失败后回滚 | Rust `extern "C"` 链接同一对象；按载荷和调用边界分列 |
| CLI、格式化、构建与依赖 | 启动、格式化输出、离线本地依赖、冷构建与热复用 | 新建/测试/文档命令、增量构建、内容变化但时间戳相同、缓存冲突、发行包安装与体积 | rustc/rustfmt/Cargo；产品专有命令单独测量 |
| LSP | 真实工程启动并解析定义和悬停 | 大文件、未保存编辑、增量失效、多个工作区、错误诊断、请求取消和 p95 | rust-analyzer，同一 JSON-RPC 请求序列及相同语义位置 |
| DAP | 真实 LLDB 启动、断点、栈帧、局部变量和继续 | 混合 K/C 栈、异常、单步、变量展开、冷启动和长会话 | 同版 LLDB DAP，对 Rust 调试信息查询同样的局部变量 |
| 编辑器集成和语法 | VS Code 客户端契约、真实 Extension Host、两份相同函数规模的 Tree-sitter 解析 | 扩展冷激活、保存触发诊断、并发打开文件、增量高亮及诊断版本一致性 | Rust VS Code 扩展或 rust-analyzer 协议层；同版本 Tree-sitter 运行时 |
| Cordis 图解析与锁定构建 | 8/48 个节点的依赖、版本和内容哈希、带锁构建 | 重复或循环、缺失提供者、冷/热缓存、内容改动、锁回归和路径归一化 | serde_json + SHA-256 同样验证受测依赖子图；完整 Cordis 锁格式和 ABI 单列 |
| Cordis 宿主、诊断与转换 | 静态和原生激活、真实诊断、转换编译和有界 TCP 读 | 热替换、拒绝后保留旧版本、连接排空、慢读/背压、队列容量、取消和故障注入 | 通用 TCP 对照使用 Tokio；Cordis 服务寿命、诊断和转换契约单列 |
| 标准库 | 数值、图、表达式、文本解析、缓存、渲染和日志的 10 组 20 个尺寸 | 错误数据、空批、边界校验、内存增长、不同布局、磁盘与大输入 | 专家级 `-O3`，再按等价输出从多个 Rust 实现、编译器和 LTO 模式中挑选 |
| 序列化 | 定长整数与变长整数的完整帧验证、解码和校验和 | 一、二、三字节长度前缀的交界、不同位宽的变长整数、无前缀、截断及冗余前缀 | 同一 ULEB128 和 ZigZag 格式，比较融合校验和、复用结果缓冲区和每帧分配自有结果 |
| 图形 | GPU 清屏、回读、实际渲染与纹理/计算夹具 | 帧数和分辨率扩展、3D 纹理、同步等待、Metal/D3D12/Vulkan 各测 | 以同一 SDL3/K 原生图形库、同一设备和帧结果对齐 |
| 音频 | 离线 32 路混音、精确输出和播放契约 | 多块长跑、采样率转换、平移、调参、裁剪、实时设备延迟和丢帧 | 同一 C 混音器的 Rust FFI，及受测 PCM 契约的 Rust 原生块混音 |
| 物理 | 64 个刚体、120/720 步、固定时间步和位置摘要 | 碰撞、休眠、查询、录制回放、接触事件、不同线程数的确定性 | 同一 Box3D 构建和场景的 Rust 调用 |
| UI | 每帧 80 个控件、输入事件到绘制命令、原生渲染 | 字体/布局、滚动、编辑、点击、窗口和刷新率 | 同一 Nuklear 构建的布局、输入和命令复制 |
| 发行、文档与评测工具 | Release 构建及安装、站点渲染和链接、基准输入与校验 | 归档解包、磁盘大小、可复现产物、异常输入、Linux/Windows 路径与安装权限 | 对比 Cargo 建置/运行/依赖缓存和交付尺寸；K 文档生成和评测控制器为本项目基础设施 |

## 测量口径

- Apple M6 上使用同一个 Release 安装布局。K 原生对照使用 `-O3 --lto --cpu=native`，仅在专门测试 JIT、调试或直接后端时使用各自的正常选项。
- Rust 基础对照通过 `-C opt-level=3 -C codegen-units=1 -C target-cpu=native -C panic=abort` 编译。按用例对比 fat、thin LTO、替代算法和可用的第二个编译器。构建延迟也测试关闭 LTO 的候选。先对所有候选校验输出并预跑，在独立的正式试次前选定中位耗时最短的候选。无效候选保留诊断。已对齐的原始冻结套件保留单独的分数。 [rustc 代码生成选项](https://doc.rust-lang.org/stable/rustc/codegen-options/)
- 冷构建使用新的缓存目录。热构建复用同一项目和已生成的产物。运行计时覆盖普通进程启动与退出。协议用例验证每一个返回值，图形验证回读像素，原生包验证结果摘要或约定输出。
- 按 K/Rust、Rust/K 的顺序交替运行。默认 2 轮预热和 9 轮正式测量。重型构建、协议和契约用例使用 3 轮正式测量。在小样本中 p95 只是描述性统计。倍率为配对 `Rust 时间 / K 时间` 的几何均值，并附 bootstrap 区间。表中的毫秒数是各自中位数。
- RSS 是受测命令的峰值。运行 Python 或编辑器宿主的多进程用例，RSS 不能代表整个进程树的内存总和。亚毫秒内核应优先看跨规模变化，避免将启动抖动当作算法差异。
- 本机结果限定于真实运行的 Apple Silicon、Metal、WASI 和工具版本。Windows x64、Linux x64/arm64、Intel macOS、不同 GPU 后端和实际音频设备各自需要独立基线。为回归建立预算时，单独比较首次延迟、热路径吞吐和资源使用，使用同一平台的重复结果。

## 复现

通过 `scripts/package_release.py` 从开启原生包和 Cordis 的 Release 构建生成安装布局。模块套件使用同一个安装目录、相应的 CMake 构建目录及固定 Rust 编译器路径。先用同一 Rust 工具链对 `bench/modules/reference/Cargo.toml` 运行 `cargo fetch --locked`，测量阶段按锁文件离线构建。

```sh
python3.12 bench/module_perf.py \
  --install build/perf-modules/install --build build/perf-modules/release \
  --rustc /path/to/rustc --out build/perf-modules/another-run \
  --only compiler,direct,native,runtime,runtime-holdouts,channel-threads,channel-contention,tcp-latency,serialization,wasi,packages,editors,cordis,contracts,extended-contracts,delivery \
  --wasi-clang /path/to/wasi-sdk/bin/clang --wasmtime /path/to/wasmtime \
  --rust-wasi-sysroot /path/to/rust-wasip1-sysroot
```

通过 `npm --prefix vscode run bundle` 生成当前工作树的扩展，再用 `--only editor-host --vscode … --vscode-extensions …` 在隔离的扩展目录复测真实 VS Code。要复测 Rust 对照，在同一扩展目录安装 `rust-lang.rust-analyzer`。`--only portfolio` 使用 `bench/run_bench.py paired --extreme-rust --k-flags='-O3 --lto --cpu=native'` 已通过的 `--frozen` 报告目录，`--challenger-rustc` 可加入第二版 Rust。本轮配对测试为工作树中已变更的 `calc.k` 单独记录了当前源码哈希，沿用历史输入和期望输出。`report.json` 为每条用例保留候选耗时、拒绝原因和正式原始样本。

`--only channel-threads` 将 K 标准库通道与 Crossbeam 配对。两边都由一个独立的生产者线程发送，由主线程逐条检查顺序并确认 EOF。定长整数用例对比每条消息单独 `join` 和每个线程持续执行 `await` 循环。变长记录使用不同的队列容量和起始载荷，接收方逐字节验证。峰值线程数在独立试次测量。单线程用例继续与 Tokio 配对。

`--only channel-contention` 覆盖共享队列及独立队列，每侧各用 1、2、4 或 8 个生产或消费线程。配对包含单槽背压和较宽队列。两边都核对收到的整个消息集合，检测丢失和重复，独立队列再逐条验证顺序。每个消费线程均须读到 EOF 并交回收件记录。

`--only runtime-holdouts` 还比较变长结构体通道。四组用例使用不同容量和起始负载长度。K 通过标准库传递类型化记录，Tokio 传递拥有字节缓冲区的记录。双方都核对顺序、长度和每个字节。

`--only serialization` 从发行版编译器构建 12 组 `from_bytes` 用例。双方逐帧验证并累加解码值，计时包含构建测试输入。K 生成自有数组。Rust 各测试 fat 和 thin LTO，并在正式配对前从融合解码、复用自有缓冲区和每帧新建自有缓冲区三种实现中选出最快者。非法帧在功能测试中验证。

`--only tcp-latency` 让同一组外部客户端分别访问 K 和单线程 Tokio 回显服务。每条消息核对完整字节，记录 p95、p99、吞吐量和原始样本。慢读连接暂停读取并限制接收缓冲区，4 路 3,079 字节的留出用例使用不对齐的消息。线程、描述符和 RSS 峰值在独立试次采集，并将消息数扩大 4 倍验证资源是否随传输时长增长。异步 I/O 功能测试另行覆盖发送缓冲区饱和时的超时和调度进度。

真实音频设备探针使用 Release 构建所选的 SDL 头文件和安装包的链接闭包。以下命令从仓库根目录运行，`SDL_INCLUDE` 指向包含 `SDL3/SDL.h` 的绝对目录。探针播放静音循环，CSV 按时间顺序记录每次回调的耗时及请求和提交的帧数。

```sh
repo="$PWD"
installed="$repo/build/perf-modules/install"
(cd "$installed/pkg/gfx" && cc -std=c11 -O3 -I "$SDL_INCLUDE" \
  "$repo/bench/modules/audio_device.c" @link-cc.rsp -o "$repo/build/audio-device")
build/audio-device 32 15000 48000 build/audio-device.csv
```

在构建机上比较两个包含内置原生库的发行包时，可配置 `-DK_BUILTIN_INSTALLED_ONLY=ON`，使编译器从各自的安装目录解析原生库。用 `k --audio-link cc` 检查链接响应文件和库路径。开发构建的已记录库路径会优先于安装包路径。

## 2026-12-10 实测

Apple M6、32 GiB、macOS 27.2.1 arm64。K 使用开启原生包及 Cordis 的 Release 安装布局。工具链包括 Apple Clang 21.0.0、Rust 1.98.1 与 1.99.1、WASI SDK 25、Wasmtime 29.0.1 和 VS Code 1.150.0。模块套件通过 **100 项**，其中 **64 项**有 Rust 对照、**36 项**验证 K 自有路径。另有 20 项独立的冻结配对复测。原始数据、RSS、p95、候选和失败复测历史在本地 `build/perf-modules/combined-report.json`。

### 模块对照

| 用例 | K 中位数 (ms) | Rust 中位数 (ms) | Rust/K 与 95% 区间 |
|---|---:|---:|---:|
| CLI 启动 | 18.271 | 22.225 | 1.209 [1.174, 1.240] |
| 语义检查，768 个函数 | 22.887 | 78.914 | 3.309 [3.084, 3.573] |
| 冷编译、链接并执行，768 个函数 | 780.072 | 341.001 | 0.425 [0.407, 0.439] |
| 格式化，768 个函数 | 22.035 | 32.169 | 1.471 [1.427, 1.518] |
| Tree-sitter，768 个函数重复解析 | 86.846 | 94.531 | 1.073 [0.991, 1.170] |
| Apple Silicon 直接生成 Mach-O | 23.886 | 92.401 | 3.652 [3.390, 3.868] |
| WASI 归约，800 万项 | 38.533 | 40.288 | 1.045 [1.012, 1.081] |
| WASI 文件复制，8 MiB | 10.190 | 10.970 | 1.063 [1.005, 1.122] |
| C ABI，800 万次禁止内联调用 | 9.171 | 12.104 | 1.339 [1.203, 1.523] |
| 通道逐条 await，25 万项 | 4140.207 | 10.139 | 0.002 [0.002, 0.003] |
| 通道快速路径，25 万项 | 68.453 | 9.541 | 0.145 [0.136, 0.156] |
| 环回 TCP，16 MiB | 151.895 | 13.400 | 0.088 [0.084, 0.093] |
| 本地依赖，冷构建并运行 | 942.727 | 441.665 | 0.452 [0.428, 0.468] |
| 本地依赖，热构建 | 74.315 | 11.078 | 0.141 [0.136, 0.146] |
| LSP，新进程和 48 次查询 | 55.792 | 1504.843 | 26.751 [26.446, 27.020] |
| DAP，断点和 36 条查询 | 443.041 | 398.406 | 0.917 [0.854, 1.006] |
| VS Code，新宿主和 48 次查询 | 1818.722 | 3753.791 | 2.056 [1.985, 2.121] |
| Cordis 依赖图和内容哈希，48 节点 | 12.042 | 11.089 | 0.949 [0.907, 0.987] |
| 图形，160 次 Metal 回读 | 177.905 | 161.246 | 0.930 [0.882, 0.976] |
| 音频，32 路 2048 块 | 66.892 | 9.204 | 0.117 [0.110, 0.125] |
| 物理，64 个刚体 720 步 | 6.787 | 6.748 | 0.986 [0.942, 1.037] |
| UI，900 帧每帧 80 个控件 | 10.120 | 10.571 | 1.006 [0.955, 1.056] |

- 逐条等待改为先试非阻塞操作、在需要时等待容量后，25 万项队列耗时从 4140.207 ms 降到 68.453 ms。领先的 Crossbeam 候选使用额外生产者线程；报告还保留了同线程 Tokio 的校准结果。16 MiB TCP 是本轮另一项明显差距。
- 构建延迟采用最快 Rust 配置。关闭 LTO 后，Rust 在冷编译和冷依赖构建中领先。Apple Silicon 实验后端的单一整数归约仍能更快生成 Mach-O。
- 音频的最佳候选用 Rust 原生按块混音，双方核对量化后的 PCM 样本总和。Rust 调用同一 C 混音器的校准时间约为 65–66 ms，和 K 的 66.892 ms 接近。物理及 UI 使用相同底层引擎，所列大用例的区间覆盖 1。
- WASI 大输入用例使用每个 K 数据栈 32 MiB 的预留。默认 8 MiB 对该尺寸会给出栈溢出诊断，文件摘要也在每次成功复制后单独核对。
- LSP 结果包含进程启动和就绪。本轮协议比较使用小项目，DAP 使用同一 LLDB 版本，Cordis 对照覆盖链式依赖选择、版本条件与 SHA-256 子集。

### K 专属路径

| 用例 | K 中位数 (ms) |
|---|---:|
| K 词法与解析，768 个函数 | 13.694 |
| K 优化并发射 C，768 个函数 | 38.208 |
| K 自举重新发射完整编译器，核对 C 和头文件 | 2281.041 |
| 异步文件 / 通道 / 任务组合器 | 2669.149 / 2821.035 / 3810.052 |
| DLPack 与 C ABI 契约 | 2706.867 |
| 槽池 / 切片池执行模型 | 2.476 / 19.490 |
| TinyCC，源码到输出，768 个函数 | 33.399 |
| WASI 默认容量诊断，800 万项 | 9.266 |
| VS Code，激活、诊断、任务、JIT 和语言服务契约 | 7191.503 |
| Cordis，静态和原生激活 | 410.286 |
| Cordis，热替换、保留旧版本和连接背压 | 7276.081 |
| Cordis，TCP 宿主提供者 | 1572.295 |
| Cordis，源码转换和锁定构建 | 15798.223 |
| Cordis，诊断提供者 | 1677.877 |
| 图形渲染 / 计算 / 纹理 | 138.467 / 133.237 / 138.690 |
| 音频混音 / 错误 | 5.163 / 6.121 |
| 物理世界 / 回放 / 查询 | 9.973 / 5.347 / 3.093 |
| UI 控件 / 绘制 / 编辑 | 4.869 / 165.231 / 5.341 |
| 发行布局 / 归档 | 1770.730 / 2721.624 |
| 文档站构建与链接检查 / 参考示例编译和执行 | 23252.470 / 1307.476 |

发行布局约 48.5 MiB，归档约 22.5 MiB。归档后实际解包并启动编译器。Cordis 夹具包含构建和刻意等待的阶段，适合做契约回归基线。

### 标准库和生成代码

10 类工作负载各跑两个尺寸。按每项配对 95% 区间与 1 的关系计，K 领先 11 项、Rust 领先 2 项、7 项的区间覆盖 1。下表列出每类的大尺寸，完整样本包括 Rust 实现和 LTO 候选。

| 大尺寸用例 | K 中位数 (ms) | Rust 中位数 (ms) | Rust/K 与 95% 区间 |
|---|---:|---:|---:|
| 归约 · 1600 万项 | 37.482 | 38.034 | 1.015 [1.002, 1.030] |
| 表达式求值 · 40 万 | 107.437 | 114.099 | 1.049 [0.994, 1.104] |
| CSR 图 · 50 万节点 | 102.209 | 126.285 | 1.161 [1.081, 1.241] |
| 日志解析 · 200 万行 | 17.825 | 17.248 | 0.974 [0.923, 1.032] |
| 逐行模糊 · 边长 2048 | 16.320 | 16.366 | 1.029 [0.996, 1.066] |
| S 表达式 · 10 万 | 415.709 | 378.062 | 0.955 [0.911, 0.993] |
| LRU · 800 万 | 245.486 | 253.917 | 1.085 [1.022, 1.168] |
| 文件复制 · 8 MiB | 6.008 | 5.978 | 1.032 [0.967, 1.092] |
| 响应序列化 · 40 万 | 148.692 | 167.483 | 1.108 [1.087, 1.128] |
| 词频 · 400 万 | 170.906 | 297.347 | 1.936 [1.833, 2.054] |

冻结套件采用固定的 Rust fat LTO 实现。预先划分的 matched 主集倍率为 **1.046 [1.032, 1.062]**，matched 留出集为 **1.006 [0.983, 1.033]**。这两个统计量沿用冻结套件的分类和权重。

### 本轮覆盖边界

所有保留模块在本机均有端到端样本。测试矩阵中的跨平台和压力扩展用例另行建线，包括真实 Windows/Linux/Intel macOS、Vulkan/D3D12、实时声卡、网络丢包和超过两种规模的并发曲线。本报告给出的倍率限定于本轮输入、平台及通过校验的 Rust 候选。

## 2026-12-11 异步通道复测

在同一台 Apple M6 上固定容量 64，每轮交替运行各实现并核对输出。K 和 Tokio 各测逐条 `await` 以及先尝试非阻塞收发、需要等待时回退到 `await` 的写法。Tokio 使用单线程运行时，Crossbeam 使用独立的生产者线程。Rust 的 fat 和 thin LTO 先跑独立校准，表中是选定配置的 5 轮正式测量中位数，另有 2 轮预热。

| 消息数 | K 逐条 await (ms) | K 非阻塞优先 (ms) | Tokio 逐条 await (ms) | Tokio 非阻塞优先 (ms) | Crossbeam 双线程 (ms) |
|---|---:|---:|---:|---:|---:|
| 25,000 | 340.012 | 7.912 | 12.923 | 12.621 | 3.735 |
| 250,000 | 3445.585 | 62.828 | 99.695 | 98.583 | 11.719 |

- **任务数据栈。** 为了获得足够长的采样窗口，逐条等待的输入增加到 60 万条消息。主线程 2,187 个采样中，1,699 个栈顶为 `munmap`，173 个为 `mmap`，合计约 86%。调用栈将这两处开销定位到通道接收任务的数据栈。非阻塞优先的写法减少创建接收任务的次数，在 25 万条用例中提速约 55 倍。原始记录在 `build/perf-modules/followup-hotspots/channel.sample` 和 `channel-symmetric.json`。
- **TCP 就绪等待。** 768 MiB 环回采样在 `k_net_poll_task_poll` 的调用栈上捕获了线程创建。POSIX 实现为有效的就绪等待任务创建取消管道和工作线程。`net::read_async` 和 `net::write_async` 都先等待就绪，再尝试读写。16 MiB 公测的端到端差距约 11 倍。原始记录在 `build/perf-modules/followup-hotspots/tcp.sample`。

## 2026-12-11 TCP 与构建拆分实验

- **TCP。** 在同一台 Apple M6 的隔离夹具中，固定传输 16 MiB、每次写入 4 KiB、每次读取最多 16 KiB，交替运行 6 轮。K 原路径的中位数为 110.095 ms。显式启用套接字非阻塞模式、保留先等待的顺序时为 109.882 ms。先写再等待为 20.346 ms，先尝试读写再等待为 8.637 ms。同轮 Tokio 为 9.464 ms。原套接字上直接尝试写入的探针超过 5.5 秒，采样显示主线程停在 `send` 内。数据和采样在 `build/perf-modules/first-principles/net/`。
- **构建。** 768 函数用例关闭 LTO 后，冷 `K_HOME` 的 K 为 833.071 ms，同轮 rustc 为 277.552 ms。预先填充 K 的原生运行时对象缓存、为每次测量重新建项目后，K 为 276.276 ms，同轮 rustc 为 268.748 ms。两轮均使用 `-O3`，均执行产物并核对输出。另一个本地依赖夹具的无改动热构建为 49.009 ms，阶段日志同时出现语义检查、优化、C 生成和可执行文件缓存命中。数据在 `build/perf-modules/first-principles/build-cost.json` 和 `build-cost-runtime-warm.json`。

## 性能优化实施计划

先缩短常用 API 触发的高频路径，再回收构建中的重复工作。以下耗时是 Apple M6 固定夹具的**拟定验收目标**。表中的原型值来自隔离实验，验收时从 Release 安装包走应用正常的调用入口。Linux、Windows 和 Intel macOS 使用各自机器上的配对基线。

| 顺序 | 交付 | Apple M6 基线与验收目标 |
|---|---|---|
| 0 | 固化公平对照和回归夹具 | 保存源码、参数、工具和原始样本。复现正式路径与原型的差距 |
| 1A | TCP 非阻塞契约与就绪快路径 | 16 MiB 环回基线 110.1 ms，原型 8.6 ms。正式 API 中位数 ≤15 ms，且 ≤同轮 Tokio 的 1.5 倍 |
| 1B | 通道默认 `await` 路径 | 容量 64、25 万条 `i64` 基线 3445.6 ms，调用端快路径 62.8 ms。正式 API 中位数 ≤100 ms，且 ≤同轮单线程 Tokio 的 1.2 倍 |
| 2A | 热构建提前命中缓存 | 本地依赖夹具基线 49.0 ms，目标 ≤25 ms。命中时语义检查、C 发射和原生编译链接调用数均为零 |
| 2B | 发行包首构建复用原生运行时 | 768 函数、`-O3`、关闭 LTO。冷运行时缓存基线 833.1 ms，预填缓存 276.3 ms。匹配预编译对象的发行配置在空 `K_HOME` 下目标 ≤350 ms |
| 3 | 同采样率混音快路径 | 32 路、2,048 块离线混音基线 66.9 ms。逐样本校验通过后目标 ≤15 ms |
| 4 | 扩展 WASI、编辑器和原生包的性能基线 | 补齐规定输入与平台的基线。沿用已冻结的计算、图形、UI 和物理用例检测回归 |

### 0. 固化基线

- 将 TCP 拆分实验和构建的三个缓存状态接入 `bench/module_perf.py`。构建分别测空 `K_HOME`、运行时热而项目冷、无改动热构建。通道分别测单线程 K/Tokio 和双线程 K/Crossbeam，并记录工作线程数。正式路径与诊断原型共同保留到生产路径验收通过。
- 核对通道消息数量和顺序、TCP 字节数和内容摘要、音频完整输出及构建产物行为。记录耗时、峰值 RSS 和关键事件计数。耗时采用 Release 包测量，映射次数、线程创建、系统调用和阶段计数通过独立诊断运行采集。
- 同一平台的对照固定硬件、工具链、构建参数和输入。先将运行器的通用用例与 macOS 专属依赖解耦。稳定性用例走各目标平台的 CI。性能门槛在固定机器上交替运行 K 和 Rust 采样。每个吞吐用例至少 2 轮预热、9 轮正式测量，报告中位数及配对区间。p95 和 p99 使用长会话内的大量请求测量，记录样本量和并发数。

### 1A. TCP 正常路径

1. 在连接或接入时确立异步套接字的非阻塞模式。验证同步 API 的阻塞语义，处理混用、共享句柄和关闭。先用没有读取方、写缓冲区打满的用例复现原型阻塞，再验证调度器能够推进其他任务。
2. 在 `stdlib/net.k` 先尝试读写，只有遇到 would-block 才登记等待。正确处理短读写、EOF、半关闭、绝对截止时间、取消与唤醒竞争。用每次读写的字节数、就绪等待次数、工作线程和管道创建次数解释耗时变化。
3. 保持协议语义，在 `src/runtime/runtime_os.h` 将需要等待的连接迁到可复用的就绪等待后端。按平台分批落地。用 1、16、128 个连接和快慢两种读取速度测吞吐、p99、线程与句柄峰值，并测试关闭后描述符复用和重复唤醒。线程数由执行器数量约束，取消资源由活跃等待数约束。固定并发量延长传输时，资源峰值应保持稳定。

### 1B. 通道默认路径

1. 先给 `Channel<T>` 普通 `send_async` 和 `recv_async` 建立已就绪时直接完成的实现。保留首次轮询前的取消语义、关闭后排空、容量约束和公平性。分别测就绪、满队列、空队列和多生产者。
2. 为仍需要独立任务数据栈的路径验证有容量上限的区域池。只有在结果转移、清理执行且借用到期后才归还区域。覆盖取消前后、嵌套任务、外部缓冲借用和跨线程。固定并发量持续创建短任务，验证空闲区域计数始终在上限内，RSS 达到稳定区间。稳定地址、保护页和 WASI 的容量行为都纳入回归。
3. 测量 `mmap`/`munmap`、每条消息的分配与复制、上下文切换和滞留内存。在就绪快路径验收通过后，若序列化和小块堆分配占主要成本，再评估具有已证明搬运语义的小值内联存储，并核对现有大小限制与变长值契约。

### 2. 缓存与构建

- 在进入检查和代码生成前验证上次成功构建的输入记录。验证范围包含编译器和工具链身份、目标和参数、实际导入的文件内容、构建配置、原生头文件及链接输入。覆盖内容变更但时间戳相同、增删依赖、并发构建、阶段中断及损坏的缓存记录。以计数确认热命中确实跨过编译阶段。
- 按发布配置分发并校验可复用的运行时对象，从受支持的 Apple Clang 配置开始验证。工具链或输入不匹配时走本机构建路径。对比首构建延迟、归档体积、运行时对象的缓存复用率和构建产物的运行表现。把热构建快速命中与发行运行时预编译作为两个可单独验收的改动。

### 3. 音频

对同采样率、整数步进和连续样本增加按块混音路径。对齐单声道、立体声、循环边界、停止、增益、声像和裁剪的逐样本结果，再测重采样、变速、回调截止时间和长时间播放。支持的真实设备分别建立回调 p99 与丢帧基线。

### 4. 扩展基线

WASI 用默认数据栈测试大文件分块复制，另测长输入归约的峰值线性内存。编辑器分别测新进程、首个成功请求、稳态查询和一次编辑后的响应。计算、C ABI、Cordis、物理、UI、图形和发行路径沿用已验收用例，依据独立复现的回归定位优化点。

### 提交与验收顺序

基线固化后，TCP 与通道分别推进。TCP 非阻塞契约的回归用例先合入，随后独立提交快路径和共享等待后端。通道就绪路径和数据栈复用独立提交。热构建早期命中和发行运行时的交付可独立验证。每个改动同时满足功能回归、资源增长约束和目标夹具的性能门槛后，再更新该模块的基线。macOS 上达到目标后，跨平台任务继续按本机基线验收。

### 实施记录

- **TCP。** POSIX 套接字在创建时设为非阻塞，异步读写先尝试 I/O，同步读写遇到背压时按套接字设置等待。Apple M6 的 Release 配对复测中，16 MiB 环回从 122.389 ms 降到 10.746 ms。JIT、原生和 standalone 跑通短读写、半关闭、写缓冲区饱和、超时、取消和同步异步混用。共享就绪等待及 Windows 的非阻塞路径仍在计划内。
- **通道。** 固定尺寸的类型化接收任务将序列化临时区限制在不挂起的收包尝试内。Apple M6 的 Release 配对复测中，默认 `await` 接收 25 万条从 3536.310 ms 降到 18.113 ms。已有 JIT、原生、standalone、跨线程和 WASI 发射回归通过。
- **留出用例。** `--only runtime-holdouts` 使用容量 1、7、257 的通道，以及不同读写分块、1 路和 4 路连接的 TCP。单线程 Rust 候选包括组合轮询和独立任务调度，保留 fat 和 thin LTO。采用更快的独立任务候选后，Mac 的 25 万条默认通道为 32.466 ms，对照为 12.556 ms，距 1.2 倍的目标仍有差距。容量 257 的两平台留出用例也显示同一差距。四路并发 TCP 在 Mac 上为 10.624/7.947 ms，在 Linux arm64 虚拟环境为 5.298/4.792 ms（K/Tokio）。Linux arm64 的 Release 包已通过异步 I/O、通道和任务组合器功能回归。原始数据在 `build/perf-optimization/final-p0-holdouts/report.json` 和 `build/perf-optimization/linux-arm64/runtime-holdouts/report.json`。
- **混音。** 同步长、整数位置的声音按连续区间混音。本机 32 路离线路径中位数 14.862 ms。逐样本回归包括非居中声像、分数位置、奇数长度循环和跨块尾部。设备回调的 p99 和丢帧率待实机评测。
- **发行运行时。** macOS 包可复用通过工具链计划、预处理源码和对象摘要共同验证的优化运行时对象。已验证默认配置、通用 `-O3` 与匹配 CPU 的 `-O3 --cpu=native`，以及对象损坏和 LTO 构建的本地编译回退。构建的早期命中属于独立改动。
- **后续配对。** 加入短消息内联后，独立 A/B 中常规 25 万条通道用例为 17.459 → 15.744 ms，新留出的 620,129 条、容量 127 用例为 37.688 → 35.020 ms。31、509、4,099 字节的负载区间均覆盖倍率 1。`--only packages` 的空缓存 768 函数用例为 266.352 ms，预热运行时为 223.572 ms。无改动热构建为 65.893 ms，早期命中仍需实现。数据在 `build/perf-optimization/inline-ab/report.json` 和 `build/perf-optimization/inline-bench/report.json`。
- **描述符兼容。** C 运行时套件验证了外部非阻塞描述符返回 would-block，以及 K 创建的套接字按同步 API 的超时等待。兼容修正后，Mac 的 16 MiB TCP 为 12.096/10.138 ms，四路不对齐分块为 11.078/8.737 ms（K/Tokio）。25 万条默认通道为 15.989/6.980 ms，较宽的留出队列仍需优化。重测数据在 `build/perf-optimization/managed-sockets-paired.json`。
- **原生任务栈。** 每线程最多复用一个带保护页的地址区。归还时释放全部数据页，覆盖已回退的栈顶之外的临时数组。macOS 和 Linux arm64 的 C 运行时回归通过。独立配对实验在四组变长返回值中得到 1.034–1.137 倍的提升，两组固定尺寸通道的配对区间均覆盖 1。最新版 47,171 次短字节串返回仍为 628.018/4.070 ms（K/Tokio），生成的 C 显示每次普通 `await` 都为返回值打开独立区域，再复制到调用方。原始数据在 `build/perf-optimization/stack-paired.json` 和 `build/perf-optimization/source-cache-e2e/report.json`。
- **热构建。** macOS 可执行文件缓存使用编译器实际解析的源码与导入关系、包配置、K 编译器身份和本机构建输入。`--stats` 验证命中时语义检查、C 发射和原生编译链接均为零。测试覆盖构建记录损坏、依赖编辑后还原时间戳、删除依赖、重复诊断和并发构建。工具链现在用一次版本探测生成版本和驱动分类。独立 A/B 的热构建从 36.110 ms 降到 24.508 ms。最新发行包两次配对为 26.302 和 27.273 ms，仍高于 25 ms。冷运行时构建曾为 219.180 ms，最新九轮中位数为 430.708 ms，Rust 同轮为 369.819 ms，每轮均验证了发行包对象命中。构建数据在 `build/perf-optimization/{warm-probe-paired,build-final-repeats}.json`。
- **WASI 与模块复测。** 41 组端到端用例通过，包含异步、TCP、C ABI、构建、音频、图形、物理、UI、WASI 和编辑器。默认栈复制 9,437,261 和 32,543,971 字节均通过摘要校验。4,093 字节分块为 119.084/21.809 ms；65,519 字节分块为 36.250/17.175 ms（K/最快 Rust）。K 的公开 `append_file` 会重新打开目标文件，Rust 最快候选复用写入句柄。通过 Wasmtime 的内存增长限制独立测量，100 万项和 800 万项归约的 K 峰值线性内存均为 69,271,552 字节，Rust 分别为 5,111,808 和 33,095,680 字节。数据在 `build/perf-optimization/source-cache-e2e/report.json` 和 `build/perf-optimization/wasi-linear-memory.json`。
- **最新发行包回归。** 缓存与运行时回归、异步 I/O、通道和任务组合均通过。重新测量的 13 组构建与 WASI 用例全部验证了输出或预期诊断。WASI 的两组分块复制为 94.833/18.762 和 33.306/15.464 ms（K/Rust），优化空间仍在。报告位于 `build/perf-optimization/perf-current-wasi-packages/report.json`。

- **可立即完成的任务。** 编译器识别无挂起阶段且无需轮询借用的任务。普通 `await` 和 `.join()` 复用函数调用的返回布局，直接写入调用方结果区。独立九轮 A/B 的四组变长返回分别为 579.296 → 2.799、155.141 → 4.729、16.962 → 7.339 和 433.220 → 2.603 ms。三组固定尺寸通道的配对区间均覆盖 1。与最快 Rust 候选的正式配对中，短字节串和两组大负载为 1.621/1.544、3.668/2.460、6.698/3.830 ms（K/Rust）。JIT、原生、standalone 和实际 Wasmtime 验证了混合返回类型、真实挂起、取消前后的副作用与清理。原始数据在 `build/perf-optimization/task-ready-ab.json` 和 `build/perf-optimization/task-ready-e2e/report.json`。
- **WASI 持久写入。** 标准库提供 `os_writer`，复用同一缓冲的二进制流并在关闭时检查刷新结果。用同一个 Wasm 模块配对比较持久句柄与每块重开，四组输入的配对提升为 1.98–6.87 倍。最快 Rust 候选包含 `BufWriter`。9.4 MB 和 32.5 MB 两组用例分别为 16.644/12.888 和 15.402/15.534 ms（K/Rust）。JIT、原生和 standalone 测试覆盖二进制数据、句柄类型、关闭后使用和截断。macOS、Linux arm64 的 C 运行时测试验证分配失败不会截断旧文件，Linux 另验证设备拒绝写入时的刷新结果。数据在 `build/perf-optimization/stream-writer-ab.json` 和 `build/perf-optimization/stream-writer-final-wasi/report.json`。
- **通道等待对象实验。** 单槽复用原型对五组默认通道提高约 7%–11%，但仍无法排除容量 127 的同步快路径回退，因此生产代码保留当前分配策略。记录在 `build/perf-optimization/channel-waiter-probe/guarded-paired.json`。
- **真实音频设备。** 内置扬声器以 CoreAudio 48 kHz、每周期 1,024 帧播放静音。32 路同采样率、55 路同采样率和 17 路从 44.1 kHz 重采样的 p99 分别为 48.750、76.084 和 128.709 µs。三组共记录 1,736 次 SDL 回调，请求帧与提交帧相等，回调耗时均低于各自请求帧的播放时长，CoreAudio 报告零次处理器过载通知。记录在 `build/perf-optimization/audio-device/`，覆盖本机默认输出设备。
- **发行包端到端复测。** macOS 的全量测试通过，含 TinyCC JIT、两档原生优化、编译器自举和标准库，并记录了现有的 JIT 跳过项。Linux arm64 重新构建发行布局，通过任务组合、异步 I/O、通道和文件流的 JIT 与原生验证。日志在 `build/perf-optimization/stream-writer-full.log` 和 `build/perf-optimization/linux-arm64/task-writer-contracts.log`。
- **POSIX TCP 共享就绪。** 普通异步接入、数字地址连接和读写等待共用一个线程与一对通知描述符。同一套接字的多个等待在一次内核轮询中合并。C 回归覆盖 16 个套接字上的 128 个并发等待、取消后无迟到唤醒、监听器关闭和强制复用原描述符。Apple M6 最终发行包的 24 项运行时配对全部通过输出校验。16 MiB TCP 为 7.614/6.570 ms（K/最快 Tokio），达到目标。1、16、128 路的 K 服务端峰值分别为 7、22、134 个描述符，均为 2 个线程。传输量扩大 4 倍时这两项峰值不变。128 路快读的 p99 为 2.222/1.519 ms，慢读为 3.247/2.860 ms，慢读吞吐为 1,119/1,193 MiB/s。4 路不对齐慢读留出用例的 p99 为 1.646/1.639 ms。数据在 `build/perf-optimization/reactor-final-e2e/report.json`。
- **共享等待的独立 A/B。** 使用相同的回显程序和客户端，对比共享等待前后的 Release 包。128 路快读峰值由 129 个线程、388 个描述符降至 2 个线程、134 个描述符，p99 由 4.498 ms 降至 2.036 ms，吞吐量由 85.0 升至 199.4 MiB/s。128 路慢读吞吐量由 812.1 升至 1,277.8 MiB/s。macOS 全量测试、Linux arm64 的 JIT、原生、standalone 契约，以及 Linux arm64 C 运行时的 ASan/UBSan 测试均通过。数据在 `build/perf-optimization/reactor-echo-ab.json`。
- **类型化发送实验。** 首次轮询先用 `try_send` 的原型将 25 万条、容量 64 的中位数由 14.316 降至 10.425 ms。容量 1 的留出用例由 7.159 升至 7.728 ms，容量 127 和 257 的显式快路径回退约 6%。该策略未合入。数据在 `build/perf-optimization/channel-direct-send/ab.json`。
- **通道引用释放。** 通道表在持锁查找时取得引用，最后一个所有者用原子递减回收通道。未完成的读者可以在句柄移出表后按 FIFO 取走剩余数据。macOS 全量测试、Linux arm64 的 ASan/UBSan 和三种入口回归通过，Wasmtime 验证了 8 项通道契约。两个 Release 版本的独立 A/B 覆盖五种容量和三组显式快路径，配对提升为 1.039–1.196 倍，八组区间均高于 1。最终 Release 的 25 万条默认通道为 13.256/5.757 ms（K/最快 Tokio），显式快路径为 5.969/5.449 ms，容量 257 的默认留出用例为 46.823/14.323 ms。数据在 `build/perf-optimization/channel-refcount-paired.json` 和 `build/perf-optimization/net-channel-final-e2e/report.json`。
- **跨线程通道。** 双方峰值均为 2 个线程。容量 1、64 和 257 的 K/Crossbeam 中位数分别为 104.608/7.161、32.710/8.979 和 96.215/30.554 ms。容量 1 的采样在两条线程上合计捕获 2,225 个以条件变量内核等待为栈顶的样本，说明高频跨线程交接仍有优化空间。记录在 `build/perf-optimization/channel-threads-final/`。
- **构建与 WASI 复测。** 最终 Release 的运行时、构建与 WASI 共 37 组配对或契约测试通过。热构建 23.296 ms，三个编译阶段计数均为零。冷运行时构建 227.616 ms，此轮达到 350 ms 门槛。WASI 的 9.4 MB 小块和 32.5 MB 大块复制为 21.458/16.118 和 19.230/18.980 ms（K/最快 Rust）。Windows x64 交叉编译发现文件流打开模式与宽字符宏不兼容，改用独立的固定模式后成功生成运行时目标文件。
- **Linux arm64 留出平台。** 最终 Release 在虚拟机中通过 27 组配对用例。16 MiB TCP 为 3.203/2.573 ms（K/Tokio）。128 路扩大传输量后，K 峰值仍是 2 个线程和 134 个描述符。快读 p99 为 1.429/0.756 ms，慢读为 5.615/5.847 ms。25 万条默认通道为 13.043/2.735 ms（K/Tokio），容量 64 的双线程通道为 62.978/13.976 ms（K/Crossbeam）。Linux 虚拟机与 macOS 各自配对，分别记录原始结果。数据在 `build/perf-optimization/linux-arm64/net-channel-final-e2e/report.json`。
- **原生任务适配器。** 通道发送在原生操作内预留类型擦除所需的空间。五种容量下的默认通道配对提升为 1.129–1.179 倍。容量 1 的跨线程初测出现回退，反转顺序后的 18 轮复测区间覆盖 1。C 往返用例验证了类型擦除任务的句柄布局、取消和所有权交接。数据在 `build/perf-optimization/native-erasure-final-paired.json` 和 `build/perf-optimization/native-erasure-recheck.json`。
- **变长通道接收。** 509 字节用例的 1,115 个主线程采样中，963 个栈顶位于 `mmap` 或 `munmap`。解码临时区改为一次轮询内的局部存储后，五组变长记录的配对提升为 1.70–2.28 倍，两组整数对照的区间均覆盖 1。直接推进子任务的原型在 4,099 字节用例上回退约 8%，配对区间低于 1。记录在 `build/perf-optimization/native-erasure-final-e2e/channel-packets.sample`、`build/perf-optimization/channel-recv-scratch/paired.json` 和 `build/perf-optimization/child-poll-probe/paired.json`。
- **已构造的变长返回值。** 编译器能确定布局及字节数时，64 KiB 内的结果按实际大小分配。大结果走带保护页的任务栈。两个 Release 的独立 A/B 在 31、509、4,099 和 23,731 字节的起始负载上分别提速 27.96、34.61、9.16 和 2.43 倍。68,023 字节的保护页用例和两组整数用例的配对区间均覆盖 1。优化后 509 字节的采样主要落在消费循环和字节复制。测试覆盖大结果回退、裁剪后读取结果、取消和运行时退出。记录在 `build/perf-optimization/task-result-copy-paired.json` 和 `build/perf-optimization/task-result-copy-macos-e2e/channel-packets.sample`。
- **最终发行包配对。** macOS 通过 44 组、Linux arm64 虚拟机通过 31 组结果校验。macOS 四组变长通道按起始负载 31、509、4,099、68,023 字节，K/最快 Tokio 中位数分别为 5.778/3.057、9.288/6.582、15.409/11.313 和 54.609/22.418 ms。Linux 同四组分别为 3.438/1.446、4.702/5.020、9.574/11.801 和 27.136/23.637 ms。25 万条默认整数通道在 macOS 为 15.403/7.597 ms，Linux 为 12.720/3.160 ms。macOS 本轮热构建为 41.621 ms，编译三个阶段均为零，冷运行时构建为 384.459 ms。macOS 全量、Cordis 14 项、Linux arm64 ASan/UBSan 和 JIT、原生、standalone 回归通过。Wasmtime 执行的两套通道与任务契约验证了 15 项结果。数据在 `build/perf-optimization/task-result-copy-macos-e2e/report.json` 和 `build/perf-optimization/linux-arm64/task-result-copy-e2e/report.json`。

- **通道锁分片。** 每个分片用同一把锁保护句柄查找和队列状态。发送任务在首次轮询查找句柄，需要等待时才持有通道引用。大块同步发送在锁外复制字节。任务释放前等待已经发出的通知结束。C 回归覆盖 130 个并存通道、分片键碰撞、环形队列回绕、首次轮询前取消、句柄移除和并发通知。macOS 全量测试及 Cordis 14 项通过。Linux arm64 的 ASan/UBSan 和 JIT、原生、standalone 契约通过。Wasmtime 验证 15 项契约结果，Windows x64 生成了运行时 COFF 目标文件。
- **通道分片独立 A/B。** macOS 上用同一份源码和相同的优化选项构建两个 Release 产物。默认整数通道在容量 1、7、64、127、257 下的配对提速为 1.052–1.301 倍。25 万条、容量 64 的中位数由 12.173 降至 9.684 ms。双线程容量 1、64、257 的配对提速分别为 1.051、1.479、1.836 倍。31 和 509 字节的变长负载约快 3%，4,099 和 68,023 字节负载的区间均覆盖 1。每组包含 2 轮预热、12 轮交替顺序的正式测量及输出校验。数据在 `build/perf-optimization/channel-buckets-ab/paired.json`。
- **Rust 对照复测。** macOS 44 项和 Linux arm64 虚拟机 31 项通过结果校验。25 万条默认整数通道分别为 9.928/5.858 和 9.662/3.007 ms（K/最快 Tokio）。同规模的显式快路径分别为 5.067/5.678 和 4.060/3.260 ms。Linux 的 509 和 4,099 字节变长负载分别为 3.382/4.174 和 7.067/9.456 ms。双线程容量 1 在 macOS 为 113.983/6.861 ms，在 Linux 为 392.209/46.710 ms（K/Crossbeam）。记录在 `build/perf-optimization/channel-buckets-macos-e2e/report.json` 和 `build/perf-optimization/linux-arm64/channel-buckets-e2e/report.json`。
- **Linux 跨线程留出。** 独立 A/B 中，默认容量 64 的 25 万条整数通道由 11.741 降至 8.711 ms，五组单线程容量均提速。双线程容量 257 的配对倍率为 0.817 [0.764, 0.866]，独立的 standalone 复测为 0.914 [0.838, 0.998]。在分片锁内发出运行时自有通知的实验仍有该回退。记录在 `build/perf-optimization/linux-arm64/channel-buckets-ab/paired.json` 和 `build/perf-optimization/linux-arm64/channel-signal-probe/paired.json`。
- **Linux 自适应锁。** glibc 版使用自适应锁处理短时争用，已知的运行时事件在持锁期间发出通知。独立实验分别验证两项改动，再用最终发行包复测 15 个 A/B 用例。五组单线程默认容量的配对提速为 1.085–1.375 倍。双线程容量 1 和 257 的提速为 1.344 [1.192, 1.543] 和 1.117 [1.025, 1.226] 倍。容量 29、64 和最大变长负载的配对区间覆盖 1。最终的 ASan/UBSan、JIT、原生和 standalone 契约均通过。原始数据在 `build/perf-optimization/linux-arm64/channel-adaptive-isolation/paired.json`、`build/perf-optimization/linux-arm64/channel-adaptive-final-ab/paired.json` 和 `build/perf-optimization/linux-arm64/channel-adaptive-final-e2e/report.json`。
- **Linux 自适应锁 Rust 复测。** 最终发行包的 24 项对照均通过结果校验。默认 25 万条整数通道为 8.815/2.720 ms，显式快路径为 4.066/2.765 ms（K/最快 Tokio）。509 和 4,099 字节变长负载分别为 3.099/3.514 和 6.331/8.571 ms。跨线程容量 1、64、257 分别为 380.306/63.851、58.482/10.253 和 269.261/30.742 ms（K/Crossbeam）。
- **任务唤醒原型。** macOS 单槽双线程采样在两端分别记录到 538 和 553 个阻塞在条件变量上的样本。以原子状态记录通知并先短时自旋的原型，在两组单槽队列以及容量 29、64、257 的留出用例中测到了回退。Linux arm64 的 2,048 次自旋原型在容量 257 的双线程通道上回退约 10%，处理 16 MiB TCP 的配对区间也低于 1。macOS 地址等待原型在两组单槽队列上减少了约 3% 和 6% 的中位耗时。原始配对数据在 `build/perf-optimization/channel-scheduler-probe/screen.json`、`build/perf-optimization/channel-scheduler-probe/macos-address/screen.json` 和 `build/perf-optimization/linux-arm64/channel-scheduler-probe/screen.json`。 [Apple 地址等待 API](https://developer.apple.com/documentation/os/os_sync_wait_on_address)
- **通道任务记录复用。** 已初始化的运行时线程最多缓存一条已完成的发送或就绪等待记录。入缓存前等待通知结束并归还载荷所占内存。运行时释放线程区域时清理缓存。C 回归覆盖带堆载荷的任务取消、读取等待复用该记录、重新成为可类型擦除的发送任务、在线程运行时停止时释放记录。macOS standalone 对照中，单线程默认容量 64 的配对提速为 1.136 [1.105, 1.169] 倍，容量 1、7、127 和四组变长负载均出现提升。原型数据在 `build/perf-optimization/channel-scheduler-probe/macos-cache/screen.json`。
- **任务记录发行包 A/B。** macOS 使用相同源码与 `-O3 --lto --cpu=native` 构建两个发行版本，15 组配对均校验输出。默认 25 万条的中位数由 10.844 降至 9.673 ms，配对提速为 1.106 [1.089, 1.123] 倍。默认容量 1、7、127 与双线程容量 29、64、257 的配对区间均高于 1。跨线程单槽、显式快路径、两组最大变长负载及 16 MiB TCP 的区间均覆盖 1。macOS 全量和 Cordis 14 项均通过，Wasmtime 验证了 15 项通道与任务契约，Windows x64 运行时成功生成 COFF 对象。报告在 `build/perf-optimization/channel-scheduler-probe/ab-cache/screen.json`。
- **Linux 复用验收。** Linux arm64 虚拟机 15 组发行包 A/B 均校验输出。默认 25 万条由 9.029 降至 8.578 ms，配对提速为 1.047 [1.022, 1.069] 倍。容量 29 和 64 的双线程区间涵盖 1，容量 257 提速为 1.130 [1.033, 1.239] 倍。该组没有配对区间低于 1 的用例。C ASan/UBSan、JIT、原生与 standalone 通道、任务和异步 I/O 契约通过。报告在 `build/perf-optimization/linux-arm64/channel-scheduler-probe/ab-cache/screen.json`。
- **最终 Rust 对照与长跑。** macOS 31 项与 Linux arm64 虚拟机 24 项通过结果校验。默认 25 万条分别为 10.142/6.485 与 11.341/3.954 ms（K/最快 Tokio）。macOS 显式快路径为 6.043/6.816 ms。Linux 的 509 和 4,099 字节变长负载分别为 4.617/5.099 与 9.052/11.968 ms。双线程容量 1 分别为 123.567/9.305 与 436.523/95.511 ms（K/Crossbeam）。在 macOS 另外运行了 1,000,003 条双线程单槽消息，逐条核对顺序与最终校验值，观察到的峰值 RSS 为 1,968 KiB。报告在 `build/perf-optimization/channel-scheduler-probe/macos-cache-e2e/report.json`、`build/perf-optimization/linux-arm64/channel-scheduler-probe/linux-cache-e2e/report.json` 和 `build/perf-optimization/channel-scheduler-probe/cache-long.resources`。
- **复用后的采样。** 在 macOS 最终发行包上提高消息数采样默认整数通道。通用任务调度、发送任务体和互斥锁操作分别占 218、214 和 271 个栈顶样本。固定类型的接收尝试及接收任务体分别占 109 和 105 个样本。程序核对了全部输入的最终校验值。记录在 `build/perf-optimization/channel-scheduler-probe/final-channel-release.sample`。
- **热构建工具链复用。** 在默认 Apple 工具链上，构建记录包含原生编译器路径和版本描述。命中前验证当前 SDK 布局、记录校验和、编译器及链接器文件身份和原有构建输入。临时切换 PATH 中的编译器仍会探测新驱动。macOS 12 轮交替配对中，本地依赖工程的热构建由 29.181 降至 13.972 ms，默认 `cc` 为 29.481 → 14.247 ms。113 和 768 函数工程由 35.861 和 41.068 降至 17.707 和 21.359 ms。四项的语义检查、C 发射、原生编译链接和编译器版本探测均为零。回归覆盖损坏的记录、有效校验和下的陈旧编译器身份、依赖内容修改后恢复时间戳、删除依赖和并发命中。配对数据在 `build/perf-optimization/build-steady/paired.json`，阶段报告在同目录。
- **冷构建与 Rust 复测。** 113 和 768 函数的冷构建分别做了 9 轮配对。每轮以空 `K_HOME` 构建，确认命中发行对象并执行程序核对输出，两个规格的配对区间均覆盖 1。768 函数的新版中位数为 178.205 ms。独立模块套件的热构建为 12.906/8.352 ms（K/Cargo），768 函数冷构建为 211.396/160.965 ms（K/rustc），本轮分别达到 25 和 350 ms 的门槛。原始样本在 `build/perf-optimization/build-steady/confirmed/report.json`。
- **跨平台构建验证。** macOS 全量、Cordis 14 项和 Wasmtime 15 项契约通过。Linux arm64 虚拟机的缓存、工具链选择和四项构建端到端测试通过。该机的热构建为 98.761/4.788 ms（K/Cargo），768 函数冷构建为 1578.841/97.482 ms，预热运行时后为 95.300/97.899 ms（K/rustc）。Linux 上两次独立 GCC 运行时编译的预处理结果和 ELF 目标文件均相等，`-###` 计划差异包含随机的临时汇编文件名。本机 GCC 15.2 加入 `-pipe` 后，两次编译计划、预处理结果和 ELF 摘要均相同，ELF 与常规编译产物逐字节相等。记录在 `build/perf-optimization/linux-arm64/build-steady/packages/report.json`、`build/perf-optimization/linux-arm64/build-steady/seed-inputs.log` 和 `build/perf-optimization/linux-arm64/build-steady/seed-pipe.log`。
- **Linux 发行运行时。** Linux 包为系统 GCC 的 `cc` 和 `gcc` 驱动生成 `-O2`、`-O3` 及对应的 `--cpu=native` 记录。匹配依据是 GCC 驱动计划、预处理源码和对象摘要。arm64 包的八份记录共用四个 ELF 文件，压缩归档增加约 353 KiB。arm64 从解包后的发行包进行验证，容器中没有源码树或原构建目录。Ubuntu 22.04 x64 容器也通过了发行包测试。测试覆盖参数矩阵、并发复用，以及系统头文件变化、自定义驱动、LTO、无效记录、计划不匹配和对象损坏时的本地编译。macOS 全量测试及两组 Apple Clang 发行对象命中通过，脚本行覆盖率为 99.96%。
- **Linux 冷构建配对。** arm64 从空 `K_HOME` 构建并执行程序。包含和移除 GCC 对象的包使用同一编译器。三组分别进行 2 轮预热和 9 轮正式配对，每轮确认相应的运行时命中或本地编译。本地依赖、113 函数和 768 函数的中位数分别由 1257.190、1679.251、1643.205 降至 87.334、91.778、91.760 ms。独立的 Rust 对照中，768 函数冷构建为 151.217/157.188 ms（K/rustc）。Linux 热构建本轮为 107.036/5.158 ms（K/Cargo）。原始记录在 `build/perf-optimization/linux-arm64/runtime-seed/paired.json` 和 `build/perf-optimization/linux-arm64/runtime-seed/linux-packages/report.json`。
- **Linux 热构建诊断。** 运行时对象已命中时，Linux 仍对程序执行类型检查、C 发射和链接。arm64 的系统 GNU 链接器可生成构建依赖文件，探针记录了启动对象、链接脚本、解析后的共享库和临时程序对象。原始记录在 `build/perf-optimization/linux-arm64/build-steady/seed-pipe.log` 和 `build/perf-optimization/linux-arm64/runtime-seed/link-dependencies.log`。
- **Linux 可执行文件复用。** 系统 GCC 构建保存实际参与编译的预处理指纹和 GNU ld 的链接输入。热命中校验 K 源码与导入、GCC 的生效选项、头文件解析和链接输入，语义检查、C 发射和原生编译链接均为零。回归覆盖默认驱动、GCC LTO、损坏记录、并发、导入变更、编译器替换和自定义头文件路径。隔离容器中的新增系统头文件以及恢复原时间戳后的 libc 链接脚本更改都使旧记录失效。独立探针确认，新增文件可以改变 `__has_include` 的分支而保持 `gcc -M` 的依赖列表不变。Ubuntu 22.04 x64 的 GNU ld 2.38 将 LTO 分区目标文件列入报告，从记录中排除本次构建的私有临时目标文件后，x64 和 arm64 发行包的回归均通过。记录在 `build/perf-optimization/linux-arm64/warm-cache/{system-inputs,has-include}.log` 和 `build/perf-optimization/linux-x64/runtime-seed/warm-cache-contracts-final.log`。
- **Linux 热构建配对。** arm64 虚拟机上，每组进行 2 轮预热和 9 轮正式配对，逐轮执行产物核对输出。本地依赖与 LTO 的无改动构建从 118.193 降至 21.519 ms。3073 函数和 9 层导入两组留出用例从 73.547、48.578 降至 33.480、22.450 ms。六组热构建的配对提速为 2.191–5.858 倍，三组预编译运行时对象命中的冷构建增加 13.914–17.025 ms。独立 Rust 对照中，本地依赖热构建为 17.211/5.388 ms（K/Cargo），768 函数冷构建为 150.639/146.002 ms（K/rustc）。前一轮为 13.832/4.399 和 147.903/93.243 ms。最新数据在 `build/perf-optimization/linux-arm64/warm-cache/paired-current.json` 和 `build/perf-optimization/linux-arm64/warm-cache/linux-packages-current/report.json`。
- **Linux 改动后重建。** 核对源码指纹与构建记录校验和后才运行独立预处理。ARM64 进程跟踪确认，依赖修改和损坏记录两条路径的独立预处理均从 1 次降至 0 次，无改动命中仍为 1 次。GNU 链接器身份、搜索目录和依赖报告支持合并为一次探测。9 轮配对中，本地依赖、9 层导入和 1283 函数工程的改动重建分别从 63.911、132.937、81.855 ms 降至 49.987、119.612、65.963 ms。三组无改动构建的区间均覆盖持平。两组冷构建分别从 94.846、102.899 降至 88.186、101.199 ms。相对同轮已有发行运行时对象且未启用可执行文件缓存的版本，建立记录仍增加 7.191、10.278 ms。数据在 `build/perf-optimization/linux-arm64/rebuild-cost/{paired,rebuild-traces}.json`。
- **依赖改动的 Rust 对照。** 模块套件在每轮计时前修改本地依赖，构建后执行产物核对新值。Linux arm64 与 macOS 的 K 原生 CPU 加 LTO 配置分别为 114.401 和 123.738 ms，最快的 Cargo 关闭 LTO 配置分别为 51.008 和 97.857 ms。同轮的无改动构建分别为 15.152/4.679 和 13.185/7.943 ms（K/Cargo）。macOS 的 768 函数冷构建为 389.618 ms，高于 350 ms 门槛。原始记录在 `build/perf-optimization/linux-arm64/rebuild-cost/packages/report.json` 和 `build/perf-optimization/macos-rebuild-cost-packages/report.json`。
- **内嵌子任务驱动。** 编译器生成的 `await`、`task_join` 和 `task_select` 由父任务直接轮询内嵌子任务，并转发父任务的唤醒器。macOS arm64 的子任务驱动记录从 96 字节缩为 48 字节。通道测试程序的指令段从 103,972 增至 113,380 字节。C 生命周期测试覆盖重入、有外部借用时的排空、首次轮询前取消和复用。macOS 全量及 Cordis 14 项通过。Linux 异步 I/O、通道和任务组合器通过 JIT、原生与 standalone 契约，两平台的 ASan/UBSan 生命周期测试通过。Wasmtime 核对了 15 项契约，Windows x64 验证到 COFF 对象生成。Linux GCC 全量的 11 个失败在旧版和新版中一致，Clang 全量仍有 4 个格式化和编译调用深度失败。日志在 `build/perf-optimization/channel-native-completion/` 和 `build/perf-optimization/linux-arm64/channel-native-completion/`。
- **内嵌子任务发行包配对。** macOS 与 Linux arm64 各跑 19 组，2 轮预热和 12 轮正式测量，每轮核对结果。默认通道 25 万条分别由 8.707 降至 7.677 ms、由 8.007 降至 7.145 ms，两平台的四组默认整数容量均提速。另以 24 轮复测跨线程、额外容量及四路 TCP。macOS 复测的五组区间均覆盖持平。Linux 复测中跨线程容量 253 和 257 分别提速 1.179 和 1.227 倍，其余区间均覆盖持平，包括首次出现回退的跨线程容量 29 和显式快路径容量 257。独立的 Rust 套件在两平台各通过 24 项结果校验。默认 25 万条在 macOS 为 7.928/6.181 ms，在 Linux arm64 虚拟机为 7.157/2.745 ms（K/最快同线程 Tokio）。配对与 Rust 对照分别位于 `build/perf-optimization/channel-native-completion/` 和 `build/perf-optimization/linux-arm64/channel-native-completion/`。
- **通道等待记录复用成本。** 等待任务解绑并排空已选通知后，在放入缓存前重置下一次操作所需的状态。入队和出队在有等待者时取出通知，堆载荷在接收后释放。C 回归验证有两个活动读者时，复用并丢弃之前已通知的记录不会提前唤醒下一位读者。独立故障复现移除通知标志重置后，该回归会失败。macOS 全量和 Cordis 14 项通过。Linux arm64 上的 JIT、原生及 standalone 契约通过，GCC 全量复现上轮相同的 11 项失败。两平台的 ASan/UBSan 运行时测试通过，Wasmtime 核对 15 项契约，Windows x64 验证到 COFF 对象生成。
- **通道留出复测。** 默认通道 25 万条在 macOS 发行包中从 7.548 降到 7.218 ms，配对提速为 1.051 [1.041, 1.062] 倍。在 Linux arm64 虚拟机从 7.149 降到 6.690 ms，配对提速为 1.079 [1.020, 1.132] 倍。容量 2、7、127 和 251 在两平台也有提升。留出测试覆盖跨线程、变长负载、显式快路径和变长任务结果。最初在取用记录时重置，macOS 容量 3 的短变长消息复测为 0.973 [0.954, 0.992] 倍。改在记录归还时重置后，该用例的 24 轮独立配对为 1.012 [0.996, 1.026] 倍，邻近的起始载荷 2、4、15、17 和 24 字节用例的区间均覆盖或大于 1。容量 251 的长跑从约 100 万条增加到 1,000 万条，两次校验和正确，峰值 RSS 均为 1,933,312 字节。数据在 `build/perf-optimization/channel-waiter-lifecycle/final/` 和 `build/perf-optimization/linux-arm64/channel-waiter-lifecycle/final/`。
- **Linux 波动复核。** 对跨线程容量 1、2、64、16 MiB 环回 TCP 和 270,019 字节起始任务结果进行 24 轮独立配对。首轮出现回退的 90,041 条单槽通道复测为 1.073 [0.980, 1.183] 倍，16 MiB TCP 为 1.001 [0.993, 1.010] 倍。两项区间均覆盖持平。数据在 `build/perf-optimization/linux-arm64/channel-waiter-lifecycle/final/cross-repeat/`。
- **最终发行包 Rust 对照。** macOS 和 Linux arm64 虚拟机各通过 29 项配对校验。容量 64 的 25 万条默认通道分别为 7.161/5.653 ms 和 7.035/3.035 ms（K/最快同线程 Tokio）。同规模显式快路径分别为 4.704/5.602 ms 和 3.864/2.736 ms。双线程容量 64 分别为 21.825/9.075 ms 和 61.654/11.822 ms（K/Crossbeam）。同轮 macOS 无改动热构建为 13.091/8.067 ms，空运行时缓存的 768 函数冷构建为 220.370/168.899 ms，两项达到各自的绝对耗时门槛。样本和日志在 `build/perf-optimization/channel-waiter-lifecycle/final/macos-rust/` 和 `build/perf-optimization/linux-arm64/channel-waiter-lifecycle/final/linux-rust/`。
- **变长布局的短帧前缀。** 完整帧总长度为 1–128 字节时，唯一合法的前缀字节是总长度减一。发行版编译器为变长元素采用这项检查，长帧仍走标准 ULEB128 解码。比较定长与变长夹具的生成 C，确认定长验证走原有路径。筛选阶段的通用候选在 Linux GCC 的 15–17 元素定长帧上复现了吞吐回退，因此快路径按元素布局启用。两平台用 ASan/UBSan 完成 11,158,916 组差分校验。macOS 全量和 Cordis 14 项通过，Linux arm64 的 JIT、原生及 standalone 契约通过，GCC 全量仍是基线的 11 项失败。Linux x64 容器及 Wasmtime 实际执行了序列化契约，并核对了 Wasmtime 的通道和任务结果。Windows x64 验证到 COFF 对象生成。
- **完整帧解码发行包 A/B。** macOS 的 5 元素短变长帧由 2.830 降到 2.417 ms，配对提速为 1.166 [1.150, 1.181] 倍。Linux arm64 虚拟机的 107 元素变长帧由 5.006 降到 4.568 ms，配对提速为 1.089 [1.080, 1.099] 倍。两平台的 8 组定长帧配对区间均覆盖持平，独立 24 轮复测也未复现通用候选在 Linux 上的定长回退。macOS 的 509 元素长变长帧一度测得 0.992 [0.985, 0.999] 倍，另用 24 轮复测该用例、邻近的 503 元素帧及四组整数通道，配对区间均覆盖持平。原始样本在 `build/perf-optimization/serialized-hotpath/selected/` 和 `build/perf-optimization/linux-arm64/serialized-hotpath/selected/`。
- **序列化 Rust 对照。** 两平台各通过 36 项发行包对照校验，包含 12 项新纳入套件的完整帧解码。macOS 的 5 元素变长帧为 2.464/2.179 ms（K/最快 Rust），Linux arm64 的 107 元素变长帧为 4.537/7.422 ms。Linux 的 509 元素变长帧为 11.406/6.677 ms。macOS 默认整数通道为 7.142/5.625 ms，显式快路径为 4.736/5.613 ms（K/最快同线程 Tokio）。同轮 Linux arm64 为 6.731/2.887 ms 和 3.821/2.719 ms。样本和所有候选在 `build/perf-optimization/serialized-hotpath/selected/macos-rust/` 和 `build/perf-optimization/linux-arm64/serialized-hotpath/selected/linux-rust/`。
- **Darwin 通道锁。** 直接替换为原生轻量锁的原型使默认同线程通道提速 1.10–1.14 倍，容量 64 和 257 的跨线程用例配对吞吐却降至基线的 0.62 倍和 0.35–0.40 倍。最终实现先尝试轻量锁，发生争用时同时持有两把锁，发布切换后再释放旧锁。先进入旧路径的等待者在取得旧锁后重新检查状态。桶按 128 字节对齐以降低相邻桶之间的缓存争用。定向 C 回归在旧锁仍被持有时让四位等待者进入，再核对切换期间的串行更新。该回归通过了 64 轮 ThreadSanitizer 测试。 [Apple 锁的使用约束](https://developer.apple.com/documentation/os/os_unfair_lock_lock)
- **Darwin 发行包 A/B 与留出。** 默认通道 25 万条从 7.240 降到 6.861 ms，配对提速为 1.053 [1.035, 1.070] 倍。容量 13 和 191 的独立用例为 1.053 和 1.054 倍。每侧 8 个线程、容量 127 的独立队列从 7.096 降到 6.006 ms，24 轮复测为 1.140 [1.129, 1.151] 倍。高争用的每侧 8 线程共享队列在容量 127 复测为 0.983 [0.971, 0.996] 倍，同样的线程数在容量 173 的留出区间覆盖持平。25 万条双线程容量 64 的复测为 0.976 [0.948, 0.999] 倍，容量 193 和 257 的独立输入及变长任务结果复测区间均覆盖持平。采样中，默认通道的锁开销从 pthread 操作转到桥接函数和轻量锁操作。样本在 `build/perf-optimization/channel-bucket-lock/release/`。
- **并发与 Rust 验收。** macOS 和 Linux arm64 虚拟机各通过 36 项发行包 Rust 对照，含 12 项新增并发队列用例。macOS 默认整数通道的正式配对为 6.878/5.770 ms（K/Tokio），独立 32 轮重新选择两种 LTO 与四种写法中的最快 Tokio 后为 6.849/5.587 ms（1.226 倍）。同轮正式套件的显式快路径为 4.498/5.682 ms。每侧 8 线程、容量 127 的独立队列为 5.932/2.163 ms，共享队列为 32.130/6.022 ms（K/Crossbeam）。Linux arm64 的默认通道为 6.994/2.761 ms。macOS 全量、Cordis 14 项、两平台的 ASan/UBSan 及 Wasmtime 15 项契约通过。Linux x64 容器执行了两种并发拓扑。macOS Intel 和 Windows x64 验证到目标文件生成。Linux GCC 全量仍有基线的 11 项失败。原始数据在 `build/perf-optimization/channel-bucket-lock/release/` 和 `build/perf-optimization/linux-arm64/channel-bucket-lock/release/`。

- **定长验证与通道热路径。** 对无需验证存储值的定长布局，编译器使用负载字节数的整除检查，直接得出元素数。短数据栈写入复用现有的复制函数，通道等待记录在有堆负载时调用 `free`。新增三字节元素的完整帧、截断帧及空帧用例。C 回归覆盖 0–32 字节的数据栈写入，并校验未对齐的源、目的地址和写入边界。macOS 全量、Cordis 14 项及 ASan/UBSan 通过。Wasmtime 和 Linux x64 容器执行了序列化契约。macOS Intel 与 Windows x64 验证到目标文件生成。
- **macOS 发行包 A/B。** 24 轮配对中，默认容量 64 的 25 万条由 6.829 降至 6.577 ms，配对提速为 1.034 [1.017, 1.050] 倍。容量 13、191 分别提速 1.041 和 1.028 倍。三字节元素在五组独立 JIT 输入中提速 1.025–1.127 倍，原生后端五组中有一组区间高于 1。独立复测的三组变长通道负载区间均覆盖 1。起始 4,099 字节的任务结果仍有约 0.9% 的配对回退，邻近的 2,341 和 5,611 字节用例区间覆盖 1。原始数据在 `build/perf-optimization/channel-small-copies/release/`。
- **macOS Rust 对照。** 48 项均通过结果校验。25 万条默认整数通道为 6.765/5.807 ms，显式快路径为 4.259/5.558 ms（K/最快同线程 Tokio）。默认路径每种容量独立挑选两种 LTO、四种写法中的最快候选，再测 32 轮。容量 64 为 6.567/5.630 ms，容量 13 为 9.996/15.119 ms，容量 191 为 16.225/10.808 ms，容量 3 为 5.763/16.119 ms。双线程容量 64 为 24.526/9.867 ms（K/Crossbeam），16 MiB 环回 TCP 为 7.158/5.934 ms（K/Tokio）。样本在 `build/perf-optimization/channel-small-copies/release/macos-rust/report.json` 与 `runtime-gate.json`。
- **Linux arm64 虚拟机 A/B。** 12 组完整帧中，7 组定长帧提速 1.544–1.713 倍。三字节元素的五组独立尺寸在原生后端提速 1.781–3.543 倍，在 JIT 提速 1.047–1.186 倍。24 轮配对中，默认容量 64 的区间覆盖 1。容量 13 和 191 首轮各有一项小幅回退，复测这两组输入、相邻容量和显式快路径，六项区间均覆盖 1。独立复测的起始 2,341 字节任务结果约回退 0.6%。异步 I/O、通道与任务组合器通过 JIT、原生和 standalone 验证，ASan/UBSan 通过，GCC 全量复现基线的 11 项失败。
- **Linux arm64 虚拟机 Rust 对照。** 48 项均通过结果校验。25 万条默认通道为 6.970/2.763 ms，显式快路径为 3.572/2.750 ms（K/最快同线程 Tokio）。509 和 4,099 字节的变长通道为 2.927/3.514 和 6.256/8.583 ms。双线程容量 64 为 55.871/12.479 ms（K/Crossbeam）。16 元素定长帧为 1.174/3.452 ms（K/Rust），32,779 元素定长帧为 9.868/1.888 ms。原始报告在 `build/perf-optimization/linux-arm64/channel-small-copies/release/`。
- **跨线程等待成本。** macOS 独立采样中，双线程单槽用例记录 979 个以条件变量内核等待为栈顶的样本。每侧 8 线程、容量 127 的共享队列记录 2,130 个互斥锁内核等待样本及 851 个条件变量等待样本。筛选在 21 组应用输入上独立测量 5 个候选。把原生事件通知移入桶锁后，共享容量 7、61、127 的吞吐下降。缩短就绪记录的清理路径没有稳定收益。事件复用在双线程容量 1、3 分别提速 1.093 和 1.261 倍，在每侧 2、8 线程的共享单槽队列分别提速 1.401 和 1.279 倍。样本在 `build/perf-optimization/channel-wake-cost/{samples,screen}/`。
- **有界等待事件复用。** Darwin 上由运行时管理的线程缓存至多一个清空标志的空闲事件，与线程运行时区域一并释放。受测双线程单槽的实际事件构造数由 64,007 次降为 2 次，条件变量等待数为约 64,000 次。单线程容量 64 的两版均未申请等待事件。诊断计数与计时分开。复用和并发通知生命周期的定向 ThreadSanitizer 检查通过 32 轮。
- **macOS 发行包配对。** 21 组中 8 组提速，13 组区间覆盖 1。双线程容量 3 从 61.292 降至 48.770 ms。每侧 2 和 8 线程的共享单槽分别从 113.219 降至 81.006 ms、239.235 降至 190.612 ms。14 组独立复测中，双线程容量 2、每侧 2 线程共享单槽分别提速 1.169 和 1.339 倍。双线程容量 64、每侧 3 线程共享容量 5、509 字节变长负载分别得到 0.975、0.990、0.988 的配对倍率。两组默认单线程通道与四路 TCP 的留出区间覆盖 1。原始样本在 `build/perf-optimization/channel-wake-cost/release/`。
- **平台筛选。** Linux arm64 虚拟机以同样方法完成 21 组配对和 14 组留出。跨线程容量 64 的初测提速区间高于 1，留出复测的区间覆盖 1。双侧各 4 线程的共享容量 7 首次测得回退。24 轮独立复测中，原输入和相邻的容量 6 均复现回退，其他 4 组区间覆盖 1。发行实现按平台启用，Linux 继续使用原有的事件分配方式。再对最终包配对 24 轮，包括容量 6、7 在内的六组区间均覆盖 1。筛选与最终数据在 `build/perf-optimization/linux-arm64/channel-wake-cost/{release,final}/`。
- **最终发行包功能验收。** macOS 全量、Cordis 14 项、两平台 ASan/UBSan、Wasmtime 15 项契约及 Linux x64 容器的跨线程通道契约通过。macOS Intel 与 Windows x64 验证到目标文件生成。Linux GCC 全量复现相同的 11 项基线失败。二进制符号核对确认 macOS Intel 构建包含事件缓存，Linux arm64 与 Linux x64 构建中没有该缓存。日志在 `build/perf-optimization/channel-wake-cost/final/` 和 `build/perf-optimization/linux-arm64/channel-wake-cost/final/`。
- **本轮 Rust 对照。** macOS 和 Linux arm64 虚拟机各完成 48 项结果校验。macOS 全套对照期间出现明显宿主负载变化，另排了两组独立校准和 32 轮配对。双线程容量 64 两次为 21.386/9.635 和 23.282/11.293 ms（K/Crossbeam），双线程单槽为 81.578/6.303 和 108.917/8.893 ms。最终包 25 万条默认同线程通道为 7.515/6.143 ms（K/Tokio），宿主有其他 CPU 负载，该轮配对区间覆盖 1。相同宿主负载下，最终包与改动前的 6 组 A/B 复测区间均覆盖 1。原始记录在 `build/perf-optimization/channel-wake-cost/{release,final}/strong-rust.json` 和 `final/final-ab.json`。
- **生成 C 的变体类型身份。** 定长与变长枚举的同一个实例使用共同的变体负载 C 类型。捕获与相对引用比较复用该类型，不同泛型参数仍各自生成。原版在 Clang 严格模式中复现 4 组错误。新版的 4 组在 GCC 和 Clang 的 `-O0`、`-O1`、`-O2` 均编译及执行通过，TinyCC 输出一致。Linux x64 与 Wasmtime 各执行并验证 3 组。Intel macOS 与 Windows x64 验证目标文件生成。终端进度测试使用当前工具链报告的 C 编译器，覆盖 GCC 环境中的真实 PTY 构建。macOS 全量通过，Linux GCC 从 11 项失败降至 4 项。日志在 `build/perf-optimization/gcc-c-identity/macos/` 和 `build/perf-optimization/linux-arm64/gcc-c-identity/linux/`。
- **Linux 编译器栈诊断。** 剩余失败为 10,000 层块的转储与格式化，以及 2,000 层调用链的类型检查、JIT、C 生成。独立原型保留 C 局部变量的块作用域，使 GCC 的调用检查栈帧由 65,936 字节降至 51,104 字节。原型通过 10,000 层块和 512 层调用链，1,200、2,000、3,300 层调用链仍在 718 层报告编译栈不足。原型保留在实验目录。发行包仍沿用兼容 MSVC 的声明生成方式。原始数据在 `build/perf-optimization/linux-arm64/gcc-c-identity/linux/{stack-prologues.txt,scoped/}`。
- **编译器性能复测。** 两平台各完成 15 组发行包 A/B 和 18 项编译器端到端验收。自举编译器发射 C 在 macOS 为 1738.961/1740.620 ms，在 Linux arm64 虚拟机为 1995.942/2004.235 ms（改动前/后），两个配对区间均覆盖 1。macOS 的 96 函数 C 发射初测小幅回退，原输入及三组不同规模的 24 轮复测区间均覆盖 1。768 函数的语义检查在 macOS、Linux 分别为 15.033/50.811、5.703/24.917 ms（K/rustc）。同规模冷编译链接并执行分别为 741.259/353.899、426.793/93.247 ms（K/同轮最快的 rustc 关闭 LTO 候选）。原始记录在 `build/perf-optimization/gcc-c-identity/macos/` 和 `build/perf-optimization/linux-arm64/gcc-c-identity/linux/`。
- **编译器栈空间。** 重载选择在检查被调用函数体前释放临时栈空间。二元表达式分别处理操作数求值和类型适配。块表达式通过轻量分派，避免保留检查其他表达式的栈帧。GCC 的调用检查栈帧由 65,936 降至 2,976 字节。macOS Clang 的表达式入口由 736 降至 512 字节。发行版沿用原来的栈容量与诊断余量。
- **跨平台深度验收。** Linux GCC 全量剩余 4 个失败均已通过。macOS 全量、Cordis 14 项和 Wasmtime 的 15 行输出校验通过。两平台检查了 10,391 层带局部变量的嵌套块，并通过 JIT 执行了 2,117 层调用链及 1,399 层带默认实参的泛型调用链。每次调用有 32 层块时，诊断边界在 macOS 从 1,111 提至 1,346 层，在 Linux 从 192 提至 571 层。Linux 生成 C 对比中，2,048 份已有产物在统一安装路径后逐字节相同，另生成了此前无法生成的调用链产物。原始记录在 `build/perf-optimization/compiler-stack/thin-macos/` 和 `build/perf-optimization/linux-arm64/compiler-stack/thin-linux/`。
- **发行包 A/B 与留出。** 两平台各完成 19 组，覆盖调用链、不同函数数量、异步操作数、泛型与序列化。Linux arm64 虚拟机的 401 层调用链检查从 14.531 降至 11.353 ms，发射 C 从 18.890 降至 15.223 ms。配对提速分别为 1.332 [1.286, 1.383] 和 1.248 [1.226, 1.272] 倍。该机其余 17 组区间覆盖 1。macOS 重名检查初测倍率为 0.975 [0.953, 0.997]，独立 24 轮复测为 1.015 [0.998, 1.031]。同轮两组不同实参和泛型输入在两平台的区间均覆盖 1。两平台的完整自举 C 发射区间也覆盖 1。记录在上述目录的 `paired/report.json` 和 `recheck/report.json`。
- **发行包与 Rust 对照。** 两平台的编译器及构建各通过 23 项端到端校验。768 函数语义检查在 macOS 为 14.967/50.538 ms，在 Linux arm64 虚拟机为 5.713/25.044 ms（K/rustc）。关闭 LTO 的冷构建分别为 397.689/344.633 与 150.545/96.613 ms。预热运行时缓存后，两平台的配对区间均覆盖 1。无改动的依赖项目热构建分别为 13.263/8.239 和 13.806/4.368 ms（K/Cargo），K 的三个编译阶段均为零。macOS 热构建满足 25 ms 门槛，冷构建本轮超过 350 ms。记录在上述目录的 `rust/report.json`。
- **跨线程等待后端筛选。** 两个平台各测 21 组输入，记录墙钟时间、CPU 时间、峰值 RSS 和自愿上下文切换。条件变量加原子标志在 macOS 单槽用例的区间覆盖 1，384 次短轮询在同一用例的配对倍率为 0.771 [0.693, 0.868]。绕过条件变量后，按地址等待与 Dispatch 信号量分别在 macOS 的 11 和 13 组提速，其余区间覆盖 1。信号量原型的单槽中位数从 87.046 降至 70.541 ms。Linux arm64 的按地址等待在容量 29 的双线程队列和容量 7 的共享队列测得回退。原始数据在 `build/perf-optimization/{channel-event-latch,linux-arm64/channel-event-latch}/screen/`。
- **Darwin 托管等待。** 单驱动线程的任务事件用一个原子字记录通知和停泊状态。停泊期间只有首条通知给 Dispatch 信号量发信号。超时和发信号发生竞争时，驱动线程会消费本次信号后再复用事件。ThreadSanitizer 和 ASan/UBSan 各通过了 4,096 轮定时等待与信号竞争，另核对事件复用和通道通知生命周期。macOS 和 Linux arm64 GCC 全量、Cordis 14 项、Wasmtime 15 行输出及 Linux x64 通道契约通过。Intel macOS 13.3 目标和 Windows x64 均链接成功，运行待对应宿主验收。 [Dispatch 信号量文档](https://developer.apple.com/documentation/dispatch/dispatch-semaphore)
- **Darwin 发行包 A/B。** 21 组中 13 组提速，8 组区间覆盖 1。双线程容量 1、32,009 条消息由 93.160 降至 75.006 ms，配对提速 1.241 [1.196, 1.289] 倍，CPU 时间中位数由 91.703 降至 72.491 ms。每侧 8 线程的独立单槽队列由 274.245 降至 164.802 ms。13 组留出中 8 组提速，容量 2、5、47 的双线程配对倍率分别为 1.261、1.366、1.095。留出中的四路 TCP 初测倍率为 0.937 [0.875, 0.985]，原输入的独立 24 轮复测为 1.016 [0.985, 1.045]，另三组四路输入与单路输入均覆盖 1。关闭 LTO、改用 `-O2` 后，三组跨线程留出仍提速 1.172–1.216 倍，同线程及四路 TCP 区间覆盖 1。数据在 `build/perf-optimization/channel-event-latch/release-macos/`。
- **Darwin Rust 对照与长跑。** 通道、TCP、C ABI、任务和序列化共 55 项端到端对照校验通过。另用 Rust 1.98.1、1.99.1 的 fat 和 thin LTO 为 7 组选定最快候选，再正式配对 32 轮。默认单线程 25 万条为 6.867/5.876 ms（K/Tokio），本轮达到 1.2 倍门槛。双线程容量 1 和 64 分别为 73.600/6.512 和 22.132/10.282 ms（K/Crossbeam）。32 万和 100 万条单槽长跑逐条核对顺序及最终校验和，峰值 RSS 均为 1,966,080 字节。100 万条的独立诊断中，改动前后的非自愿上下文切换约为 201 万和 200.7 万次。原始记录在上述目录的 `rust/`、`strong-rust.json` 和 `long-*.resources`。
- **音频声道累加。** 混音块先用一个缓冲累加居中单声道。立体声或两耳增益不同的声部首次出现时复制已有累加值，此后按声部槽位顺序分别累加。最后统一限幅并交错输出。分离声道后的第一版在部分混合重采样留出中慢 1%–3%。复用单声道的插值结果后，macOS 的四组同类复测提速 1.047–1.072 倍。候选和开发路径诊断保留在 `build/perf-optimization/audio-lanes/` 和 `build/perf-optimization/linux-arm64/audio-lanes/`。
- **音频正确性。** macOS Clang 和 Linux arm64 GCC 各用 19 组输入逐字节比较了 25,777,178 个 `f32` 输出样本。覆盖居中与非居中单声道、非对齐输出、立体声、极短循环、次正规数、重采样、实时调参和播放结束状态。两平台的 ASan/UBSan 各重复相同的差分校验。最终发行包通过 macOS 和 Linux arm64 GCC 全量、SDL dummy 回调契约以及 macOS Cordis 14 项。Intel macOS 13.3 与 Windows x64 已生成混音器目标文件。
- **音频发行包 A/B。** 两组使用相同的编译器二进制，并核对各自安装目录中的音频静态库路径。macOS 的 32 路、2,048 块从 13.967 降至 8.018 ms，配对提速 1.734 [1.718, 1.750] 倍，满足 15 ms 门槛。独立一轮为 14.275/8.331 ms。Linux arm64 虚拟机从 15.614 降至 7.909 ms，配对提速 1.891 [1.825, 1.957] 倍。主矩阵在 macOS 为 10 组提速，在 Linux 为 9 组提速、1 组区间覆盖 1。四组独立重采样用例在 Linux 提速 1.077–1.093 倍。数据在上述目录的 `release-paired.json` 和 `resample-recheck.json`。
- **音频 Rust 对照。** macOS 在 Rust 1.98.1、1.99.1 的原生混音和 C 互操作候选及两种 LTO 配置中择优后，独立配对 32 轮。2,048 块的 K 和最快候选为 8.109/6.069 ms。两版 Rust 的原生包套件各通过 8 项校验。Linux arm64 虚拟机在相同输入下为 7.850/3.617 ms（K/Rust），通过音频、物理和 UI 的 6 项对照。虚拟机无法打开 GPU，图形两项仍需实机验收。原始记录在上述目录的 `final-native-reference/` 和 `final-strong-rust.json`。
- **真实音频设备。** Mac mini 扬声器使用 CoreAudio 的 48 kHz、1,024 帧周期。17 路 44.1 kHz 重采样、32 路和 55 路同采样率三组的回调 p99 分别由 114.000 降至 108.583、41.500 降至 34.666、51.750 降至 46.792 µs。最终版共记录 1,735 次回调，未观察到迟到回调、帧提交不完整或 CoreAudio 过载通知。逐回调 CSV 和汇总位于 `build/perf-optimization/audio-lanes/device-report.json` 所列路径。
- **macOS 子进程启动。** 工具链探测、预处理、编译链接及其他满足条件的进程启动通过 Darwin 的 `posix_spawnp` 设置重定向和进程组。指定工作目录、使用子进程专属 PATH 或原生启动失败时使用 `fork` 与 `execvp`。Linux x64 容器的 `posix_spawnp` 对无解释器行的脚本返回子进程状态 127，`execvp` 可通过 shell 正常执行。因此 Linux 保留 `fork` 与 `execvp`。回归实际验证标准输入、两路输出、环境、进程组取消、无解释器行的脚本及不存在的程序。
- **macOS 冷构建拆分。** 113、768 和 2,053 函数及序列化示例各进行 2 轮预热和 16 轮配对。每轮使用空 `K_HOME`，K 确认命中发行运行时对象并执行两次核对输出。三种函数规模的构建耗时分别由 154.216、159.327、168.855 降至 124.585、129.074、140.094 ms，示例由 291.985 降至 263.322 ms。Rust 1.98.1 与 1.99.1 各筛选关闭 LTO、薄 LTO 和胖 LTO 配置。768 函数构建含首次执行为 296.328/268.422 ms（K/最快 Rust），本轮达到 350 ms 门槛。2,053 函数为 308.744/321.124 ms，配对倍率 1.044 [1.034, 1.054]。这两组的 K 与 Rust 首次执行均约为 167–172 ms，再次执行约为 3.5–4.0 ms。原始记录在 `build/perf-optimization/cold-link/macos-paired/paired.json`。
- **最终发行包验证。** macOS arm64 和 Linux arm64 GCC 的全量测试及同平台的 ASan/UBSan 检查均通过。macOS Cordis 14 项、Linux 发行运行时种子的命中和失效测试、Linux x64 容器的 C 运行时套件也通过。Linux arm64 虚拟机缺少 GPU，相关用例跳过。日志位于 `build/perf-optimization/cold-link/` 和 `build/perf-optimization/linux-arm64/cold-link/`。
- **最终包独立冷构建复测。** 768 和 2,053 函数各预热 2 轮并配对 12 轮，重新筛选此前最快的关闭 LTO 配置。768 函数的 K 构建由 170.287 降至 138.497 ms，同轮 Rust 为 97.804 ms。构建加首次运行为 307.810/270.133 ms（K/Rust），再一次达到 350 ms 门槛。2,053 函数的构建加首次运行为 318.255/328.196 ms，Rust/K 的配对倍率为 1.040 [1.023, 1.058]。记录在 `build/perf-optimization/cold-link/macos-final-confirm/paired.json`。
- **跨线程等待筛选。** macOS 对 12 组输入比较了登记唤醒前轮询、互斥锁策略和通知拆分。32,009 条单槽消息的原路径约 70 ms，记录到约 64,000 次非自愿上下文切换。8,192 次轮询在独立测量中将切换数降到约 27,600，墙钟耗时由 69.990 升至 92.110 ms，CPU 中位时间由 68.390 升至 144.970 ms。容量 64 和 257 的两线程队列也出现回退。直接使用轻量锁在容量 127 的共享队列提速约 1.135 倍，容量 64 的双线程队列耗时由 22.790 升至 42.460 ms。筛选样本包含耗时、CPU 时间、上下文切换和峰值 RSS，位于 `build/perf-optimization/channel-before-park/{screen,long,notification}.json`。
- **跨线程测试扩展。** 使用同一 Crossbeam 调用路径对照逐条 `join` 与每个工作线程内持续 `await` 的整数发送及接收。三个新变长记录分别使用容量 1、7、89，起始载荷 3、127、4,099 字节。双方逐条验证顺序、长度、每个字节和 EOF。macOS 基线的 42 项端到端配对通过。32,009 条单槽整数消息两种写法为 69.975 和 70.400 ms，同轮最快 Crossbeam 为 6.226 和 6.459 ms。数据位于 `build/perf-optimization/channel-before-park/actual-macos/report.json`。
- **缓存事件直接登记。** macOS 的任务驱动在确认有同类型的空闲事件时直接登记唤醒。需要创建事件时先探测任务是否可以停泊。定向 C 回归验证缓存命中仅登记一次、通用事件不会被托管任务取走、唤醒后可复用及并发通知生命期。恢复旧探测逻辑时定向回归失败。ASan/UBSan、ThreadSanitizer、macOS 和 Linux arm64 最终发行包全量、Cordis 14 项、Wasmtime 契约及 Linux x64 跨线程程序均通过。Intel macOS 13.3 和 Windows x64 已完成链接验证。
- **macOS 发行包配对。** 同一份夹具由两个发行包以 `-O3 --lto --cpu=native` 构建。主矩阵、独立容量及线程拓扑留出、持续异步流和变长记录共 31 组。各组预热 2 轮，交替运行并核对 16 轮正式样本。5 组提速，26 组区间覆盖 1。单槽双线程的中位数由 69.682 降到 68.964 ms。173,009 条、容量 5 的留出由 87.276 降至 84.410 ms，配对倍率 1.033 [1.018, 1.051]。容量 89 的跨线程变长记录由 22.778 降至 22.477 ms。数据在 `build/perf-optimization/channel-before-park/release-{core,holdout,streams}.json`。
- **最终 Rust 对照。** macOS 和 Linux arm64 虚拟机各通过 42 项结果校验。单槽双线程整数的逐条调用分别为 70.580/6.564 和 339.748/13.771 ms（K/最快受测 Crossbeam），两边均观测到两个线程。macOS 容量 64 的持续异步循环为 18.957/9.900 ms，起始载荷 4,099 字节的跨线程记录在 macOS 与 Linux 分别为 22.470/15.730 和 12.511/16.844 ms。默认同线程 25 万整数分别为 6.871/5.715 和 7.131/2.957 ms（K/最快受测 Tokio）。Linux 共享条件变量属性的筛选中，12 组有 11 组区间覆盖 1，容量 257 的双线程配对倍率为 0.961 [0.932, 0.984]。原始记录在 `build/perf-optimization/channel-before-park/final-macos/report.json` 及 `build/perf-optimization/linux-arm64/channel-before-park/{final-linux/report.json,attrs.json}`。
- **Windows TCP 就绪等待。** Winsock TCP 套接字建立时配置非阻塞模式。同步读写继续按套接字超时等待。异步接入和读写在需要等待时进入共用的就绪队列，由一个线程用 `WSAPoll` 等待，使用一对回环套接字唤醒该线程。同一套接字的等待合并到同一个轮询项，关闭时延迟回收仍在使用的系统套接字。回归覆盖启动失败清理、16 个连接上的 128 项等待、取消后无迟到通知、旧句柄与槽位复用、监听器关闭唤醒同步接入、部分写入、半关闭和独立读写超时。Windows x64 运行时套件在 Wine 6 和 Wine 9 通过，K 编译生成的异步 TCP 契约在 Wine 6 完成 11 行输出校验。macOS 与 Linux arm64 发行包全量通过，WASI 在 Wasmtime 核对了五个网络调用的失败返回值。日志在 `build/perf-optimization/windows-tcp/` 及 `build/perf-optimization/linux-arm64/windows-tcp/`。
- **Windows x64 兼容环境配对。** Wine 6 上的五组环回传输包含进程启动并校验结果。每组预热 2 轮，正式配对 9 轮。K 新旧版使用同一份程序，Rust 标准库候选按用例筛选 fat 和 thin LTO。16 MiB 传输的旧 K、新 K 和 Rust 中位数分别为 8,195.699、152.067、99.054 ms。四路不对齐分块分别为 4,920.624、183.750、77.333 ms。128 路快读回显中，新 K 和 Rust 为 40.2 和 105.6 MiB/s，旧 K 在两次尝试中均未完整回显。新 K 与 Rust 的服务端线程峰值分别为 2 和 129。新 K 的传输量增至四倍时，线程数和 Linux 宿主文件描述符峰值保持稳定。Wine 的 Windows 句柄计数返回零。Tokio 两种 LTO 产物在 Wine 9 校验通过，Wine 6 缺少它依赖的接口，Wine 9 中旧版和新版 K 的基准产物均触发转译器启动错误。Windows 原生环境的 K/Tokio 对照仍待执行。原始记录在 `build/perf-optimization/windows-tcp/wine-pairs.json`。
- **回显与 macOS 回归复测。** Wine 6 的七组新 K/Rust 回显配对全部逐字节通过。128 路慢读为 421.5/512.0 MiB/s，p99 为 14.438/7.326 ms（K/Rust）。一路和四路慢读的 K 领先约 1%。macOS 复测同样的 12 项传输与回显矩阵，均通过结果校验。16 MiB 耗时为 8.329/8.145 ms（K/Tokio）。新旧 K 的 128 路快读另独立配对 32 轮，分别为 48.186/48.447 ms，旧版/新版配对倍率为 0.997 [0.980, 1.014]。原始记录在 `build/perf-optimization/windows-tcp/{posix-pairs,posix-echo-repeat}.json`。
- **接收合并和等待事件筛选。** 将接收缓冲保留到原生轮询完成时，macOS 单槽双线程中位数从 67.400 升至 366.900 ms。同线程默认通道从 7.630 升至 65.540 ms。改用原生等待记录携带消息后，两个共享队列用例提速约 4%，同轮默认通道和变长记录仍出现回退。Linux arm64 的共享等待事件缓存原型在容量 7 的共享队列上以 0.809 [0.721, 0.892] 的配对倍率回退。这三种方案均从候选实现中移除。原始数据在 `build/perf-optimization/channel-recv-poll/` 和 `build/perf-optimization/linux-arm64/channel-event-cache/`。
- **等待任务在完成轮询时解除登记。** 已就绪或关闭的通道等待任务在原有锁内解除登记，随后归还其通道引用。终态清理继续等已选中的通知回调返回。定向测试在发布线程已进入通知回调时完成轮询，再验证清理必须等待回调返回。恢复旧实现会触发这项断言。macOS 初筛覆盖 31 组输入。容量 64 的 25 万条双线程消息配对倍率为 1.036 [1.007, 1.066]，容量 127 的持续异步收发为 1.077 [1.032, 1.129]，单槽区间覆盖 1。数据在 `build/perf-optimization/channel-ready-detach/{core,holdout,streams}.json`。
- **通道发行包端到端验证。** macOS 与 Linux arm64 在隔离的生成目录中分别通过发行包全量和 ASan/UBSan。macOS 还通过通知竞态 ThreadSanitizer 和 12 项 Cordis 测试。Wasmtime 验证通道和任务擦除契约，Linux x64 容器和 Windows x64 Wine 环境各通过实际跨线程程序的输出校验，Intel macOS 完成链接。日志在 `build/perf-optimization/channel-ready-detach/` 及 `build/perf-optimization/linux-arm64/channel-ready-detach/`。
- **通道发行包与 Rust 配对。** macOS 与 Linux arm64 各完成 31 组，包含主矩阵、不同容量和线程拓扑的留出，以及持续异步和变长记录。沿用已优化的 Rust fat 和 thin LTO 产物，按每组输入重新筛选最快对照。每组预热 2 轮、配对 12 轮。macOS 的三对线程、容量 13 共享队列由 31.928 降至 29.449 ms，同轮最快 Crossbeam 为 4.336 ms。Linux arm64 的双线程容量 257 由 104.750 降至 98.285 ms，同轮 Crossbeam 为 22.915 ms。macOS 两对线程的共享单槽和 Linux 容量 47 的配对初测出现回退，各自独立复测 32 轮的区间均覆盖 1，邻近输入同样覆盖 1。Linux 共享单槽初测的提速和 macOS 容量 127 持续异步收发初筛的提速，在独立复测中区间也覆盖 1。两个平台的双线程单槽逐条调用仍落后于 Crossbeam。macOS 长跑在 320,007 和 1,000,003 条消息下均逐条核对顺序及校验和，新版峰值 RSS 均为 1,966,080 字节。原始记录在上述两目录的 `release-*.json`、`confirm.json` 和 macOS 的 `long-*.rusage`。
- **WASI 短行输出。** 编译器将可静态限定大小的标量与字节字符串字面量拼入 C 局部缓冲，按原顺序求值并一次写出整行。归约夹具的生成结果从两条数据栈降为一条。新增回归在固定内存预算内验证极值、内嵌零字节和求值顺序，另验证参数求值失败时保留已完成的输出。旧版在同一预算中触发了增长限制。
- **WASI 线性内存与 Rust 对照。** 10 组配对包含不同规模及栈配置的归约、双数组和短日志，逐字节校验输出。每组预热 2 轮、配对 12 轮，独立筛选 Rust 的 fat、thin 和关闭 LTO 三种配置。默认配置的 100 万项归约峰值为 18.06 → 10.06 MiB。32 MiB 栈配置的 800 万项归约为 66.06 → 34.06 MiB，最快 Rust 为 31.56 MiB。同轮执行时间为 29.016/32.060 ms（K/Rust），配对倍率为 1.117 [1.099, 1.140]。310,019 项双数组的峰值为 26.06 → 18.06 MiB，执行时间为 5.887/5.798 ms。4,093 行短日志的峰值为 10.06 → 2.06 MiB，K 新旧耗时的配对区间覆盖 1。常规 WASI 套件另通过 9 项，包括分块文件复制和超限诊断。原始记录在 `build/perf-optimization/wasi-reservations/paired.json` 和 `candidate-wasi/report.json`。
- **WASI 独立复测和发行包验证。** 4 组用例各独立配对 32 轮，新旧 K 的耗时区间均覆盖 1。800 万项归约与最快受测 Rust 的配对倍率为 1.095 [1.064, 1.124]。WASI C ABI、Wasmtime 命令目标及 macOS 与 Linux arm64 的隔离发行包全量测试通过。更新后的自举快照与 macOS 两代输出及 Linux 发行编译器的生成结果逐字节一致。同一边界程序的 WASI C 在 macOS 和 Linux 上一致，最终 macOS 发行包复现了全部 10 个用于测量的 Wasm 文件。记录在 `build/perf-optimization/wasi-reservations/` 及 `build/perf-optimization/linux-arm64/wasi-reservations/`。
- **WASI 按栈检查增长。** 生成代码和内部追加操作使用目标数据栈的基址和实际容量检查写入，兼容尚未回写的缓存栈顶。Wasmtime 边界回归覆盖借用缓冲追加、64 KiB 刚好用尽后的零长度追加和超限，以及宿主内存受限时相邻两条栈分别获配 2 MiB 与 1 MiB。最终 macOS 发行包重建的 14 个 Wasm 文件均与受测候选的标准段一致，并通过输出校验。
- **WASI 增长检查配对筛选。** 14 组覆盖六种归约配置、双数组、短日志、打包记录和变长字节追加。4 组配对区间高于 1，10 组区间覆盖 1，K 各版本峰值线性内存一致。800 万项归约由 35.505 降至 34.285 ms，双数组留出由 8.639 降至 7.816 ms。合并定长写入检查的实验在 12 组中生成相同的 Wasm 指令，另两组的配对区间覆盖 1。最终保留按栈检查。记录在 `build/perf-optimization/wasi-growth-checks/{matrix,final-artifacts}.json`。
- **WASI 最终包独立配对。** 5 组各预热 2 轮、配对 32 轮，先重新筛选 Rust 的关闭、薄和胖 LTO。800 万项归约由 38.370 降至 37.058 ms，最快 Rust 为 41.832 ms，Rust/K 配对倍率为 1.125 [1.107, 1.143]，K 和 Rust 的峰值线性内存分别为 34.06 和 31.56 MiB。310,019 项双数组由 9.127 降至 8.460 ms，最快 Rust 为 8.812 ms，配对倍率为 1.033 [1.008, 1.065]。打包记录与变长追加的新旧 K 配对区间覆盖 1。记录在 `build/perf-optimization/wasi-growth-checks/confirm.json`。
- **WASI 发行包性能套件。** 9 项均通过，包括默认栈溢出诊断及预打开目录中的文件内容校验。9,437,261 字节按 4,093 字节分块复制为 23.407/18.803 ms（K/最快 Rust），Rust/K 配对倍率为 0.822 [0.773, 0.880]。32,543,971 字节按 65,519 字节分块时，两者区间覆盖 1。记录在 `build/perf-optimization/wasi-growth-checks/final-wasi-perf/report.json`。
- **发行包回归。** macOS arm64 和 Linux arm64 的发行包通过各自的全量测试。Linux 虚拟机缺少 GPU 和 Clang，跳过相应检查。两平台的自举输出与仓库快照一致，打包记录夹具生成的 WASI C 逐字节一致。WASI 头文件 ABI 和 Wasmtime 契约在 macOS 上通过。日志位于 `build/perf-optimization/wasi-growth-checks/` 和 `build/perf-optimization/linux-arm64/wasi-growth-checks/`。
- **跨线程登记后退避。** macOS 的 18 组配对覆盖逐条调用、持续异步、多线程拓扑、变长消息和 TCP 对照。混合短轮询与调度让步在持续异步单槽用例由 73.060 降至 60.650 ms，在逐条调用单槽由 86.690 升至 95.355 ms，非自愿上下文切换由约 66,700 降至 37,100 次。容量 13 的持续异步用例耗时从 37.8 升至 58.5 ms。五个候选各有 6–11 组回退。发行实现沿用原等待策略，原始记录在 `build/perf-optimization/channel-registered-backoff/{core,streams}.json`。
- **二进制写入缓冲。** 写入句柄预留 64 KiB 并随句柄释放，读取句柄继续只分配记录。分配在创建或截断文件前完成，关闭仍报告刷新结果。16、32 和 64 KiB 的筛选覆盖 macOS 原生和 WASI 的小块、非对齐块及大块。Rust 对照独立筛选三种 LTO 与四种写法，包括 32 和 128 KiB `BufWriter`。直接读入数据栈的原型未在各尺寸稳定提速，保留写入批量化。8 组留出各配对 24 轮，6 组提速，其余 2 组的区间覆盖 1。记录在 `build/perf-optimization/stream-reader-direct/{select,confirm}.json`。
- **WASI 写入调用与内存。** 9,437,261 字节按 4,093 字节分块时，宿主文件写入由 2,306 次降至 271 次。7,753,919 字节按 1,441 字节分块由 5,381 次降至 233 次。65,519 字节分块时两版均为 497 次。三组均核对实际写入字节数和文件内容。64 个同时打开的写入流使峰值线性内存增加 4 MiB，重复打开、写入、关闭 16 轮后峰值保持一致。记录在 `build/perf-optimization/stream-reader-direct/{fd-write-count,fanout}/`。
- **最终包文件复制对照。** macOS 原生和 WASI 各完成 5 组 24 轮配对，逐轮核对复制字节数和文件摘要。K 有 9 组提速、1 组区间覆盖 1。最快受测 Rust 与 K 的配对结果为 K 领先 3 组、Rust 领先 5 组、2 组区间覆盖 1。9 项 WASI 性能套件全部通过。该套件的 9,437,261 字节分块复制为 16.571/14.835 ms（K/Rust 128 KiB 缓冲），32,543,971 字节为 19.617/19.321 ms，后一项配对区间覆盖 1。原始数据在 `build/perf-optimization/stream-reader-direct/{final-pairs/confirm.json,final-wasi-perf/report.json}`。
- **Linux arm64 发行包复测。** 虚拟机用 GCC 15.2 和 Rust 1.100.1 跑 5 组 24 轮配对，4 组提速，最小的一组区间覆盖 1。9,437,261 字节按 4,093 字节分块时，K 由 10.384 降至 7.721 ms，最快 Rust 为 9.206 ms。三组小文件分别独立配对 32 轮，新旧 K 的区间均覆盖 1。数据在 `build/perf-optimization/linux-arm64/stream-reader-direct/pairs/{confirm,small-recheck}.json`。
- **文件流回归。** macOS arm64 和 Linux arm64 发行包通过各自全量测试和运行时 ASan/UBSan。Linux 虚拟机缺少 GPU 和 Clang，跳过相应检查。macOS 的 Cordis 14 项、WASI 头文件 ABI 和 Wasmtime 两句柄交错写入测试通过。Windows x64 的运行时用例和双句柄文件内容分别在 Wine 环境通过。Intel macOS 完成链接。日志位于 `build/perf-optimization/stream-reader-direct/` 和 `build/perf-optimization/linux-arm64/stream-reader-direct/`。
- **单根任务调度。** 使用宿主 Dispatch 信号量时，同步 `join()` 在根任务停泊后通过一次事件操作消费已锁存的信号或等待后续信号。单槽双线程的 32,009 条消息在 Darwin 诊断构建中由 63,982 次非阻塞探测降为零，两个版本的阻塞等待次数均约为 64,000。C 测试覆盖登记期间锁存的就绪及取消信号，屏蔽取消标志的定向实验会触发失败。数据在 `build/perf-optimization/task-single-scope/{event-count,cancel-negative}/`。
- **调度候选筛选。** macOS 的 31 组初筛中，合并两项调度改动后有 6 组提速，其余区间覆盖 1。Linux arm64 的初筛中，双线程整数容量 257 和变长记录容量 7 出现回退。容量 257 独立复测 32 轮的配对倍率为 0.990 [0.948, 1.031]，相邻容量 191 和 263 分别为 1.009 [0.966, 1.052] 和 1.056 [1.014, 1.099]。单独的 Darwin 唤醒锁存候选和 Linux 桶对齐候选均出现回退。记录在 `build/perf-optimization/task-single-scope/` 和 `build/perf-optimization/linux-arm64/task-single-scope/`。
- **单根任务发行候选配对。** macOS 和 Linux arm64 虚拟机各完成 38 组，其中 7 组为新输入，逐轮核对顺序、结果或校验和。macOS 的 37 组新旧版本区间覆盖 1。容量 253 初测为 0.946 [0.898, 0.992]，32 轮独立复测为 0.993 [0.949, 1.041]，相邻容量 251 和 257 的区间均覆盖 1。通用直接等待候选在 Linux 有 1 组 TCP 提速，其余 37 组区间覆盖 1。变长记录容量 7 再独立测 32 轮，配对倍率为 0.825 [0.657, 1.037]。macOS 双线程单槽为 99.917/8.474 ms（K/最快受测 Crossbeam）。原始数据在两平台的 `task-single-scope/final-pairs/`。
- **等待后端验收。** Linux 固定两个虚拟 CPU 后，容量 7 的独立直接等待原型为 0.584 [0.362, 0.962]，只保留队列改动的原型为 0.820 [0.455, 1.461]。把直接等待限定到 Dispatch 后，Linux 再完成 38 项配对。容量 7 的三组变长消息独立配对各 32 轮，区间均覆盖 1。显式快路径容量 97 在矩阵和独立复测中分别为 0.915 [0.823, 0.997] 与 0.924 [0.853, 0.989]。最终只保留 Dispatch 的单根任务等待。Linux 数据在 `build/perf-optimization/linux-arm64/task-single-scope/{portable-pairs,variants-affinity.json}`。
- **最终发行包性能。** Darwin 的 38 组配对中，6 组提速、3 组回退、29 组区间覆盖 1。3 组回退及邻近输入进入独立 32 轮复测，三组原输入区间均覆盖 1。初测提速 1.124 [1.061, 1.185] 的变长消息在复测中为 1.000 [0.955, 1.045]。双线程单槽为 78.077/7.164 ms（K/最快受测 Crossbeam）。容量 64 的默认同线程通道为 10.150/7.956 ms（K/最快受测 Tokio）。最终 Linux 发行包的两组通道程序与原基线的预处理 C 逐字节一致。数据在 `build/perf-optimization/task-single-scope/selected-pairs/` 和 `build/perf-optimization/linux-arm64/task-single-scope/preprocessor/`。
- **最终调度回归。** Linux 最终包发射的两套通道夹具预处理结果与本轮前的基线逐字节相同。Windows x64 的预处理对照一致，Wine 6 核对了单槽双线程消息顺序和总和，Intel macOS 完成链接。macOS arm64 和 Linux arm64 发行包通过全量测试及运行时 ASan/UBSan。macOS 的 Cordis 14 项、WASI C ABI 和 Wasmtime 通道契约均通过。Linux 虚拟机跳过需 GPU 或 Clang 的用例。证据在两平台的 `task-single-scope/`。
- **Linux 缓存命中的工具链探测。** 默认系统 GCC 的可执行文件缓存先核对源码摘要和记录校验和，再比较实际编译计划、预处理摘要以及原生输入身份。Linux arm64 的进程跟踪显示，无改动命中的 GCC 版本探测由 1 次降至 0 次，编译计划与预处理仍各 1 次。修改源码和截断记录的重建中，编译计划探测由 2 次降至 1 次。回归覆盖校验和有效但计划或预处理摘要不匹配、新增优先级更高的系统头文件、链接脚本改动后恢复时间戳，以及 `PATH`、`K_CC`、`K_HOME/config`、`--cc` 的工具链选择。记录在 `build/perf-optimization/linux-arm64/build-probes/`。
- **Linux 构建配对复测。** 固定两个虚拟 CPU，覆盖本地依赖、九层导入、113、768 和 2,053 函数及自带 Huffman 示例，逐轮执行产物并核对输出。各组预热 2 轮，无改动和改动重建正式配对 32 轮，空 `K_HOME` 正式配对 16 轮。7 组无改动构建中 4 组提速，其余 3 组区间覆盖 1。默认驱动的本地依赖为 35.834 → 32.598 ms，配对倍率为 1.178 [1.114, 1.251]。九层导入为 40.170 → 34.060 ms，配对倍率为 1.139 [1.075, 1.202]。6 组改动重建和 2 组冷构建的配对区间均覆盖 1。此前带并行测试负载的 768 函数改动重建测得回退，独立复测为 1.027 [0.962, 1.086]。原始记录为 `build/perf-optimization/linux-arm64/build-probes/{paired-builds,confirmed-builds}.json`。
- **Linux 构建与 Rust 对照。** 同一虚拟机使用 GCC 15.2 和 Rust 1.100.1 通过 5 项端到端校验。本地依赖无改动、依赖编辑和空缓存分别为 42.530/19.030、315.572/169.655 和 1,253.049/338.755 ms（K/最快 Cargo）。Cargo 各项都筛选关闭、薄和胖 LTO，K 使用原生 CPU 和 LTO。关闭 LTO 的 768 函数构建在空运行时缓存时为 375.447/371.454 ms，配对区间覆盖 1，预热运行时后为 224.243/331.663 ms（K/rustc）。报告在 `build/perf-optimization/linux-arm64/build-probes/packages-confirmed/report.json`。
- **Linux LTO 冷构建拆分。** 本地依赖从空 `K_HOME` 构建并运行。关闭 LTO 时每轮命中发行运行时对象，耗时 265.169 ms。开启 LTO 时每轮编译运行时对象，耗时 1,122.068 ms。单独编译两次运行时 LTO 对象耗时 680.002 和 634.134 ms。两次 GCC 预处理摘要一致，目标文件摘要不同。固定 GCC 随机种子和路径映射后的两次独立编译仍产生不同的目标文件。原始记录为 `build/perf-optimization/linux-arm64/build-probes/cold-lto.json`。
- **Linux LTO 运行时原型。** 从标准输入读取验证过的预处理字节，固定 GCC 随机种子及编译工作目录，在两个输出目录产生字节一致的 ELF 对象。将该对象放入隔离的运行时缓存，使用正常的 `k build` 分别链接并运行本地依赖、Huffman 和虚拟机示例，三个程序的输出与本地编译运行时对象的发行包一致。发行配置和跨工具链验收仍待完成。记录在 `build/perf-optimization/linux-arm64/build-probes/{lto-fixed-working-dir.log,lto-seed-fixed-dir.json}`。
- **构建发行包回归。** macOS arm64 和 Linux arm64 发行包通过各自的全量套件。Linux 虚拟机跳过需要 GPU 或 Clang 的用例。macOS 的 Cordis 14 项、Wasmtime 命令目标及 WASI C ABI 通过。Linux x64 Ubuntu 22.04 容器用 GCC 11 通过可执行文件缓存专项测试。三个环境的自举 C 和头文件与仓库快照逐字节一致。日志在 `build/perf-optimization/build-probes/`、`build/perf-optimization/linux-arm64/build-probes/` 和 `build/perf-optimization/linux-x64/runtime-seed/build-probes/`。

macOS 默认通道在容量 64、25 万条的独立 32 轮复测中曾达到最快同线程 Tokio 的 1.166 倍，最终单根任务矩阵的同例为 10.150/7.956 ms，1.2 倍门槛仍需稳定复现。容量 191 和跨线程用例仍有明显差距。热构建和冷构建在多轮复测间有波动。POSIX 主机名解析和 Windows 异步连接设置仍使用独立线程。Windows 原生 TCP 性能和其余设备与平台需独立验收。
