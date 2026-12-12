# 小写词表的 32 字节空格扫描

bits.k 沿用 words_step.k 的生成器、偏移数组和哈希表。针对生成器的 ASCII 小写字母与空格，取每个字节从零开始的第 6 位。该位在小写字母中为 1，在空格中为 0。将反转后的八个标志放在各字节的最低位，利用 u64 回绕乘法把标志收集到乘积高字节。四个结果组成 32 位位图，逐个取最低置位并清除，按原顺序输出偏移。末尾不足 32 字节逐字节比较。不能把这种分类用于任意文本。

## 扫描与计数检查

从实测候选中抽取扫描器，在长度 0 至 96 下逐一测试 256 种空格位图，各组八字节轮换位图以检测错位。直接记录生成时的空格下标作参考，共 24832 个样例。

```sh
set -eu
tmp=$(mktemp -d)
d=verification/words-step/bits
{
    echo 'import std;'
    sed -n '/^inline fn spaces/,/^}/p' "$d/bits.k"
    echo 'fn scan(text: u8[:], expected: u32[:]) {'
    sed -n '/    var words:/,/    \/\/ Probe with both/p' "$d/bits.k" | sed '$d'
    echo '    assert(words.len == expected.len);'
    echo '    for i in words.len { assert(words[i] == expected[i]); }'
    echo '}'
    cat "$d/boundaries.k"
} >"$tmp/scan.k"
k --jit --stdlib stdlib "$tmp/scan.k"
```

macOS 上另按[上级目录](../README.md)的字典差分命令把输入程序换成 bits.k，正常哈希和强制碰撞各六种规模均通过。使用 reference.k 核对整段文本和每个偏移，macOS 覆盖 0 至 10、15、32、127、4096、32768 和 4000000 个单词。Linux 复核了 4000000 个单词，输出为 4000000、287555、472050912。上述测试只覆盖有限输入。

## 同算法复测

使用 [compare.k](../../particles-screen/compare.k) 检查每次完整输出，预热八轮，轮换四十轮。原版采用 6d57c58 统一复测中的 words_step 程序，另外加入 32 和 64 字节同算法 Rust 对照，每份 Rust 对照保留 Fat、Thin LTO。外部对照只归档输入哈希。固定 K 的 32 字节候选，按轮配对重采样 2000 次，每次重新选择最快 Rust。计时包含启动与退出，原始文件没有输出摘要，仅限初筛。

|环境|原 K 毫秒|bits 毫秒|最快 Rust 毫秒|Rust/K 与 95% 区间|
|---|---:|---:|---:|---|
|macOS ARM64|83.449|69.949|104.792|1.498 [1.454, 1.536]|
|Linux ARM64|90.489|73.349|71.505|0.975 [0.887, 1.007]|
|Windows 4090 主机|257.404|227.271|252.138|1.109 [1.093, 1.116]|

三个平台都通过 24832 个扫描样例，4090 也通过了 400 万词的文本和偏移对照。三平台的源码摘要一致。相对原 K 的中位耗时降幅分别约为 16.2%、18.9% 和 11.7%。Linux 对最快 Rust 仍落后，且跨平台比值跨度约 53.7%。保留为独立候选，未替换正式程序，也未纳入 6d57c58 的统一成绩。

```sh
d=verification/words-step/bits
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```
