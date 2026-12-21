# 在原生 Linux 复测中等规模基准

从仓库根目录运行，使用发布版 K 编译器、系统原生 C 工具链和 rustc。先用 uname -m、lscpu 和宿主机信息确认硬件架构。容器报告的指令集不足以排除转译。记录提交、CPU、编译器版本、容器限制和系统负载。使用可信的源码与工具链，运行器会构建并执行它们。

## 仓库内模式

无需额外对照文件。以下命令用独立的临时目录保存源码、二进制和结果。运行器要求输出目录为尚不存在的绝对路径。每次运行使用新目录。

```sh
set -eu
ulimit -s 65536
k="$PWD/build/k"
dir=$(mktemp -d)
"$k" build --offline --standalone --stdlib stdlib -O3 -o "$dir/run" bench/diagnostics/run_medium.k
"$k" build --offline --standalone --stdlib stdlib -O3 -o "$dir/check" bench/diagnostics/verify_0ac0f59.k
"$dir/run" "$dir/results" "$k"
"$dir/check" "$dir/results/portable.csv" --portable
```

覆盖 16 项、36 个 K 候选和 30 个 Rust 候选。Rust 分别编译 Fat 和 Thin LTO，共 96 个可执行文件，正式计时 3083 条。图遍历包含 graph_frontier.k、graph_rows.k 和 [graph_first.k](graph-first-ca88579.md)、[graph_index.k](graph-index-c07b5e8.md)，14 个程序各计时 42 轮。旧版 3002 条数据使用 --portable-first。旧版 2927 条数据使用 --portable-rows。校验原先 2858 条的旧版仓库内结果时，将 --portable 换成 --portable-frontier。缺少上轮临时 Rust 候选，因此不能从这个模式推断相对全部优化版 Rust 的优势。

快速检查可在同一终端单独运行以下命令。--check-only 只构建并逐个检查输出，不生成成绩。--only 计时指定负载，只生成 partial.csv，校验时也须指定同一项。

```sh
"$dir/run" "$dir/gate" "$k" --check-only
"$dir/run" "$dir/one" "$k" --only sum
"$dir/check" "$dir/one/partial.csv" --portable --only sum
```

## 历史完整名单

需要另行持有[输入清单](linux-inputs-00b6430.csv)中标为 temporary 的 17 份 Rust 源码，放在同一个目录中，文件名与清单一致。构建前核对替换规模后的全部源码及共享模块 SHA-256。此模式依照 00b6430 的 32 个 K 和 47 个 Rust 候选构建 126 个程序，不加入后来新增的 graph_frontier.k。缺少文件或摘要不同会终止，不自动切换模式。

```sh
"$dir/run" "$dir/history" "$k" --full "$RUST_EXTRAS"
"$dir/check" "$dir/history/full.csv" --linux-00b6430
```

## 扩展完整名单 ffd7a64

依赖[扩展清单](linux-inputs-ffd7a64.csv)中标为 temporary 的 32 份 Rust 文件。目录 RUST_EXTRAS 内的文件直接使用清单中的文件名，无需子目录。沿用前文的 dir、k 和工具编译步骤。可先加 --check-only 核对输出，或用 --only graph 和 --only lru 分开计时。单项回放时也要向校验器传入相同的 --only 参数，输入文件为 partial.csv。

```sh
"$dir/run" "$dir/expanded" "$k" --linux-ffd7a64 "$RUST_EXTRAS"
"$dir/check" "$dir/expanded/ffd7a64.csv" --linux-ffd7a64
```

保留 00b6430 的全部候选，并纳入后续 5 个 K 和 15 个 Rust 候选。37 个 K 程序与 62 个 Rust 程序的两种 LTO 版本合计 161 个可执行文件。共 16 项、5880 条正式记录。图遍历含 48 个程序各计时 48 轮，LRU 含 33 个程序各计时 33 轮。每轮均重新校验标准输出。该名单的构建输入按 ffd7a64 固定，未固定硬件和编译器版本。计时文件本身不包含源码，复核时应同时保留 inputs.csv 和环境信息。没有外部对照文件仍可用仓库内模式或直接回放已有计时。

## 测量与限制

- K 构建使用 --offline --standalone -O3 --cpu=native --lto 和 K_STACK_RESERVE=2147483648ull。Rust 使用 opt-level=3、target-cpu=native、codegen-units=1、panic=abort 和两种 LTO。工具链对 native 的解释可能不同。历史模式复用候选和输出摘要，编译器、目标 CPU、随机顺序和计时接口可能与[历史测量](linux-00b6430.md)不同。
- 运行器复制所需输入到输出目录，记录 inputs.csv。在正式计时前按[固定名单](linux_medium.k)构建并运行每个候选。每次运行都要求成功退出和标准输出 SHA-256 匹配。默认各子进程限时 180 秒。build.log 仅保留最近一次编译的标准输出，标准错误直接显示。
- 使用单调时钟测量从 spawn 到 wait 返回的耗时，包含启动和输出重定向，校验在计时之后执行。CSV 以毫秒记录，保留六位小数。以 69102 为 xorshift64 初态，按名单次序对每组做 Fisher–Yates 洗牌，再循环左移。预热三轮，正式轮数取不小于 30 的最小候选数倍数。每次完成一组轮换后重新洗牌。单项模式从同一初态开始，因此顺序可能与完整运行中的对应项不同。
- 只有整次运行成功才写入测量 CSV。校验器独立检查规模、候选、轮次、位置、数值和输出摘要，按同轮重采样复算最快中位数和区间。单项报告只给出该项统计，不计入完整基准。

## 图遍历单项回放

使用 8bc777f 的基准源码和本次扩充的名单，在 Linux ARM64 容器中运行。工具链为本地 K 自举编译器、GCC 15.2 和 rustc 1.100.1。[输入摘要](graph-inputs-8bc777f.csv)和[432 条计时](graph-portable-8bc777f.csv)可用于复核。

```sh
"$dir/check" bench/diagnostics/graph-portable-8bc777f.csv --portable-rows --only graph
```

36 轮中位数分别为 graph_rows.k 122.88 ms、graph_frontier.k 132.45 ms、仓库内最快的 Rust 对照 graph_csr.rs Fat LTO 145.90 ms。Rust/K 为 1.187，配对重采样区间为 [1.043, 1.246]。期间宿主还在构建和测试编译器，存在负载干扰。本次只验证仓库内模式，未包含相同分批策略的临时 Rust 候选，不与历史整套数据合并。

## 可选的阻塞等待

Linux 上可用以下命令减少短任务退出时的轮询延迟。沿用上面的目录和编译器变量。

```sh
timeout -k 10s 240s "$dir/run" "$dir/sum" "$k" --only sum --blocking
```

构建和预检仍限时每个子进程 180 秒。全部通过后写入 wait-mode.txt，预热和正式计时改用阻塞等待，单个子进程可能无限等待。务必用外层 timeout 限制总时长，整套运行需相应增加时限。--check-only 在切换前结束。进程失败或摘要不符时不写成绩。分别分析不同等待模式的结果，详见[验证和样本](../../verification/medium-blocking/README.md)。

## Windows x64 原生复测

在能找到 cl、link 和 rustc 的 x64 开发者命令提示符中，从源码根目录执行。把 K 的路径改为本机编译器，输出目录必须尚不存在。选择有盘符和根分隔符的路径，支持空格。程序名采用 .exe。使用默认等待模式即可，Windows 不使用 Linux 的 waitpid 轮询。

```bat
set "K=%CD%\build\Release\k.exe"
"%K%" build --offline --standalone --stdlib stdlib -O3 -o run.exe bench\diagnostics\run_medium.k
run.exe "D:\tmp\medium-sum" "%K%" --only sum
"%K%" --jit --stdlib stdlib bench\diagnostics\verify_0ac0f59.k -- "D:\tmp\medium-sum\partial.csv" --portable --only sum
```

去掉 --only sum 可跑完整仓库内名单，校验时改用 portable.csv。Windows 和 Linux 的成绩应分开分析。MSVC 后端使用 /O2 /Oi /Ot 和 /GL，当前不会把 --cpu=native 转换为机器专用的 /arch 选项。Rust 使用 target-cpu=native。记录实际工具链版本、负载及输入清单。

在 Windows 使用 Clang 做原生 LTO 对照时，把 clang.exe 和 lld-link.exe 所在目录加入当前命令窗口的 PATH，设置 `set "K_CC=clang"`。[自动链接选择](../../verification/windows-lto/README.md)已用 LLVM 22.1.8 实测。

## 三平台联合验收

用同一扩展名单在 macOS、Linux、Windows 分别运行，核对 inputs.csv 完全一致后，按顺序传入三个 ffd7a64.csv。参数 --linux-ffd7a64 指定历史候选名单，可在三个系统上使用。不要混入其他规模或仅单项复测的数据。

```sh
"$dir/check" --platforms mac/ffd7a64.csv linux/ffd7a64.csv windows/ffd7a64.csv
```

每项要求三平台 K 中位数均不慢于各自最快 Rust，且最大 Rust/K 与最小 Rust/K 的商不超过 1.10。区间包含 1 的项另列为待复测。详见[验收规则及验证](../../verification/platforms/README.md)。

单独检查[分组写入候选](../../verification/push-write/README.md)时，运行器使用 --push-write RUST_DIR，校验器使用 partial.csv --push-write。这个名单覆盖 12 个程序，不与原 16 项矩阵合并。

## 51 个图遍历程序同场复测

`--graph-stage` 固定选择 graph，不能与 `--only` 或其他名单组合。需要[清单](graph-stage-inputs.csv)中标为 temporary 的 17 个 Rust 文件。沿用上述工具，分别在每台机器执行以下命令。默认保留子进程超时。若使用可选的 `--blocking`，请在外层限制整次运行时间。

```sh
"$dir/run" "$dir/graph51" "$k" --graph-stage "$RUST_EXTRAS"
"$dir/check" "$dir/graph51/partial.csv" --graph-stage
```

收齐三台机器的输出后，先对比各自的 inputs.csv。再按 macOS、Linux、Windows 顺序传入三个 partial.csv 的路径。

```sh
"$dir/check" --graph-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

这个命令仅验收 graph，保留原 `--platforms` 的 16 项历史验收。每份记录均须包含 51 轮、每轮 51 个不同程序及预期输出摘要。任何平台 K 中位数落后或最大与最小 Rust/K 之比超过 1.10，验收失败。仅剩置信区间跨 1 时返回 3。时间记录与输入摘要分开保存，工具无法据此鉴别硬件身份。

## 字符串列表借用版

`--strlist-borrow` 使用仓库内全部四份源程序，保留 K 复制版与两个 Rust 实现的 Fat、Thin LTO 版本。该模式单独运行，不与其他名单或 `--only` 组合。比较三台机器的 inputs.csv 后，按 macOS、Linux、Windows 顺序传入各自的 partial.csv。

```sh
"$dir/run" "$dir/strlist" "$k" --strlist-borrow
"$dir/check" "$dir/strlist/partial.csv" --strlist-borrow
"$dir/check" --strlist-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

每台机器预热 3 轮，正式轮换 30 轮。六个程序各在每个位置运行五次。结果只适用于 strlist。借用列表依赖原始文本的生命周期，需要独立保留字符串时仍使用复制版。

## 字符串列表结束偏移版

`--strlist-offsets` 在六程序名单上新增纯 K 结束偏移版。只适用于本基准中每个非空单词后跟一个空格的输入，不能用于一般的空格拆分。与六程序模式相同，所有源文件均在仓库内。每台机器预热 3 轮，正式轮换 35 轮。分别核对 inputs.csv，再重放 3 份 partial.csv。

```sh
"$dir/run" "$dir/offsets" "$k" --strlist-offsets
"$dir/check" "$dir/offsets/partial.csv" --strlist-offsets
"$dir/check" --offset-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

在 `--offset-platforms` 的三个路径后追加 `--fixed`，可额外验证三平台固定使用 strlist_offsets.k 的结果。仍核对全部七个程序，并在每轮重采样时重新选择最快 Rust。

## 算术表达式查表版

`--calc-table` 运行原版、查表版和原有四种 Rust 构建，全部源码在仓库内。保持 400000 个输入、括号节点和全部错误路径。该名单与其他名单及 `--only` 互斥。各平台每个程序预热 3 次，正式轮换 30 轮。对比各自的 inputs.csv 后重放三个 partial.csv。

```sh
"$dir/run" "$dir/calc" "$k" --calc-table
"$dir/check" "$dir/calc/partial.csv" --calc-table
"$dir/check" --calc-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

在 `--calc-platforms` 的三个路径后追加 `--fixed`，或者在单文件命令的 `--calc-table` 后追加 `--fixed`，可限定使用同一份 calc_table.k，仍验证全部程序，并在每次重采样中重新选取最快 Rust。

## 场景树逐帧更新

`--scene-update` 从仓库源码构建原版、步长更新版、融合更新版及四个 Rust 对照。每个平台预热三轮，正式轮换 35 轮，共 245 条。比较各自的 inputs.csv 后按 macOS、Linux、Windows 顺序重放 partial.csv。

```sh
"$dir/run" "$dir/scene" "$k" --scene-update
"$dir/check" "$dir/scene/partial.csv" --scene-update
"$dir/check" --scene-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

在单文件或三平台检查命令末尾加 `--stride` 或 `--fused`，可分别固定步长版或融合版。两者均保留完整名单检查及每次重采样时的最快 Rust 选择。

## S 表达式逐根遍历

`--sexp-roots` 通过仓库内的三个 K 和两个 Rust 源程序构建七个候选。Rust 使用 Fat 和 Thin LTO。每个平台预热三轮，正式轮换 35 轮，各 245 条。比较三份 inputs.csv 后按 macOS、Linux、Windows 顺序重放 partial.csv。

```sh
"$dir/run" "$dir/sexp" "$k" --sexp-roots
"$dir/check" "$dir/sexp/partial.csv" --sexp-roots
"$dir/check" --sexp-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

在单文件或三平台检查命令末尾加 `--fixed`，可固定使用 sexp_roots.k，同时保留原有七个程序的结果验证和全部 Rust 对照。

## S 表达式同顺序对照

`--sexp-matched` 保留上述七个程序，追加 Box 和 Arena 的逐根版，各自使用 Fat 和 Thin LTO。工具对替换规模后的对照文件核验 SHA-256，在输出目录内交换两层循环头。原始源码发生变化时会停止。三轮预热后记录 33 轮，每平台 363 条。先逐字节核对三份 inputs.csv，再重放计时文件。

```sh
"$dir/run" "$dir/matched" "$k" --sexp-matched
"$dir/check" "$dir/matched/partial.csv" --sexp-matched --fixed
"$dir/check" --sexp-matched-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV" --fixed
```

`--fixed` 固定使用逐根版 K。省略时每平台独立选择最快的 K。两者均从八个 Rust 对照中选最快者。

## JSON 响应缓冲区复用

`--respond-reuse` 在原有两个 K 和四个 Rust 程序之外加入复用输出缓冲区的 K 候选。三轮预热后正式轮换 35 轮，每个平台 245 条。逐字节比较三份 inputs.csv 后重放数据。省略 `--fixed` 时按平台选择最快 K，指定时固定使用 respond_reuse.k。

```sh
"$dir/run" "$dir/respond" "$k" --respond-reuse
"$dir/check" "$dir/respond/partial.csv" --respond-reuse --fixed
"$dir/check" --respond-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV" --fixed
```

## 事件日志布局

`--records-layout` 使用 400 万条事件和四轮回放。保留变长枚举与两个原 Rust 对照，加入内联、定长分列和紧凑分列三种 K 布局。每个平台预热三轮，正式轮换 30 轮共 180 条。对照使用 Rust 枚举和 String，测量包含布局差异。先逐字节比较三份 inputs.csv，再重放计时文件。

```sh
"$dir/run" "$dir/records" "$k" --records-layout
"$dir/check" "$dir/records/partial.csv" --records-layout
"$dir/check" --records-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

在单文件或三平台检查命令末尾加 `--fixed` 可固定使用 records_compact.k。

## 原矩阵单项跨平台重放

`--case-platforms CASE MAC LINUX WINDOWS` 使用 --linux-ffd7a64 的原始完整候选名单，按名称选择一个负载。三个 CSV 必须只包含该负载，可从原矩阵保留表头和对应行，或通过 --only 生成。先比较三平台输入清单。没有外部对照且候选名单相同的负载可直接使用便携构建。新增候选的专用模式仍使用各自命令。

```sh
"$dir/run" "$dir/sum" "$k" --only sum --blocking
"$dir/check" "$dir/sum/partial.csv" --linux-ffd7a64 --only sum
"$dir/check" --case-platforms sum "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

单项重放从相同的初始随机种子开始重采样。全矩阵在负载间连续使用随机数，后续负载的区间端点可能略有变化。完整轮数、名单、槽位均衡、输出和数据终点均由原检查逻辑验证。

## 分组追加的分段写入

`--push-split RUST_DIR` 沿用 --push-write 的完整名单，加入 push_stop.k 和 push_split.k。提供含 local.rs、ppush.rs 和 plocal.rs 的目录。驱动将定规模后的文件与 [输入哈希](push-split-inputs.csv) 逐一核对。每平台预热三轮，正式轮换 42 轮，合计 588 条记录。跨平台重放前先比较三份 inputs.csv。

```sh
"$dir/run" "$dir/split" "$k" --push-split "$RUST_DIR" --blocking
"$dir/check" "$dir/split/partial.csv" --push-split
"$dir/check" --push-split-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

旧十二项 --push-write 数据使用 `--push-platforms MAC LINUX WINDOWS` 重放。两种名单独立验证。

## LRU 滚动请求窗口

`--lru-window RUST_DIR` 在原矩阵的 33 项 LRU 名单中追加一个纯 K 候选。外部对照源文件在[输入清单](lru-window-inputs.csv)中标为 temporary，按替换规模后的哈希检查。每平台预热三轮，正式轮换 34 轮，共 1156 条。先比较三平台 inputs.csv，再按固定顺序重放。

```sh
"$dir/run" "$dir/lru" "$k" --lru-window "$RUST_DIR" --blocking
"$dir/check" "$dir/lru/partial.csv" --lru-window
"$dir/check" --lru-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

在单文件或三平台重放命令末尾添加 `--fixed` 可固定使用 lru_window.k，仍检查全部候选并重新选择最快 Rust。

## push 完整分组求和

`--push-block RUST_DIR` 在 `--push-split` 的 14 个程序上增加 push_block.k，保留全部 Rust 对照。[输入清单](push-block-inputs.csv)中的 temporary 文件由外部目录提供。程序在替换规模后核对哈希，预热三轮，再轮换 30 轮。下面的命令使用本页开头构建的运行器和检查器。阻塞模式需在外层设置总时间限制。三个环境的 inputs.csv 应逐字节一致。

```sh
"$dir/run" "$dir/block" "$k" --push-block "$RUST_DIR" --blocking
"$dir/check" "$dir/block/partial.csv" --push-block
"$dir/check" --push-block-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

在两个检查命令的末尾添加 `--fixed` 可固定比较 push_block.k 与最快 Rust。默认模式在每次配对重采样中重选两种语言各自最快的程序。

## tree 直接读取叶子

`--tree-leaf RUST_DIR` 保留原始五个程序，另加入一个 K 候选及两个 Rust 实现的 Fat 和 Thin LTO 构建。输入按[清单](tree-leaf-inputs.csv)检查。先在外部目录生成树深为 20 的同算法临时对照，记录方法见[树遍历验证](../../verification/tree-leaf/README.md)。使用本页开头构建的运行器和检查器。阻塞模式需要外层时间限制。

```sh
"$dir/run" "$dir/tree" "$k" --tree-leaf "$RUST_DIR" --blocking
"$dir/check" "$dir/tree/partial.csv" --tree-leaf
"$dir/check" --tree-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

检查命令末尾可加 `--fixed` 固定使用 tree_leaf.k。检查器仍要求完整十项名单，每轮重新采样时仍比较全部八个 Rust 构建。

## bintrees 展开底部构建

`--bintrees-bottom RUST_DIR` 保留原五项，增加一个 K 候选和两种 Rust 对照的 Fat、Thin LTO 构建。外部输入目录需要提供 [清单](bintrees-inputs.csv)中标为 temporary 的两份文件。源码哈希在设置 MAXDEPTH 为 17 后核对。使用本页开头构建的工具，在外层限制阻塞模式总时长。

```sh
"$dir/run" "$dir/bintrees" "$k" --bintrees-bottom "$RUST_DIR" --blocking
"$dir/check" "$dir/bintrees/partial.csv" --bintrees-bottom
"$dir/check" --bintrees-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

两个检查命令均可在最后加 `--fixed`，固定使用 bintrees_bottom.k 与最快 Rust 比较。详见[实测与结构检查](../../verification/bintrees/README.md)。

## 单词计数的双整数键

保留原来六个程序，加入纯 K 候选和同布局 Rust 的两种 LTO 版本。每个程序预热三次，正式轮换 36 次。重新构建需要提供与 [SHA-256 清单](words-inputs.csv)一致的外部 words_pair.rs。重放已提交的结果只需检查器。

```sh
"$dir/run" "$dir/words" "$k" --words-pair "$RUST_DIR" --blocking
"$dir/check" "$dir/words/partial.csv" --words-pair --fixed
"$dir/check" --words-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV" --fixed
```

省略最后的 `--fixed` 可选择各平台最快 K。阻塞模式需要外部超时。另见[逐词差分](../../verification/words-pair/check.md)。

## 预存单词分隔符

`--words-step RUST_DIR` 保留 `--words-pair` 的九个程序，加入 K 候选和同样预存分隔符并跳过前三个字母的 Rust Fat、Thin LTO。共十二个程序，正式轮换 36 轮。外部目录需要[清单](words-step-inputs.csv)中的两个 temporary 文件。阻塞计时应使用外部超时。

```sh
"$dir/run" "$dir/words-step" "$k" --words-step "$RUST_DIR" --blocking
"$dir/check" "$dir/words-step/partial.csv" --words-step --fixed
"$dir/check" --words-step-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV" --fixed
```

省略 `--fixed` 可选择最快 K。参见[候选复测](../../verification/words-step/README.md)。

## push 同布局 Rust 扩展

`--push-matched RUST_DIR` 保留 `--push-block` 的十五个程序，加入 prblock 和 prstop 的 Fat、Thin LTO。外部输入目录要有[清单](push-matched-inputs.csv)中的五个 temporary 文件。各程序预热三次，正式轮换 38 轮。阻塞模式应由外层限制总运行时长。

```sh
"$dir/run" "$dir/push19" "$k" --push-matched "$RUST_DIR" --blocking
"$dir/check" "$dir/push19/partial.csv" --push-matched
"$dir/check" --push-matched-platforms "$MAC_CSV" "$LINUX_CSV" "$WINDOWS_CSV"
```

检查命令可追加 `--fixed` 固定 push_block.k。见[复测记录](../../verification/push-matched/README.md)。

## 跨批次进度回放

从仓库根目录运行 `"$dir/check" --history verification`，按[固定的历史名单](../../verification/platforms/README.md)逐项重算三平台比值。返回码沿用三平台检查。结果只用于安排复测，不能证明当前编译器和全部新候选在同一批次通过验收。

## 三平台统一复测

`--matrix` 把历史回放的 16 个单项完整名单放到一次运行中。共 59 个 K 程序和 72 个 Rust 源程序各自对应的 Fat 与 Thin LTO 版本，总计 203 个可执行文件。按每项 3 轮预热、至少 30 轮且整轮换的规则，每个平台产生 7713 行正式记录。保留旧的 161 程序模式及各单项命令。

使用本页开头编译的运行器和检查器。RUST_DIR 需要包含[清单](../../verification/platforms/matrix-inputs.csv)中未随仓库提供的 40 个 Rust 文件，两个 sexp_roots 对照由运行器从原始源码生成。清单记录替换 BENCH_N 之后的摘要。每台机器都应在仓库根目录运行，输出目录须为尚不存在的绝对路径。Windows 仍使用盘符根路径和 .exe。启用 --blocking 时，在外层限制整次运行时长。

```sh
"$dir/run" "$dir/matrix" "$k" --matrix "$RUST_DIR" --blocking
```

程序在编译前校验完整输入清单的 SHA-256，所有程序都通过输出检查后才开始预热。--check-only 可用于只构建并核对输出。统一复测不接受 --only。下方命令的三个参数均为运行结果目录，每个目录保留 inputs.csv、matrix.csv 和使用阻塞计时时生成的 wait-mode.txt。

```sh
"$dir/check" --matrix-platforms "$MAC_DIR" "$LINUX_DIR" "$WINDOWS_DIR"
```

检查器拒绝不同的等待模式、非原始输入清单、错误输出摘要、跨平台重复使用任一完整负载的计时行及不完整轮换。每项均从种子 3419 开始配对重采样，逐项对照历史命令。退出码与[三平台门槛](../../verification/platforms/README.md)相同。清单可以核对输入，无法认证执行机器和编译器版本。应另外记录原生架构、工具链和系统负载。

查看单平台的每项中位数、入选程序和 95% 配对区间，可用 `"$dir/check" --matrix-report "$MAC_DIR"`，也可以传入 Linux 或 Windows 的结果目录。该命令校验完整名单后按项输出 CSV。使用返回码判断文件是否完整，校验失败时丢弃已经打印的行。单平台报告不会给出三平台通过结论。

### 对矩阵中的单项追加两批复测

原矩阵先通过 `--matrix-platforms` 做完整性检查。出现性能未达标时仍可复测。两次复测各自使用与该项相同的程序名单、输入规模和等待模式，保留每批原始轮号。三个根目录下都应有 macos、linux、windows 子目录，分别包含 inputs.csv、等待模式标记（阻塞模式）及原始数据。原矩阵使用 matrix.csv，两批复测使用 partial.csv。

```sh
base=verification/platforms/6d57c58
extra=verification/sexp-matched/retest
"$dir/check" --matrix-retest sexp "$base" "$extra/first" "$extra/second"
```

该命令只分析指定项。它核对原清单摘要，从原清单提取对应的程序并核对六份复测清单，拒绝等待模式混用、整批计时行重复、轮换缺失或输出不符。每个平台合并三批原始耗时后计算中位数。每次重采样都在三批内部各自抽取等量的完整轮次，并重新选择最快的 K 与 Rust。报告给出 2000 次配对重采样的 95% 区间以及平台间跨度。合并结果用于补充分析，仍应报告每批结果，尤其是不同批次的达标结论发生变化时。

## 图遍历的 52 项补测

`--graph-local RUST_DIR` 保留 `--graph-stage` 的 51 个程序，另从 verification/graph-slice/locals 读取 row64.k。使用 [独立输入清单](graph-local-inputs.csv)。需另备同一组外部 Rust 对照，仓库中只提供其摘要。按[补测说明](../../verification/graph-52/README.md)重放。新选项的检查器接收包含 inputs.csv、partial.csv 和可选 wait-mode.txt 的目录。旧选项仍接收原始 CSV 路径。
