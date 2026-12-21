# 逐词差分

从仓库根目录运行。第二组让每个键都从最后一个槽开始探测，强制产生碰撞与绕回。每次访问用独立字典按原始字节统计，比较新增或命中的计数以及不同键的数量。仅覆盖生成器输入，未对任意字节串作形式化证明。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for mode in normal collide; do
    patch=''
    if [ "$mode" = collide ]; then patch='s/var idx = hash_mix.*;/var idx = mask;/'; fi
    for n in 0 1 15 127 4096 32768; do
        sed -e 's/import rng;/import rng; import dictionary;/' -e "$patch" -e "s/let N = 4000000;/let N = $n;/" \
          -e 's/var lo = 0;/var lo = 0; var reference = dictionary<u8[:], i32> {};/' \
          -e 's/let n = key.len;/let n = key.len; reference.update(key, 0) { it += 1; }/' \
          -e 's/distinct++;/distinct++; assert(reference.count == distinct);/' \
          -e 's/slots\[idx\].count++;/slots[idx].count++; assert(reference.count == distinct); assert((reference.get(key) ?? 0) == slots[idx].count);/' \
          -e 's/print(words.len);/assert(lo == text.len); assert(words.len == N); print(words.len);/' \
          bench/klang/words_pair.k >"$tmp/test.k"
        k --jit --stdlib stdlib "$tmp/test.k"
    done
done
```
