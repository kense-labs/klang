# 逐项与分组对照

在仓库根目录执行。保留实际候选写入、读取和两个累加器，替换规模参数和最后的结果打印。另用同一个种子独立生成每一项，核对全部内容、引用所读字段、最终随机状态、长度与累加结果。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp/"
{
    sed -e '/^let N =/d' -e 's/^fn main() {/fn verify_count(N: i64) {/' \
        -e '/    print(items.len);/,$d' bench/klang/push_block.k
    cat <<'K'
    assert(items.len == N && marks.len == (N + 63) / 64 && start == N);
    var seed: u64 = 12345;
    var sum = 0;
    var marked = 0;
    for i in N {
        seed = xs_next(seed);
        let key = xs_mod(seed, 1000000);
        let value = i % 97;
        let word = (key as u32) | ((value as u32) << 20);
        assert(items[i].bits == word);
        sum += key;
        if i % 64 == 0 {
            assert(marks[i / 64].bits == word);
            marked += value;
        }
    }
    assert(seed == r && total == sum && mt == marked);
}
fn main() {
    for n in 6210 { verify_count(n); }
    verify_count(1000000);
    verify_count(16000000);
    verify_count(64000000);
    print("ok");
}
K
} >"$tmp/test.k"
k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto \
    -D K_STACK_RESERVE=2147483648ull -o "$tmp/check" "$tmp/test.k"
"$tmp/check"
```
