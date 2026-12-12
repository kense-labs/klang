# 逐轮差分

在仓库根目录执行。保留候选构建与遍历函数，另从原版摘取遍历函数并重命名，在同一个根节点上比较每一轮。所有深度共用一个只增长的池，最高深度 24 时已累计 67108837 个节点，约 768 MiB。每一棵树单独核对新增节点数。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp/"
{
    sed '/^fn main()/,$d' bench/klang/tree_leaf.k
    sed -n '/^recursive fn sum_tree/,/^}/p' bench/klang/tree.k | sed 's/sum_tree/reference/g'
    cat <<'K'
fn main() {
    for depth in 25 {
        let before = pool.len;
        let root: TNode& = build(depth, 12345);
        let count = (1 << (depth + 1)) - 1;
        assert(pool.len - before == count);
        var total = 0;
        for p in PASSES {
            let got = sum_tree(root, p, depth);
            assert(got == reference(root, p));
            assert(got >= 0 && got <= count * 1023);
            total += got;
        }
        print(depth, ",", count, ",", total);
    }
}
K
} >"$tmp/test.k"
k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto \
    -D K_STACK_RESERVE=2147483648ull -o "$tmp/check" "$tmp/test.k"
"$tmp/check"
```
