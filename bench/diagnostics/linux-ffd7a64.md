# Linux ARM64 扩展对照 ffd7a64

K 和仓库内基准取自 ffd7a64。[161 个程序](linux_medium.k)全部通过输出检查，计时中继续逐次核对。37 个 K 候选、62 个 Rust 候选各自的最快中位数用于比较，Rust 同时测 Fat 和 Thin LTO。K 的中位数有 13/16 项较低。按每轮配对重采样，9 项区间完全高于 1，图遍历完全低于 1，其余 6 项包含 1。Rust/K 等权几何平均 1.12424，区间 [1.09629, 1.13620]。

[原始 5880 条计时](linux-ffd7a64.csv)可用[复测工具](run-medium.md)回放。重建需要[清单](linux-inputs-ffd7a64.csv)中的 32 份临时 Rust 文件，未提交到仓库。对应本地归档 klang-ffd7a64-rust-inputs.tar 的 SHA-256 为 `06f42c5dfb936e509899a050adc9e04bb1206474403718e32d549a6cd12235b6`。

```sh
build/k --jit --stdlib stdlib bench/diagnostics/verify_0ac0f59.k -- bench/diagnostics/linux-ffd7a64.csv --linux-ffd7a64
```

平台为 Apple Silicon 上的 Linux aarch64 容器，GCC 15.2.0、rustc 1.100.1。自举编译器以 Release、-O0 -DNDEBUG 构建，两份阶段一文件均与仓库一致。被测 K 程序使用 -O3 --cpu=native --lto。Rust 使用 opt-level=3、target-cpu=native、codegen-units=1、panic=abort。各程序未单独绑核，宿主并非独占。与早期固定 CPU 的 Zig cc 测量相比，编译器、候选集和运行环境都不同，不能据此推算版本提速或回退。

|负载|轮数|最快 K|毫秒|最快 Rust|毫秒|Rust/K|95% 区间|
|---|---:|---|---:|---|---:|---:|---:|
|sum|30|K/sum.k|32.912|fat/sum.rs|32.920|1.00022|[0.99996, 1.00092]|
|push|33|K/push_grouped.k|32.913|fat/plocal.rs|33.024|1.00337|[1.00024, 1.09979]|
|strlist|30|K/strlist.k|74.923|thin/strlist_borrowed.rs|77.800|1.03840|[0.99980, 1.03995]|
|records|30|K/records_var.k|80.929|fat/records.rs|116.926|1.44479|[1.39908, 1.46313]|
|tree|30|K/tree.k|18.012|fat/tree_arena.rs|26.929|1.49503|[1.28919, 1.50221]|
|interp|30|K/interp.k|5.945|thin/interp_arena.rs|5.959|1.00247|[0.99875, 1.03749]|
|graph|48|K/graph_index.k|56.956|fat/rpre64.rs|53.598|0.94105|[0.84959, 0.99355]|
|words|30|K/words.k|223.358|fat/words_open.rs|294.221|1.31726|[1.24176, 1.43967]|
|particles|30|K/particles_scalar.k|134.893|fat/particles_scalar.rs|155.484|1.15264|[1.09900, 1.18553]|
|sexp|30|K/sexp_links.k|328.773|thin/sexp_arena.rs|368.891|1.12202|[1.09172, 1.14945]|
|lru|33|K/lru_tail.k|111.000|thin/rwalk.rs|104.880|0.94487|[0.72667, 1.12489]|
|scene|30|K/scene.k|41.924|fat/scene_arena.rs|44.883|1.07058|[1.00238, 1.07173]|
|calc|30|K/calc.k|104.906|thin/calc_arena.rs|105.504|1.00571|[0.99421, 1.02776]|
|bintrees|30|K/bintrees.k|41.982|thin/bintrees_arena.rs|62.873|1.49761|[1.42040, 1.56741]|
|respond|30|K/respond_stream.k|131.827|fat/respond_stream.rs|155.826|1.18205|[1.11812, 1.24696]|
|blur|36|K/blur_rows.k|14.921|thin/blur_windows.rs|14.915|0.99958|[0.99831, 1.00019]|

计时包含启动和标准输出重定向。Linux 下启用超时的 k_os_wait 每次未完成时休眠 1 ms。毫秒附近的差异可能受到轮询影响，尤其是 sum 和 blur。各组 2000 次重采样只反映本次执行内的波动，未做多重比较校正。图遍历仍有明确差距，LRU 的区间较宽。该测量不证明跨架构或所有负载领先。
