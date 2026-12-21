# 检查每个节点的地址与链接

在仓库根目录拼接两个实际构建器。结构体里的引用字段按地址比较，所以两个值相同的叶子交换位置也会被检测到。每棵树从根向下递归，对照当前池中后序遍历的预期下标，叶子要求两个链接都为空。每次短期池销毁后再次检查长期树。

```sh
set -eu
tmp=$(mktemp -d)
{
    sed '/^fn main()/,$d' bench/klang/bintrees_bottom.k
    sed -n '/^recursive fn make/,/^}/p' bench/klang/bintrees.k | sed 's/make(/original(/g'
    cat <<'K'
struct Link { target: TNode& }

recursive fn inspect_node(nodes: TNode[:], node: TNode&, depth: i64, index: i64) {
    let expected: TNode& = nodes[index];
    assert(Link { target: node } == Link { target: expected });
    let l = node.l;
    let r = node.r;
    if depth == 0 {
        assert(l == null && r == null);
        return;
    }
    guard l else { assert(false); return; }
    guard r else { assert(false); return; }
    inspect_node(nodes, l, depth - 1, index - (1 << depth));
    inspect_node(nodes, r, depth - 1, index - 1);
}

fn verify(depth: i64) {
    var a: TNode[>..] = [];
    var b: TNode[>..] = [];
    let left: TNode& = original(a, depth);
    let right: TNode& = make(b, depth);
    let count = (1 << (depth + 1)) - 1;
    assert(a.len == count && b.len == count);
    inspect_node(a[..], left, depth, count - 1);
    inspect_node(b[..], right, depth, count - 1);
    assert(check(left) == count && check(right) == count);
    print(depth, ",", count);
}

fn main() {
    var long: TNode[>..] = [];
    let root: TNode& = make(long, 17);
    for d in 21 {
        verify(d);
        inspect_node(long[..], root, 17, 262142);
        assert(check(root) == 262143);
    }
}
K
} >"$tmp/test.k"
k build --offline --standalone --stdlib stdlib -O3 --cpu=native --lto \
    -D K_STACK_RESERVE=2147483648ull -o "$tmp/check" "$tmp/test.k"
"$tmp/check"
```
