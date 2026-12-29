# K vs Rust vs C++ 深度评测规格（草案）

状态：**草案 v0.1（2026-12-01）**。本文件盘点已核实的命令、路径与历史数据，
并给出评测协议；它不包含任何新测量，本机尚未跑过任何新基准。

## 0. 一句话结论（来自已有数据）

- 对比**专家级 Rust**（`opt-level=3`、`lto=fat`、`codegen-units=1`、`panic=abort`、`-C target-cpu=native`），K（`-O3 --lto --cpu=native`）在 10 个配对 workload、Apple M6 上整体持平：`Rust/K = 1.169 [1.158, 1.181]`；其中 matched score `1.004 [0.986, 1.022]`、matched holdout `1.010`、idiomatic score `1.849 [1.820, 1.881]`（`bench/summary.md`，2026-11-28）。
- 对比**专家级 C++**（MSVC / clang-cl `/O2`）：K 几何均值 1.24x / 1.26x；对比**惯用 C++** 3.51x / 3.54x；对比**最佳安全 Rust**（`-O -C codegen-units=1`，无 LTO、无 native）1.13x / 1.19x（`bench/results.md`，2026-10-16，Windows / Ryzen 9950X3D）。
- K 的优势主要来自**数据表示**（变长枚举、内联字符串、4 字节相对引用、无 malloc / 无析构），不是代码生成；在平坦数值内核（`particles`、`blur` 行切片）上三者持平。

## 1. 已读取的历史数据摘要

### 1.1 `bench/results.md`（2026-10-16，Windows 11 / Ryzen 9 9950X3D / MSVC v145 + clang-cl 22.1.3 / rustc 1.98.0）

| 层级 | 几何均值（v145 / clang） | 内存比（大尺寸） |
|---|---:|---:|
| vs 惯用 C++（`unique_ptr`、`vector<string>`、`unordered_map`、`std::variant`） | 3.51x / 3.54x | 1.95x |
| vs 专家 C++（arena+索引、`string_view`、open addressing、CSR） | 1.24x / 1.26x | 1.32x |
| vs 最佳安全 Rust（Box 与 arena 两行取最快） | 1.13x / 1.19x | 1.25x |

逐项（vs Rust，clang 列）：`sum` 0.98、`push` 1.08、`strlist` 1.22、`records` 2.02（内存 3.98x）、`tree` 1.03、`interp` 1.29（内存 2.04x）、`graph` 1.32、`words` 1.74、`particles` 1.03、`sexp` 1.16（内存 2.43x）、`lru` 1.09（v145 下 0.81）、`scene` 1.02（v145 下 0.82）、`calc` 0.89、`bintrees` 1.16、`respond` 1.35、`blur` 1.12。

关键单点（大尺寸，`K ms / Rust ms`）：`calc` 481/491 vs 436（K 输）；`lru` 2760/2068 vs 2249；`scene` 460/371 vs 379；`bintrees` 206/204 vs 235；`graph` CSR 699/617 vs 811；`respond` 内联 DTO 507/491 vs 1338（Rust DTO）。

BCE 实测（`bench/results.md` "Bounds-check elimination, measured"）：`blur` 20/20 消除 → v145 +82%，clang +3%；`blur_rows` 20/20 + 8/8 → v145 +191%；其余 ≤ ±7%（噪声）。JIT（TinyCC）行比编译行慢 1.96x–31.9x（几何均值 3.48x），不参与跨语言对比。

### 1.2 `bench/summary.md`（2026-11-28，Apple M6，配对设计）

- K：`k -O3 --lto --cpu=native`；Rust：rustc 1.98.1，`opt-level=3, lto="fat", codegen-units=1, panic="abort", -C target-cpu=native`；7 对测量（2 对预热）。
- 聚合（`Rust/K`，>1 表示 K 更快）：overall 1.169、matched score 1.004、matched holdout 1.010、idiomatic score 1.849。
- 逐项（大尺寸）：`sum` 1.019、`calc` 0.912、`graph-csr` 1.053、`logscan` 0.981、`blur-rows` 1.020、`sexp-owned` 1.336、`lru-open` 0.991、`file-copy` 1.025、`respond-dto` 2.041、`word-count` 1.836。

### 1.3 `bench/benchmarks.tsv`（`run_bench.py` 清单）

16 个基准 × 3 个尺寸，共 90 行实现：K 24 行（含变体）、C++ 23 行（`VARIANT` 0–2）、Rust 30 行。尺寸列 small / medium / large，例如 `sum` 1M / 16M / 128M、`tree` 深度 16 / 20 / 24、`lru` 2M / 8M / 32M、`blur` 1024 / 2048 / 8192。

### 1.4 外部套件 README（历史，Windows / Ryzen 或 WSL2）

| 套件 | 范围 | 历史结论 |
|---|---|---|
| PLB（`bench/plb/README.md`） | 19 题，K vs PLB 自带 Rust / C / C++ | `binarytrees` 15.0x、`coro-prime-sieve` 22.7x、`pidigits` 5.9x 领先；`nbody` 0.78、`secp256k1` 0.93 落后；多线程 `fasta` 3.16x、`spectral-norm` 1.47x |
| plb2（`bench/plb2/README.md`） | 4 题，clang `-O3 -fwrapv -flto` vs `rustc -C opt-level=3` | `matmul` 2.01x / 2.42x 领先（靠 `simd fn`；C 加 `-march=native` 后持平）；`nqueen` / `sudoku` / `bedcov` 持平或落后 3%–14% |
| bddicken（`bench/bddicken/README.md`） | 4 题 | `loops` 3.1x、`levenshtein` 1.82x vs C；`hello-world` 0.96（启动持平） |
| kostya/LangArena（`bench/kostya/README.md`） | 50 题 | 需要 `$LANGARENA` 外部 checkout，本机未配置 |

## 2. 工具可用性检查（2026-12-01，Apple M6 / macOS 27.2.1 / 32 GB）

| 工具 | 状态 | 备注 |
|---|---|---|
| `k` | `build/k` = `k v0.2.1-dirty (runtime 5bcb926dbbed)` | **Debug 构建**（`CMAKE_BUILD_TYPE=Debug`、`K_ENABLE_CORDIS=OFF`、`K_BUILTIN_LIBS=all`）。`k doctor` 9 通过 / 1 警告（WASI 未配置）。`~/.klang/current/k` 是 v0.1.0，过旧，不可用于评测 |
| `rustc` | 默认 toolchain `stable` **损坏**（`error: missing manifest`）；可用：`1.98.1`（`48a229cea`，与 `paired_workloads.json` 锁定 commit 一致）、`1.98.0`、`1.99.1`、`nightly 1.102`，路径 `~/.rustup/toolchains/<name>/bin/rustc` | `paired.py` 校验 rustc commit-hash，必须用 1.98.1 |
| `cargo` | `/opt/homebrew/opt/rustup/bin/cargo` | `paired.py` 用 `rustc.with_name("cargo")` 取同 toolchain 的 cargo |
| `clang` | `/usr/bin/clang` = Apple clang 21.0.0（clang-2100.4.1.1），target `arm64-apple-darwin27.2.0` | `tc.find_ccs()` 只发现 `clang`（`/usr/bin/gcc` 是 clang shim，不算真实 gcc） |
| `cmake` / `ninja` | 4.5.1 / 已安装 | Release 构建用 |
| Python | 系统 3.9.6：`paired.py`、`inference_gateway.py`、`paired_inputs.py` 因 `hashlib.file_digest` **不可用**；`/opt/homebrew/bin/python3.12` 3.12.16 可用（也是 `K_TEST_PYTHON`） | 一律用 `python3.12` |
| `hyperfine` | **缺失** | 可 `brew install hyperfine`；现有脚本自带交错计时，不依赖它 |
| `mimalloc` / `jemalloc` | **缺失**（无 brew 包、无 dylib） | 分配器交叉实验暂不可做；见 §6 |
| `xctrace` | `/usr/bin/xctrace`（Xcode） | 可做 Time Profile / Allocations；`perf`、`cargo-flamegraph`、`llvm-mca` 缺失 |
| `lldb` | lldb-2103.0，`lldb-dap` 可用 | 反汇编 / 查看生成代码 |
| WASI SDK | 未配置 | wasm 目标不在本规格范围内 |

## 3. 已核实的命令与签名

### 3.1 主套件：`bench/run_bench.py`

```
python3.12 bench/run_bench.py --exe build-release/k --out bench/gen/results.json
python3.12 bench/run_bench.py --exe build-release/k --only tree,sexp --sizes large --reps 5
python3.12 bench/run_bench.py --exe build-release/k --toolchains clang
python3.12 bench/run_bench.py --skip-build            # 复用已构建产物
python3.12 bench/run_bench.py --report-only           # 从 gen/results.json 重新生成 results.md
python3.12 bench/run_bench.py --compare PATH          # 对比已保存 results.json，不写文件
python3.12 bench/run_bench.py --no-jit                # 跳过 TinyCC 行
```

参数：`--only`、`--sizes small,medium,large`、`--toolchains`（默认全部发现）、`--reps`（默认 3）、`--exe`、`--out`、`--skip-build`、`--report-only`、`--no-jit`、`--compare`、`--compare-sizes`。
基线：K `k -O2 --standalone -D K_STACK_RESERVE=2147483648ull`；C++ `-O2`（MSVC `/O2`）`-D BENCH_N=<n> -D VARIANT=<v>`；Rust `rustc -O -C codegen-units=1`。计时：整进程 wall time，2 次预热后取 `--reps` 次最佳；峰值内存 `ru_maxrss`（macOS 为字节）。校验：所有实现的 checksum 行必须一致。

### 3.2 配对 K vs Rust

在仓库根目录运行 `python3 bench/run_bench.py paired --help` 查看参数。以下为 macOS 示例，先将 `K_RELEASE` 设为已安装的 K 发布目录。

```
RUSTC=~/.rustup/toolchains/1.98.1-aarch64-apple-darwin/bin/rustc
python3 bench/run_bench.py paired \
  --exe "$K_RELEASE/k" --cc /usr/bin/clang --rustc "$RUSTC" \
  --out bench/gen/paired-$(date +%Y%m%d) --extreme-rust \
  --k-flags "-O3 --lto --cpu=native" --reps 7 --warmup 2
```

必填：`--exe`（必须是**安装后的 release 布局**，同目录含 `stdlib/` 与 `tcclib/`）、`--cc`、`--rustc`、`--out`（目录不得已存在）。可选：`--manifest`（默认 `paired_workloads.json`，锁定 `rust_commit 48a229c…`）、`--reps`（默认 7，≥3）、`--warmup`（默认 2，≥1）、`--first k|rust`、`--no-jit`、`--extreme-rust`、`--k-flags`（默认 `-O2`）、`--workloads`（逗号分隔子集）。
注意：`paired.py` 会清掉 `RUSTFLAGS`、`CFLAGS` 等环境变量，固定 `MACOSX_DEPLOYMENT_TARGET=13.3`，并校验 `manifest_sha256` 与 rustc `commit-hash`。

### 3.3 BCE A/B 与 fuzz：`bench/bce_ab.py`、`bench/bce_fuzz.py`

```
python3.12 bench/bce_ab.py --exe build-release/k --reps 4            # 13 个有索引表达的基准
python3.12 bench/bce_ab.py --exe build-release/k --names graph,words --dir bench/gen/bce
python3.12 bench/bce_fuzz.py --exe build-release/k --seed 1 --count 200
```

`bce_ab.py`：`--names`（默认 `graph,graph_csr,words,strlist,sexp,records_var,lru,scene,calc,respond,blur,blur_assert,blur_rows`）、`--reps`（默认 4）、`--exe`、`--dir`。它把 `checkfree` 标注从诊断副本剥掉后用 `--no-bce` 重建，同时打印编译器自己的 `--bce-lines` 消除计数。

### 3.4 外部套件

| 套件 | 命令 | 前置条件 |
|---|---|---|
| plb2 | `python3.12 bench/plb2/compare.py build` / `run --only matmul --langs klang,c,c-native` / `report` | 外部 checkout `../plb2` 或 `$PLB2`；C `-O3 -fwrapv -flto`，Rust `-C opt-level=3`，K 的 C `-O3 -w`；`--cpus` 默认 16-31（**本机需改为 `all`**） |
| PLB | `python3.12 bench/plb/plb.py build` / `test` / `bench nbody --reps 5` / `report --markdown` | `$PLB` checkout + `pip install pyyaml`；默认 `-O3 -march=broadwell`（**本机 arm64 需显式 `--cflags`**） |
| bddicken | `python3.12 bench/bddicken/compare.py` | `$BDDICKEN` checkout |
| kostya/LangArena | `python3.12 bench/kostya/compare.py build` / `test` / `run --reps 3` | `$LANGARENA` checkout |
| 池 / 切片微基准 | `python3.12 bench/slot_pool.py --exe …`、`slice_pool.py --exe …`、`pool_workloads.py --exe … --baseline … --arena … --kostya …` | `--compilers clang,jit`（无 msvc）；`--cpus` 本机用 `all` |

### 3.5 编译器自身

```
cmake -S . -B build-release -G Ninja -DCMAKE_BUILD_TYPE=Release -DK_BUILTIN_LIBS=
cmake --build build-release --parallel
./build-release/k version
./build-release/k build x.k -O3 --lto --cpu=native --stats --bce-lines -v
./build-release/k toolchain
```

`k build` 选项：`-O0/-O1/-O2/-O3`（内联级别；`-O3` 才用 C `-O3`）、`--lto`、`--cpu=native`、`--no-bce`、`--bce-lines`、`--stats`、`--standalone`、`--cc`、`--stack-reserve`、`--dry-run`、`-v`。

## 4. 基线 flags（必须钉死）

| 层 | "最快" 配置 | "惯用/默认" 配置 |
|---|---|---|
| K | `k build -O3 --lto --cpu=native`（配对套件同） | `k -O2`（`run_bench.py` 默认） |
| Rust | `-C opt-level=3 -C lto=fat -C codegen-units=1 -C panic=abort -C target-cpu=native`（`run_bench.py paired --extreme-rust`；通过 Cargo `[profile.release]`） | `rustc -O -C codegen-units=1`（`run_bench.py` 默认） |
| C++ | `clang++ -O3 -march=native -flto -DNDEBUG -std=c++20`（macOS arm64；无 MSVC） | `clang++ -O2 -std=c++20`（`run_bench.py` 默认） |
| 分配器 | 三者统一：系统 malloc（macOS `libmalloc`）或统一挂 mimalloc（当前缺失，见 §6） | 同左 |
| 库对齐 | JSON：`json::Reader` / `json::parse` vs serde（kostya2）；哈希：std `hash` vs FNV-1a（C++ / Rust 开放寻址行）；正则：std `regex` vs regex-lite / RE2 | 外部套件各自的 Makefile 规则 |

### 库对齐规则

1. 一个 workload 内，所有实现的 **checksum 必须一致**，否则该行作废（`run_bench.py` 与 `paired.py` 都强制）。
2. 比较时只取 **同层级**（惯用 vs 惯用、专家 vs 专家）；跨层比较只用于说明"表示差异"。
3. 外部套件（PLB、plb2、kostya、bddicken）按各自规则编译，不改 flag，只记录。
4. 分配器：macOS 上三方都用系统分配器，已对齐；跨平台复现时若一方换分配器，另一方也必须换。

## 5. Workload 清单

### 5.1 主套件（`benchmarks.tsv`，16 基准 × 3 尺寸）

`sum`、`push`、`strlist`（分配从轻到重）；`records`、`tree`、`interp`（树 / 枚举）；`graph`（linked vs CSR）、`words`（3 种哈希策略）、`particles`（AoS / SoA / per-component）、`sexp`、`lru`、`scene`、`calc`（含错误路径）、`bintrees`、`respond`（DTO vs streaming）、`blur`（flat vs rows）。

### 5.2 配对套件（`paired_workloads.json`，10 组 × 2 尺寸；id / family / tier / role / K / Rust / sizes）

| id | family | tier | role | K | Rust | sizes |
|---|---|---|---|---|---|---|
| sum | numeric | matched | score | sum.k | sum.rs | 1M / 16M |
| calc | parsing | matched | score | calc.k | calc_arena.rs | 100k / 400k |
| graph-csr | structures | matched | score | graph_csr.k | graph_csr.rs | 100k / 500k |
| logscan | io | matched | score | logscan.k | logscan.rs | 100k / 2M |
| blur-rows | numeric | matched | holdout | blur_rows.k | blur_windows.rs | 1024 / 2048 |
| sexp-owned | parsing | idiomatic | holdout | sexp.k | sexp_box.rs | 20k / 100k |
| lru-open | structures | matched | holdout | lru.k | lru_open.rs | 2M / 8M |
| file-copy | io | matched | holdout | file_copy.k | file_copy.rs | 1 MiB / 8 MiB |
| respond-dto | rendering | idiomatic | score | respond.k | respond_dto.rs | 100k / 400k |
| word-count | structures | idiomatic | score | words_dictionary.k | words_hashmap.rs | 500k / 4M |

### 5.3 外部套件

| 套件 | 目录 | 题数 | 已有 K 实现 |
|---|---|---|---|
| PLB | `bench/plb/` | 19 | `binarytrees`、`coro-prime-sieve`、`edigits`、`fannkuch-redux`、`fasta`、`helloworld`、`json-serde`、`knucleotide`、`lru`、`mandelbrot`、`merkletrees`、`nbody`、`nsieve`、`pidigits`、`regex-redux`、`secp256k1`、`spectral-norm`（含 `-m` 多线程变体） |
| plb2 | `bench/plb2/klang/` | 4 | `nqueen`、`matmul`、`sudoku`、`bedcov` |
| bddicken | `bench/bddicken/` | 4 | `fibonacci`、`loops`、`levenshtein`、`hello-world` |
| kostya/LangArena | `bench/kostya/klang/` | 50 | 需外部 checkout |
| kostya/benchmarks | `bench/kostya2/` | 5 | `brainfuck`、`base64`、`json`、`matmul`、`primes` |
| 微基准 | `bench/slot_pool.py`、`slice_pool.py`、`pool_workloads.py`、`root_structs.py`、`fork_cost/` | — | 池 / 切片 / 线程 spawn 成本 |

## 6. 指标主次与硬件口径

### 6.1 指标（主 → 次）

1. **wall time 中位数 + 95% CI**（配对设计：`paired.py` 的 7 对，报 bootstrap CI）。
2. **几何均值比值**（跨 workload，同层级内）。
3. **峰值 RSS**（`ru_maxrss`）。
4. **BCE 消除计数与 A/B 增益**（`--bce-lines`、`bce_ab.py`）。
5. **生成 C 的向量化情况**（`clang -Rpass=loop-vectorize`，需手动跑 `k build -v` 取 C 路径）。
6. **编译时间**（`paired.py` 的 `report.json` 已记录 build cost；`pool_workloads.py --compile-reps`）。
7. **启动地板**（`run_bench.py` 已内建空进程计时；`bddicken` 的 `hello-world`）。
8. **线程扩展性**（`fork_cost/spawn_cost.k`，1→31 workers；PLB `-m` 变体）。

### 6.2 硬件与运行口径

- 机器：Apple M6，`hw.ncpu=12`，`sysctl hw.perflevel0.physicalcpu=2`（`Performance`）+ `hw.perflevel1.physicalcpu=4`（`Super`）为 macOS 对该芯片的分组口径，32 GB，macOS 27.2.1。
- 无 `perf`；微架构计数器用 `xctrace record --template 'Time Profiler'`，或改在 Linux 容器跑 `perf stat`。
- 不绑核（macOS 无 `taskset`；`slot_pool.py --cpus` 等脚本在本机传 `all`）。
- 预热：每个 binary 至少 2 次丢弃运行（macOS 首次执行有签名 / 页面加载开销）。
- 配对交错：A/B/A/B，`--first` 交替；报告 best-of-N 时同时报中位数。
- 正确性闸门：checksum 不一致 → 整行作废；`paired.py` 还校验输入文件 `sha256`。
- 报告字段：flags 原文、toolchain 版本（`rustc -Vv`、`clang --version`、`k version`）、输入规模、输出 checksum、median / MAD、RSS、日期、机器。

## 7. 本机评测前置缺口（阻塞项）

| 缺口 | 影响 | 处理 |
|---|---|---|
| 无 Release 构建 `k` | Debug 编译器跑 JIT 行无意义；AOT 行的 C 由 clang 编译，不受影响 | 先 `cmake -S . -B build-release -DCMAKE_BUILD_TYPE=Release` 并安装（`scripts/package_release.py`） |
| `paired.py` 需要**安装布局**（`stdlib/` + `tcclib/` 同级） | `--exe build-release/k` 会被 `ap.error` 拒绝 | 用 `scripts/package_release.py` 生成 release 目录，或手工建 `stdlib`、`tcclib` 软链 |
| `rustc` 默认 toolchain 损坏 | `run_bench.py` 的 `tc.find_rustc()` 指向坏的 `stable` | 显式传 `~/.rustup/toolchains/1.98.1-…/bin/rustc`；或 `rustup default 1.98.1` |
| `hyperfine`、`mimalloc`、`jemalloc`、`perf` 缺失 | 分配器交叉与硬件计数器实验不能做 | `brew install hyperfine mimalloc`；perf 需 Linux 容器 |
| 外部 checkout（`$PLB`、`$PLB2`、`$BDDICKEN`、`$LANGARENA`）均未配置 | 外部套件不能复现 | 按需 clone 到 `kense/` 同级 |
| `plb.py` 依赖 `pyyaml` | PLB 脚本无法启动 | `python3.12 -m pip install pyyaml` |

## 8. 执行顺序（后续阶段）

1. 构建 Release `k`，生成安装布局；`rustup default 1.98.1` 或显式路径。
2. `python3.12 bench/run_bench.py paired … --extreme-rust --k-flags "-O3 --lto --cpu=native"`，复现 2026-11-28 的 10 组配对（预期 overall ≈ 1.17）。
3. `python3.12 bench/run_bench.py --exe <release k> --toolchains clang`，得到本机 16 基准全表（C++ 列只有 clang）。
4. `bce_ab.py` + `bce_fuzz.py`，记录 BCE 覆盖率与增益。
5. 按 §6 的优先级补：RSS、编译时间、启动地板、`spawn_cost.k`、`xctrace` 剖析。
6. 如需"最快 C++"：额外手工用 `clang++ -O3 -march=native -flto -DNDEBUG` 重建 `bench/cpp/*.cpp`（`VARIANT=1/2` 专家行），对比 K `-O3 --lto --cpu=native`。
7. 分配器交叉（装 mimalloc 后）：三方各跑 `strlist`、`sexp`、`lru`、`bintrees`。
8. 汇总为 `bench/EVAL_REPORT.md`，含 flags 原文、机器、日期、checksum 一致性声明。
