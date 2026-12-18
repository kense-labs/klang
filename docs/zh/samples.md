<a id="k-samples"></a>
# K 语言示例

> **已弃用的语言特性：** `reusable` 和 `reusable[]`。请改用
> [`slot_pool<T>`](stdlib.md#slot_pool) 管理槽位，使用
> [`slice_pool<T>`](stdlib.md#slice_pool) 管理连续片段。
> 下文涉及的内置行为与历史示例对于现有代码仍然有效；相关移除计划将在剩余迁移缺口补齐后另行推进。

如果你此前尚未编写过 K 代码，请先阅读 [`docs/tutorial.md`](tutorial.md)：
它通过示例介绍这门语言，并说明何时适合阅读以下哪些示例。随后可通过
[`docs/reference.md`](reference.md) 按主题查阅完整的语言规范。

这些简短、自包含的程序演示了如何借助 K 的内存模型完成常见编程任务：
扁平数据、指向增长数组的引用、相对链接以及变长枚举，且全程无需堆分配。每个文件
开头都附有注释说明其演示重点。各文件按阅读顺序编号，后续示例假定你已熟悉前六个基础示例。

使用 K 编译器在机器上找到的 C 编译器，可以将任意示例构建为同目录下的可执行文件，
也可以直接在编译器进程内运行它：

    k build 01_tour.k && ./01_tour
    k 01_tour.k

你还可以手动编译编译器生成的 C 代码：使用 `k -o tour.c 01_tour.k` 输出 C 文件，
并将其与 `k --emit-runtime` 输出的运行时链接在一起；或者使用 `--standalone`
生成已内嵌运行时本身的 C 文件。执行 `k build --dry-run` 可打印这些命令。

`run_samples.py` 会编译并运行所有示例，将其输出与 `expected/` 目录中的结果比对，
涵盖独立可执行文件模式以及（在支持进程内后端的环境中）进程内运行模式。`test/run_tests.py`
会调用它，因此这些示例也会作为测试套件的一部分参与编译和运行。

<a id="foundations"></a>
## 基础篇

| 示例 | 演示内容 |
|---|---|
| [01_tour](../../samples/01_tour.k) | 用一个程序概览核心语言：值与位宽、各类数组、切片、结构体、作为表达式的控制流、多返回值、可选值（optional）、使用 `.=` 绑定并使用 `.==` 比较的引用。 |
| [02_memory](../../samples/02_memory.k) | 直观展示内存模型：数组增长后依然有效的引用、仅在作用域退出时进行的释放、通过辅助函数清空的暂存缓冲区、扁平嵌套容器、`copy`、可增删的栈、受限数组、`reusable` 池。 |
| [03_strings](../../samples/03_strings.k) | 作为 `u8` 数组的字符串：构建器、`str`/`format`、作为安全视图的切片、split/trim/join/find、解析、切片排序、UTF-8、内联小字符串以及 `format` 重载。 |
| [04_errors](../../samples/04_errors.k) | 三种错误处理惯用法：尾部 `bool`、由 `if`/`guard` 收窄的可选值，以及用于深层失败的 `return ... from`；`assert`、`abort`、`exit`。 |
| [05_shapes](../../samples/05_shapes.k) | 固定模式与可变模式下的代数数据类型、按值与按引用的 `match`、作为虚调用惯用法的分支函数（case function）；将文本内联存放于同一扁平数组中的可变模式值，并通过 4 字节 `in pool` 链接索引按任意顺序访问。 |
| [06_functions](../../samples/06_functions.k) | 无需显式声明的泛型、重载、UFCS、编译为循环的块（block）、穿透高阶函数（HOF）的 `return`、带自由变量的嵌套函数。 |

<a id="classic-algorithms"></a>
## 经典算法

| 示例 | 演示内容 |
|---|---|
| [07_sieve](../../samples/07_sieve.k) | 埃拉托斯特尼筛法：按声明位宽编写的紧凑循环，编译器可证明其边界检查多余并将其消除；欧几里得取模 `%`；无符号回绕哈希。 |
| [08_bignum](../../samples/08_bignum.k) | 基于 `u32` 字块（limb）与 `u64` 进位的任意精度算术：100!、fib(500)、2^1000、十进制打印、`format` 重载；通过引用弹出元素的只增不减大数。 |
| [09_sorting](../../samples/09_sorting.k) | 插入排序、使用调用方持有暂存区的递归归并排序、二分查找，全部基于切片实现；标准库的 `sort` 与 `stable_sort`；一百万个整数的耗时测量。 |
| [10_sudoku](../../samples/10_sudoku.k) | 基于 `u16` 位掩码候选集的回溯求解，优先填充候选数最少的单元格；整个状态作为一个结构体按引用传递。 |
| [11_maze](../../samples/11_maze.k) | 字节网格上的 BFS 与 Dijkstra 算法：带读指针的只增不减队列、基于 `heap_push`/`heap_pop` 的可增删堆、将路径绘回迷宫。 |
| [12_huffman](../../samples/12_huffman.k) | 频率统计、优先队列、采用 2 字节相对链接的编码树、位打包以及编解码往返验证。 |

<a id="data-structures"></a>
## 数据结构

| 示例 | 演示内容 |
|---|---|
| [13_linked_list](../../samples/13_linked_list.k) | 位于 `reusable` 池中的双向链表，使用 `in pool` 链接与通过 `.==` 判定的 `self` 哨兵：通过引用实现的 O(1) 插入/删除、槽位复用、移至表头。 |
| [14_bst](../../samples/14_bst.k) | 位于只增不减池中的二叉搜索树，使用自相对链接：通过重定单个引用目标完成插入、带调用方持有输出缓冲区的递归遍历。 |
| [15_word_freq](../../samples/15_word_freq.k) | 统计文本文件中的词频，使用以文本切片为键的字典，从而无需复制任何单词；结果经排序后制表输出。 |
| [16_records](../../samples/16_records.k) | 包含内联字符串和条目列表的订单，作为变长记录存放在同一扁平数组中；通过字典汇总每位客户的总额。 |

<a id="parsers-and-interpreters"></a>
## 解析器与解释器

| 示例 | 演示内容 |
|---|---|
| [17_calc](../../samples/17_calc.k) | 交互式计算器：作为固定模式枚举值的词法单元；在 `evaluate` 内嵌套函数并共享其局部变量的递归下降求值；存储在字典中的变量；所有错误均由单一的 `return ... from` 上报。使用 `calc < data/calc.stdin` 运行。 |
| [18_json](../../samples/18_json.k) | JSON 解析器与打印器：在同一池中采用 4 字节相对链接的可变模式节点、将解析器状态作为 `parse` 的局部变量供嵌套递归函数共享、附带位置信息的深层错误、美化与紧凑输出格式、按键与按索引查找。 |
| [19_vm](../../samples/19_vm.k) | 栈式字节码虚拟机：每条指令对应一个固定模式枚举、`match` 分发循环、反汇编器、两个手工汇编的程序。 |

<a id="graphics-simulation-threads"></a>
## 图形、模拟与线程

| 示例 | 演示内容 |
|---|---|
| [20_life](../../samples/20_life.k) | 环形曲面上的康威生命游戏：两个互换角色的字节网格、欧几里得 `%` 边界回绕、ASCII 帧输出。 |
| [21_raytrace](../../samples/21_raytrace.k) | 球体、地面、阴影与反射，使用 `float3` 数学运算；将结果写入 `raytrace.ppm` 并打印 ASCII 预览。 |
| [22_image_filters](../../samples/22_image_filters.k) | 基于行切片的无边界检查均值模糊（Box blur）与 Sobel 边缘检测；输出 `.pgm` 文件。 |
| [23_mandelbrot_threads](../../samples/23_mandelbrot_threads.k) | 基于类型化队列的工作线程池：传入扁平任务并取回扁平图像行，按顺序重组；在 stderr 上输出串行与并行耗时对比。 |

<a id="interop"></a>
## 互操作

| 示例 | 演示内容 |
|---|---|
| [24_call_c](../../samples/24_call_c.k) | 通过 `extern fn` 调用 libm 及小型 C 头文件（`call_c.h`）：标量、切片、通过引用传递的结构体、由 C 追加内容的字符串构建器。使用 `k --include call_c.h ...` 构建。 |

<a id="serialization"></a>
## 序列化

| 示例 | 演示内容 |
|---|---|
| [25_serialize](../../samples/25_serialize.k) | 将单词索引以原始字节形式保存和加载：`bytes_of` 无需复制即可查看元素区域，`to_bytes` 构建带帧头尾的字节镜像，`from_bytes` 在将其还原为值之前验证不可信镜像。包含带 4 字节链接的固定模式节点与同一棵树的紧凑变长形态；篡改、截断或追加延长的无效文件都会被拒绝。 |

<a id="pools-of-slices"></a>
## 切片池

| 示例 | 演示内容 |
|---|---|
| [26_file_tree](../../samples/26_file_tree.k) | 目录树：节点保存在标准库 `slot_pool` 中并以引用形式传递。每个目录的条目是标准库 `slice_pool` 中的一段连续 4 字节 `in nodes.items` 链接，可通过 `realloc_slice` 原地扩展或迁移。`rm -r` 将槽位和片段归还给池，`mv` 重新建立链接，池计数直观展示了复用情况。 |
| [32_pool_worker_snapshots](../../samples/32_pool_worker_snapshots.k) | 将扁平的 `slot_pool` 与 `slice_pool` 快照（含已初始化元素与分配器元数据）复制传入 `thread_spawn` 工作线程，工作线程在独立数据栈中重建根所有者并复用空闲槽位，而父线程保留原有数据与空闲链表。 |

<a id="production-web-cli-sql-pki"></a>
## 现代云原生、CLI、SQL 与安全实战

| 示例 | 演示内容 |
|---|---|
| [33_http_api_server](../../samples/33_http_api_server.k) | 端到端 HTTP/1.1 回环 API 服务：串联 `http.server` 链式响应、`http.router` 路径参数、`http.cors`、`http.cache`（ETag `304` 与 `Cache-Control`）及 `sync::CancelToken` 优雅停机。 |
| [34_cli_json_tool](../../samples/34_cli_json_tool.k) | 生产级 CLI 与数据管道：组合 `cli` 参数解析、零分配 `functional` 切片组合子、$O(1)$ 内存 `json.stream`、原子 RFC 6902 `json.patch`、结构化 `errors` 链与 `testing` 测试套件。 |
| [35_async_sql_pki](../../samples/35_async_sql_pki.k) | 企业级微服务内核：组合 `task_scope` 结构化并发、W3C `context`/`trace` OTLP 导出、`resilience` 熔断器、`sync.lease` 围栏租约、`sql` 防注入绑定/连接池/保存点、`crypto.pkcs8` CSR 及 `http.signature` 双密钥轮换验签。 |

<a id="the-gpu"></a>
## GPU

| 示例 | 演示内容 |
|---|---|
| [27_gfx_cube](../../samples/27_gfx_cube.k) | 使用 `gfx` 模块绘制窗口和旋转受光立方体：以 `"""` 字符串形式写在程序中的 GLSL 着色器并由 `embed_shader` 编译嵌入、由 `bytes_of` 构建的顶点和索引缓冲区、作为紧致（packed）结构体的 uniform 块、深度缓冲区、方向键控制；将最后一帧保存为 `gfx_cube.png`。需要启用 gfx 包构建的编译器（`K_BUILTIN_LIBS`）；测试运行器会将其离屏绘制。 |
| [28_physics_boxes](../../samples/28_physics_boxes.k) | 箱子落入带有围墙、两座金字塔和一根旋转臂的场地中。`physics` 模块通过 Box3D 在最多八个工作线程上对其进行物理模拟。每帧在一次调用中获取全部变换矩阵并写入实例化缓冲区。每个箱子均以带日光和阴影的单位立方体绘制。着色器以 `"""` 字符串写在程序中；两个顶点着色器通过同一个全局片段共享输入。空格键触发爆炸，鼠标控制视角，Up 和 Down 键调节箱子下落速率。当场地中的箱子数量达到 `--boxes` 上限时，最早的箱子会被送回顶部。需要启用 gfx 和 physics 包构建的编译器（`K_BUILTIN_LIBS`）；测试运行器会离屏绘制 120 帧。 |

<a id="windows-and-widgets"></a>
## 窗口与控件

| 示例 | 演示内容 |
|---|---|
| [29_ui_todo](../../samples/29_ui_todo.k) | 使用 `ui` 模块打造的待办清单与调色器：通过 `gfx` 绘制 Nuklear 的即时模式控件。每帧列出窗口与控件并读回用户交互：按 Enter 提交的文本输入框、按钮、复选框、单选项、菜单栏、工具提示、进度条、拾色器和属性调节器。复选标记通过 Nuklear 颜色表重新着色，文本使用 Nuklear 子模块中的 Roboto 字体绘制，且整个 UI 可放大缩小并在每个缩放比例下重新烘焙字体。将最后一帧保存为 `ui_todo.png`。需要启用 gfx 包构建的编译器（`K_BUILTIN_LIBS`）；测试运行器会离屏绘制 30 帧。 |

<a id="a-small-game"></a>
## 小游戏

| 示例 | 演示内容 |
|---|---|
| [30_mini_minecraft](../../samples/30_mini_minecraft.k) | 仅使用 `gfx` 编写的可游玩体素世界：程序化生成的丘陵、树木、洞穴、煤炭、水体、像素纹理、天空和位图字体。包含带角落明暗遮蔽的可见面区块网格、捕获式鼠标视角、固定步长行走与游泳、用于挖掘和放置的网格射线检测、物品栏、四种合成配方、灯具、挖掘碎屑、昼夜循环以及经校验的原子存档。启动即直接进入 80 × 40 × 80 的世界。不使用任何外部资源文件，也不依赖 physics 或 UI。测试运行器会校验游戏玩法并离屏渲染 30 帧。 |

运行 `k samples/30_mini_minecraft.k`。WASD 行走，Space 跳跃或游泳，
Shift 奔跑，Ctrl 缓慢潜行并在方块边缘自动停住，鼠标或方向键环顾四周。
跳跃或松开 Ctrl 可让你走下边缘；潜行不会改变玩家身高。按住鼠标左键挖掘；
右键或 E 放置方块（按住可连续建造）。
使用数字键 1–8 或滚轮选择物品栏槽位，鼠标中键拾取准星指向的材质，按 C 打开合成。
两个原木块可合成八块木板；五块木板可合成一把木镐。三块挖到的石头和两块木板
可将其升级为石镐。一块煤炭和一块木板可合成四盏灯。在点击配方或按对应数字键时按住
Shift 可一次性合成所有材料足够的批次，直至达到物品栏上限。工具会自动装备且仅合成一次。

打开合成界面和暂停游戏会释放鼠标光标。窗口失去焦点时也会暂停；点击画面或按 Escape 恢复。
完整的一天持续十分钟，带有移动的太阳、月亮、星星，以及宁静的夜晚——这让房屋周围的灯具格外实用。

H 切换帮助，Escape 暂停，F12 保存截图 `mini_minecraft.png`。F5 在当前工作目录显式保存
`mini_minecraft.sav`；F9 加载该存档。开启新世界绝不会覆盖已有存档。存档包含一天中的时间；
不含时钟信息的旧存档将在清晨加载。关闭窗口即可退出。`-- --seed N` 用于选择地形种子，
`-- --frames N` 渲染可复现的截图，而 `-- --test` 在不打开窗口的情况下运行玩法检查。
这个有限世界刻意省略了生物、饥饿值、伤害、工具耐久损耗以及流动水体。

<a id="a-small-doom-like-game"></a>
## 类 Doom 小游戏

| 示例 | 演示内容 |
|---|---|
| [31_mini_doom](../../samples/31_mini_doom.k) | 使用 `gfx` 和 `audio` 实现的可游玩 Freedoom E1M1：经校验的小端序 WAD 解析、调色板与图形块（patch）解码、纹理图集、BSP 裁剪的地板多边形、带纹理墙壁、公告牌精灵（billboard sprite）、滑动碰撞、楼梯、坠落、门、升降梯、拾取物、战斗以及单一更新/渲染循环。包含手枪、霰弹枪、加特林机枪和拳头，四种敌人、小恶魔（imp）火球、爆炸油桶、伤害地板、秘密区域、蓝钥匙与出口开关。使用随附的 `data/freedoom1-e1m1.wad`。 |

从仓库根目录运行 `k samples/31_mini_doom.k`，或在任意工作目录下传入该源码路径。
程序启动即直接进入关卡。其默认 WAD 路径为 `resource_dir()` 下的 `data/freedoom1-e1m1.wad`：
JIT 模式下位于入口源码旁，AOT 模式下位于编译后的可执行文件旁。
分发该可执行文件时请一并附带该 `data` 目录，或使用 `--wad <path>` 指定外部 WAD。
示例测试运行器会传入 `--wad`，因为它在示例资源目录之外构建可执行文件。
递归 BSP 遍历使用调用方持有的可增长暂存区，并在返回时恢复其长度；多边形裁剪没有固定顶点数上限。
WASD 行走，Shift 奔跑，鼠标或 Left/Right 转向，E 或 Space 开启门和开关，鼠标左键或 Ctrl 开火。
使用 1–4 选择拳头、手枪、霰弹枪或加特林机枪（后两者需先拾取获得）。Tab 切换地图；
H 切换帮助。Escape 暂停并释放鼠标光标；点击画面或按 Escape 恢复。窗口失去焦点时暂停。
死亡或通关后按 R 重新开始。F12 在工作目录保存截图 `mini_doom.png`。

该示例采用中等难度配置（things）。找到蓝钥匙并触发出口开关。升降梯在被触发或踩踏经过时下降，
等待片刻后将你载回上方。部分墙壁是隐藏的暗门。自动地图（automap）显示整张地图且不会暂停游戏。
蓝线标记上锁的门；黄线标记触发器。

`-- --frames 30` 以固定时间步长运行 30 帧并保存 PNG 截图。示例测试运行器使用此模式执行渲染冒烟检查。
`-- --silent` 禁用音频播放；若音频设备初始化失败，游戏也会自动静音运行。
`-- --wad PATH` 覆盖默认 WAD 路径；相对路径基于当前工作目录解析。

这是一个独立编写的近似小游戏，而非完整兼容的 Doom 引擎。它省略了音乐、存档、多人联机、
跳跃、垂直瞄准、怪物寻路、多朝向怪物贴图以及更庞大的武器库。未实现的武器/弹药拾取物
会改为提供子弹；电锯拾取物也是如此。除了那一个资源文件外，WAD 自带的精灵、字体和音效
使该示例完全自包含。
