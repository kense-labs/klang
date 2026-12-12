# Linux 自举与跨架构输出检查

使用 6552939 及 [1cfbfc0 中等规模清单](linux-1cfbfc0.md)的 26 个 K 程序。每项对照上轮 Linux ARM64 的标准输出 SHA-256。[结果表](linux-outputs-6552939.csv)每行记录一个程序。此处只检查构建和输出，未计时。

## Linux ARM64 自举

在 Linux aarch64 容器内使用 CMake 3.31.6、GCC 15.2.0、Release 和 K_BUILD_LSP_TESTS=ON。未传入外部 K 编译器。原提交的 bootstrap、构建目录 generated/stage1 和新编译器生成的 stage2 三处逐字节一致，源文件摘要为 8165ebb0e0817e9d801ce86684a3654ae4d2f4dfe6ca270ab2695f0e17375fda，头文件为 2ea5baf24ef7fe0df20e4643f466f3280a2bd51017dbcbaf070123abc94051f3。18 项自举测试通过。

```sh
ulimit -s 65536
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DK_BUILD_LSP_TESTS=ON
cmake --build build -j5
mkdir -p stage2
build/k -o stage2/k_selfhost.c --standalone --header stage2/k_selfhost.h --stdlib stdlib -O2 src/k/selfhost.k
for ext in c h; do
    cmp "bootstrap/k_selfhost.$ext" "build/generated/stage1/k_selfhost.$ext"
    cmp "bootstrap/k_selfhost.$ext" "stage2/k_selfhost.$ext"
done
ctest --test-dir build --output-on-failure -j2
```

完整 CTest 中 scripts_test 需要 Git 索引。初次在不含 .git 的归档运行时失败，按该提交的跟踪清单建立索引后通过。cli_commands_test 暴露 tset 建议为 tree 的问题，在 macOS 也能复现。

## x86-64 转译

使用 macOS 上的 K 编译器输出独立源码，Zig 0.16.0 的 cc 从 ARM64 交叉编译。Linux amd64 容器通过 Rosetta 运行。此环境不能给出原生 x86-64 的速度或兼容性结论。

- 默认 x86_64-linux-gnu 动态链接，26 个程序直接启动均退出 139，最小的打印 42 程序也可复现。显式调用 /lib64/ld-linux-x86-64.so.2 运行原二进制文件，26 项都通过。
- 添加 -Wl,-u,__data_start 后 26 项全部直接运行通过。readelf -Wl 显示末个 LOAD 段的文件字节数从 0 变成 4，符号表包含 __data_start。另一组使用 -Wl,--no-gc-sections 也全部通过。以上结果没有确定故障属于哪个组件，未更改默认链接配置。
- 改用 x86_64-linux-musl 和 -static 后 26 项也直接通过。

## CLI 修复后复查

原版 CLI 将 tset 的建议选成 tree。修正[评分](../../verification/cli-score/README.md)后，用更新的种子以 -O0 -DNDEBUG 编译 stage0，再以它作为 K_BOOTSTRAP_EXE 构建 Release。两轮的 stage1 和 stage2 都与更新种子逐字节相同。macOS 独立生成结果也相同。新源文件 SHA-256 为 72a277f9371292793ceaeebb77b67dc96e3f275309ab8e0f35806d7a022f19e7，头文件未变。快速构建通过全部 7 项 CTest。Release 并行运行时 scripts_test 报告采集期间 k_box3d 变化，完整串行复跑 7 项全部通过。Release 再次验证 ARM64 上的 26 份输出。

## 复测方法

取 bench/benchmarks.tsv 第五列替换对应程序的 BENCH_N，保留同目录的 rng.k。下例中 name 是 K 文件主名。每次构建、执行都要独立检查退出码，检查器只核对输出摘要。将所有 k_主名.out 放入同一个目录。

```sh
set -e
k build --offline --standalone --stdlib stdlib --cpu=native --lto -O3 -D K_STACK_RESERVE=2147483648ull -o "k_$name" "$name.k"
"./k_$name" > "k_$name.out"
# 转译环境可改用以下构建命令
k -o "$name.c" --standalone --stdlib stdlib -O3 "$name.k"
zig cc -target x86_64-linux-gnu -O3 -flto -Wl,-u,__data_start -DK_STACK_RESERVE=2147483648ull "$name.c" -lm -pthread -o "k_$name"
# 从仓库根目录检查一组输出
k build --offline -O3 --standalone --stdlib stdlib -o /tmp/verify-times bench/diagnostics/verify_0ac0f59.k
/tmp/verify-times --linux-outputs "$outputs"
```
