# 预存分隔符与最短词长

[纯 K 候选](../../bench/klang/words_step.k)保留[双整数键](../words-pair/README.md)。生成词表时把空格存入每个词尾，拼接时每个词只需一次追加。词长 3 到 14，加上空格仍在 20 字节容量内。扫描从每个词的第四个字节开始，三字母词在此处就是分隔符。仅适用于生成器保证的非空、无内部空格、单个空格结尾的词。原有实现保持不变。

## 同场计时

使用[复测工具](../../bench/diagnostics/run-medium.md)的阻塞模式，400 万词。保留上一轮九个程序，新增 K 候选和同样预存空格、从第四个字节扫描的 Rust Fat 与 Thin LTO。每个程序预热三次，正式轮换 36 轮。每轮重建哈希表并核对完整输出。重新构建需提供[输入清单](inputs.csv)对应的两份外部 Rust 对照源码，CSV 重放不依赖它们。

表中是毫秒中位数。Rust/K 的 95% 区间按轮次配对重采样，固定本次 K 候选，每次重选最快 Rust。Windows 在 SSH 4090 实机运行。macOS 与 Linux 在同一主机先后运行，期间存在其他编译负载，绝对耗时不宜跨轮直接比较。

|环境|原 K|双整数 K|新 K|最快 Rust|Rust/K|95% 区间|
|---|---:|---:|---:|---:|---:|---:|
|macOS ARM64|181.101|124.227|118.723|190.609 Thin|1.605|1.491–1.665|
|Linux ARM64 GCC 15|204.594|136.848|121.771|116.128 Fat|0.954|0.868–1.045|
|Windows x86-64|333.586|252.541|252.784|290.334 Fat|1.149|1.112–1.158|
|Linux ARM64 GCC 15 复测|179.776|121.995|107.986|106.468 Thin|0.986|0.931–1.042|

各环境最快 Rust 均为新增对照。首轮比值跨度 68.35%，换用 Linux 复测为 62.84%。Linux 两轮区间均跨 1，保留待复测标记。Windows 上新候选略慢于双整数版。未达到跨平台验收标准，不替换默认实现。

## 差分检查

以下两组在 macOS 运行通过。小规模逐词核对字典计数，并强制每个键都从最后一个槽开始探测以覆盖碰撞和绕回。检查器能重放原九程序名单，并拒绝将其作为十二程序结果。本次为差分测试，尚未对任意输入完成形式化验证。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for mode in normal collide; do
    patch=''
    if [ "$mode" = collide ]; then patch='s/var idx = hash_mix.*;/var idx = mask;/'; fi
    for n in 0 1 15 127 4096 32768; do
        sed -e 's/import rng;/import rng; import dictionary;/' -e "$patch" -e "s/let N = 4000000;/let N = $n;/" \
          -e 's/var lo = 0;/check_text(text[..], words[..]); var lo = 0; var reference = dictionary<u8[:], i32> {};/' \
          -e 's/let n = key.len;/let n = key.len; reference.update(key, 0) { it += 1; }/' \
          -e 's/distinct++;/distinct++; assert(reference.count == distinct);/' \
          -e 's/slots\[idx\].count++;/slots[idx].count++; assert(reference.count == distinct); assert((reference.get(key) ?? 0) == slots[idx].count);/' \
          -e 's/print(words.len);/assert(lo == text.len); assert(words.len == N); print(words.len);/' \
          bench/klang/words_step.k >"$tmp/test.k"
        cat verification/words-step/reference.k >>"$tmp/test.k"
        k --jit --stdlib stdlib "$tmp/test.k"
    done
done
```

实际基准规模使用正常哈希。另用单独生成的词表逐字节核对文本和每个词的结束位置。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for n in 500000 4000000 16000000; do
    sed -e "s/let N = 4000000;/let N = $n;/" \
        -e 's/var lo = 0;/check_text(text[..], words[..]); var lo = 0;/' \
        bench/klang/words_step.k >"$tmp/test.k"
    cat verification/words-step/reference.k >>"$tmp/test.k"
    k build --offline --standalone --stdlib stdlib -O3 -o "$tmp/check" "$tmp/test.k"
    "$tmp/check"
done
```
