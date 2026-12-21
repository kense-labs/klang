# 原生 GCC 的向量化别名检查预算

四行滤波的内层循环同时访问六个源行与四个输出行。GCC 15.2 在 Linux ARM64 上报告，向量化所需的运行时别名检查数超过默认上限 15。将上限设为 64 后，该循环生成 16 字节和 8 字节向量路径，并按运行时别名检查选择路径。没有加入无别名假设。以 -fopt-info-vec-all 诊断时，两版生成的程序分别与不带诊断的对应二进制逐字节一致。

[驱动](../../src/k/build_driver.k)复用已捕获的版本信息。名称须为 gcc，风格须为 cc，版本输出须包含 Free Software Foundation，且现有识别函数须判断为 GCC。Clang 优先判定，防止名称为 gcc 的 Clang 接到 GCC 参数。未识别或缺少版本信息时保留原行为。[参数生成器](../../src/k/build_flags.k)在原生 -O3 启用，排除调试、覆盖率和 WASI。生成目标文件、链接及缓存标识使用同一选择逻辑。没有变更 C 运行时或 CI。

## 正确性检查

使用 dmoka bounded-model-check 的 freeze-rule.sh --check 复核[规则](rules.md)。可在仓库根目录运行以下检查。

```sh
z3 verification/gcc-alias/select.smt2
k --jit --stdlib stdlib verification/gcc-alias/check.k
k --jit --stdlib stdlib verification/windows-lto/check.k
z3 verification/blur/pixel.smt2
z3 verification/blur/rows.smt2
```

[选择模型](select.smt2)的结果为 unsat、sat、sat。它把版本文本识别抽象为布尔输入，检查原八位标志不变、参数数量与适用条件等价，并分别到达启用及 Clang 伪装为 gcc 的排除路径。[实现检查](check.k)使用真实的工具链结构、标志打包与参数生成，穷举六种名称及版本组合、四个优化等级、全部 256 种原始掩码，共 6144 例。逐项检查参数只出现预期次数，移除新参数后旧参数与排列完全一致。模型不证明后端优化器或任意第三方包装器正确。

原[像素及行界模型](../blur/README.md)六项查询均为 unsat。另在 Linux 用新编译器 -O3 --cpu=native --lto 比较四行版和原始九项卷积。以种子 61231 生成两个独立缓冲区，每像素取同一随机字的低字节和次低字节，保留随机边界。逐轮比较完整目标数组。边长 3 至 9、15 至 17、31 至 33、127 至 129、2047 至 2049，每种交替 16 次，共 304 次相等。

macOS 和 Linux 各自生成的自举 C 与头文件一致。macOS 再自举一次逐字节相同，七项 CTest 均通过。头文件没有变化。

## 编译和运行回归

[编译记录](ccreg.csv)按文件名排序，取原 688aff5 矩阵定规模的全部 37 个 K 程序。Linux ARM64 使用 GCC 15.2，前后编译器采用相同构建配置。两者先各编译一次 sum 预热，再以文件序号和轮次之和的奇偶切换先后次序，每个程序各编译四次。每次记录完整 build 进程纳秒数及产物 SHA-256。使用 --offline --standalone --stdlib stdlib -O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull。

148 次编译总耗时分别为 44.060 和 43.595 秒。四行版自身平均编译耗时从 288.0 增至 302.5 毫秒。其余 36 个程序对应产物逐字节哈希一致。该结论仅覆盖此次测量的程序、平台与编译器版本。

[六程序轮换](ccpair.csv)用[纯 K 驱动](compare.k)在独立临时目录执行，按首轮顺序传入路径，覆盖 out.txt。预热六轮，正式三十轮，按轮轮换起始位置，每次验证完整标准输出。无表头列依次为程序、轮次、位置和纳秒。原四行版中位数 47.284 毫秒，新版 11.133 毫秒，原始版 12.504 毫秒，行切片版 12.422 毫秒。该对照用于隔离参数影响。三平台验收另用完整九程序名单。

## 九程序验收

运行[单项复测](../../bench/diagnostics/run-medium.md)时使用 --linux-ffd7a64 RUST_DIR --only blur --blocking，目录需含原始 blur_four.rs 对照。每平台三个 K 和六个 Rust，预热三轮，正式轮换 36 轮，2048×2048 像素、16 次滤波。三平台的[输入清单](inputs.csv)一致。macOS 与 Linux ARM64 同机先后执行，Windows x64 使用 SSH 4090。macOS 和 Windows 的 Clang 数据由改动前的编译器采集，此次参数只应用于 GCC。Linux 使用新自举编译器。下表为完整进程中位数，单位毫秒。

| 平台 | 最快 K | 最快 Rust | Rust/K | 95% 区间 |
|---|---:|---:|---:|---|
| [macOS](macos.csv) | 20.019 | 25.540 | 1.276 | 1.198–1.353 |
| [Linux](linux.csv) | 11.279 | 11.823 | 1.048 | 1.035–1.062 |
| [Windows](windows.csv) | 2119.470 | 2119.534 | 1.00003 | 0.995–1.001 |

Windows 的 324 条记录全部超过 1900 毫秒。区间跨 1，未扣除任何时间。三平台比值差距 27.57%，验收未通过。该数据不能单独证明延迟发生在退出阶段。另保留 [Linux 改动前的独立批次](linux-before.csv)，其最快 K 为行切片版。两批运行时间不同，评估改动效果使用上面的同场交替对照。

```sh
d=verification/gcc-alias
k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- --case-platforms blur "$d/macos.csv" "$d/linux.csv" "$d/windows.csv"
```
