# 固定宽度读取单词键

[纯 K 候选](masked.k)保留[位图扫描](../bits/README.md)和线性探测。原版构造键时按长度分三路读取。候选在分词完成后追加 16 个零字节，按每个词的起点读取两个小端 u64。两个掩码只保留词内的字节，第二个整数的最高字节记录长度。生成器限定词长为 3 至 14，结束位置指向空格。追加的零不参与分词。只适用于上述生成器，不能作为任意输入的分词接口。

## 400 万词复测

[计时程序](../../particles-screen/compare.k)预热九轮，轮换 45 轮。顺序为 masked、bits、words_step 三个 K 程序和 bits32、bits64、words_step 的 Fat 与 Thin LTO 六个 Rust 对照。复用前一轮的八个程序，新增候选按原矩阵参数构建。三平台均核对了[源码摘要](inputs.sha256)。Rust 对照沿用原先的键构造，没有使用新的双掩码布局。每次检查退出码和完整非空输出。CSV 列为路径、轮次、位置和耗时纳秒，未记录输出摘要。Windows 通过 SSH 在 4090 主机实测，保留一条超过一秒的样本。Mac 与 Linux 共用 ARM64 硬件，依次测试。

下表给出毫秒中位数。固定候选，每次重采样按轮配对并重新选择最快 Rust，2000 次得到 95% 区间。

|平台|words_step|bits|masked|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---:|---:|---:|---|
|macOS|80.413|66.599|59.107|97.857 bits64 Thin|1.656|1.649–1.664|
|Linux|87.804|71.975|63.532|68.710 bits64 Fat|1.082|0.978–1.114|
|Windows|255.837|227.428|217.480|249.649 bits32 Fat|1.148|1.129–1.168|
|Linux 复测|83.465|68.216|60.252|64.708 bits64 Fat|1.074|1.070–1.079|

三平台候选中位数都低于原位图版。Linux 首轮区间跨 1。平台跨度首轮约 53.1%，采用 Linux 复测约 54.2%，均超过 10%。仅归档独立试验，不替换原名单或更新完整矩阵成绩。

## 重放

```sh
d=verification/words-step/masked
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
k --jit --stdlib stdlib "$d/check.k" -- linux "$d/linux-repeat.csv"
```

45 轮的中位数为排序后第 23 项。构造 1 至 45 毫秒的递增样本，九项均返回 23 毫秒。删除一行、改错位置、耗时置零和替换程序名均被拒绝。四份复测记录的原生与 JIT 输出一致。原有 push-sixteen、words-step/bits 和 particles-screen/horizontal/joint 三组共九份记录在修改前后输出相同。

## 有限差分检查

macOS 抽取同一段掩码和读取代码，覆盖 12 种长度、16 种起点对齐和 256 个字节初值，检查 49152 次。逐字节核对载荷、词外字节清除和长度恢复。这些测试没有穷举所有单词，也没有证明整个算法。

```sh
set -eu
d=verification/words-step/masked
tmp=$(mktemp -d)
{
    echo 'import std;'
    echo 'fn read_key(text: u8[:], lo: i64, hi: i64) -> u64, u64 {'
    sed -n '/    var low:/,/    let nslots =/p' "$d/masked.k" | sed '$d'
    sed -n '/        let n = hi - lo;/,/        let b = /p' "$d/masked.k"
    echo '    return a, b;'
    echo '}'
    echo 'fn main() {'
    cat "$d/keys.k"
} >"$tmp/test.k"
k --jit --stdlib stdlib "$tmp/test.k"
```

在分词之后、追加零字节之前逐字节核对生成文本和所有分隔位置。另用字节串字典逐项核对计数。强制碰撞时从最后一槽起探测，覆盖回绕。三个平台对同样 13 份生成的测试程序均通过 JIT 检查，结果按输入规模比对一致。正常哈希的 400 万词输出为 4000000、287555、472050912。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for mode in normal collide; do
    patch=''
    sizes="0 1 15 127 4096 32768 4000000"
    if [ "$mode" = collide ]; then
        patch='s/var idx = hash_mix.*;/var idx = mask;/'
        sizes="0 1 15 127 4096 32768"
    fi
    for n in $sizes; do
        sed -e 's/import rng;/import rng; import dictionary;/' -e "$patch" -e "s/let N = 4000000;/let N = $n;/" \
          -e 's/for padding_index/check_text(text[..], words[..]); for padding_index/' \
          -e 's/var lo = 0;/var lo = 0; var reference = dictionary<u8[:], i32> {};/' \
          -e 's/let n = hi - lo;/let key = text[lo..hi]; let n = hi - lo; reference.update(key, 0) { it += 1; }/' \
          -e 's/distinct++;/distinct++; assert(reference.count == distinct); assert((reference.get(key) ?? 0) == 1);/' \
          -e 's/slots\[idx\].count++;/slots[idx].count++; assert(reference.count == distinct); assert((reference.get(key) ?? 0) == slots[idx].count);/' \
          -e 's/print(words.len);/assert(lo + 16 == text.len); assert(words.len == N); print(words.len);/' \
          verification/words-step/masked/masked.k >"$tmp/test.k"
        cat verification/words-step/reference.k >>"$tmp/test.k"
        k --jit --stdlib stdlib "$tmp/test.k"
    done
done
```
