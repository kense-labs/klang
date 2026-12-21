# 逐边差分

从仓库根目录运行。每次消费顶点时记录层号与目标，搜索结束时输出有效队列和总和。对照逐项追加版本，另为整行追加版生成同样的日志。

```sh
set -eu
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for n in 1 63 64 65 127 128 129 4096 16384; do
    for version in mixed bulk; do
        sed -e "s/let V = 1000000;/let V = $n;/" \
            -e '/for w in .* {$/ a\
                    print(depth, ",", w);
' -e '/return total;/i\
    for j in tail { print(j, "=", q[j]); }\
    print(total);
' "bench/klang/graph_$version.k" > "$tmp/check.k"
        k --jit --stdlib stdlib "$tmp/check.k" > "$tmp/$version"
    done
    cmp "$tmp/mixed" "$tmp/bulk"
    echo "$n ok"
done
```
