# 16 字节打包槽位与进位计数候选

[纯 K 候选](carry.k)在 [masked.k](../masked/masked.k) 的位图分词与双掩码键构造基础上，将哈希表槽位从 24 字节压缩为 16 字节（`struct Slot { a: u64, b: u64 }`）。`a` 存前 8 字节，低 48 位存第 8–13 字节，第 48–51 位存词长 `n`（3–14），高 12 位存内联计数（0–4095）。每当某槽位内联计数从 4095 递增时，将槽下标追加到 `carries: u32[>..]` 并把高 12 位清零；因为 `n >= 3`，清零后 `b` 仍非零，不会与空槽 `0` 混淆。仅适用于词长 3–14 且总词数不超过 1600 万的基准生成器，不能作为通用分词或计数接口。

## 400 万词三平台复测

使用[计时程序](../../particles-screen/compare.k)预热 9 轮、轮换 45 轮，共 9 个程序、每平台 405 条、合计 1215 条正式计时。三个平台均核对了全部 9 个源文件的 [SHA-256 摘要](inputs.sha256)。`carry` 使用与原矩阵相同的 `-O3 --cpu=native --lto -D K_STACK_RESERVE=2147483648ull` 参数构建，其余 8 个对照二进制复用同批构建。每次核对返回码和完整非空输出。macOS 与 Linux 在同一 ARM64 主机依次测试（测试期间主机负载较高）；Windows x64 通过 SSH 直连 4090 测试，保留 1 条超过 1 秒的样本，并将控制台记录转为 LF。

下表为毫秒中位数。固定候选，每次按轮配对重采样 2000 次并重选六个 Rust 对照中最快者，得到 95% 区间。

|平台|baseline|masked|carry|最快 Rust|Rust/carry|95% 区间|
|---|---:|---:|---:|---|---:|---|
|macOS|188.429|172.606|169.441|bits64 Thin 291.123|1.718|1.593–1.770|
|Linux|158.277|136.552|126.884|bits32 Fat 144.556|1.139|1.034–1.154|
|Windows 4090|222.221|182.756|182.647|bits32 Fat 219.745|1.203|1.164–1.236|

三个平台上 `carry` 的中位数均低于 `masked` 与 `baseline`（Linux 较 `masked` 降低 7.08%），且三平台 95% 置信区间下界均大于 1。三平台 `Rust/carry` 比值跨度为 50.81%（1.718 / 1.139 - 1），仍超过 10% 一致性要求，因此仅归档独立筛选结果，暂不替换完整矩阵名单。

## 形式化验证与重放

`carry.smt2` 在 `QF_BV` 64 位位向量模型下，对所有词长 3–14、任意 14 字节内容、任意 12 位内联计数 0–4095 及进位次数 0–3906（覆盖最高 1600 万词）检查：键编码无损且与计数位互不干扰、已占用槽在插入和 4095→0 进位清零后永不为 0、键匹配与原始 `(n, a, hi)` 完全等价、递增与进位步保持总计数加 1 且加权和分解无误。规则在上一轮会话中断前尚未获人工冻结确认，此处按探索性候选规则记录。

```sh
d=verification/words-step/carry
z3 "$d/carry.smt2"
for os in macos linux windows; do
    k --jit --stdlib stdlib "$d/check.k" -- "$os" "$d/$os.csv"
done
```

- `z3 "$d/carry.smt2"` 输出 `unsat`、`sat`、`sat`、`sat`（后三项分别覆盖 14 字节词 4095→0 进位后非零、同前缀不同词长 3 vs 4 区分、第 14 字节差异区分）。
- 负向变异：将 `key-mask` 改为 48 位（`#x0000ffffffffffff`）、将进位阈值由 4095 改为 4094 或 4096、放宽最小词长至 0、将权重解码长度掩码由 15 改为 7，五种变异在首条检查中均返回 `sat`（全部捕获）。
- `check.k` 的 JIT 与原生编译输出在三平台逐字节一致；删行、改错槽位、零耗时和替换程序名均被拒绝。

## 逐次更新差分测试

对 `normal`、`collide`、`one`（单高频词跨 4095/4096/4097/8192/8193/65536）、`two`（双词同槽碰撞跨多次进位）、`prefix`（同前缀不同词长 3/4 强制碰撞）、`suffix`（14 字节仅末字节不同强制碰撞）共 34 组用例，每次插入或命中后通过 [audit.k](audit.k) 与字节切片字典逐词核对唯一词数、进位记录、单槽总次数和累计加权和，macOS JIT 全部通过（400 万词输出 4000000、287555、472050912）。

```sh
set -eu
d=verification/words-step/carry
tmp=$(mktemp -d)
cp bench/klang/rng.k "$tmp"
for mode in normal collide one two prefix suffix; do
    hash=''
    gen=''
    sizes="0 1 15 127 4096 32768 4000000"
    if [ "$mode" != normal ]; then
        hash='s/var idx = hash_mix.*;/var idx = mask;/'
        sizes="0 1 15 127 4096 32768"
    fi
    if [ "$mode" = one ]; then
        gen='s/let k = (a \* a) \/ vocab;/let k = a % 1;/'
        sizes="4095 4096 4097 8192 8193 65536"
    elif [ "$mode" != normal ] && [ "$mode" != collide ]; then
        gen='s/let k = (a \* a) \/ vocab;/let k = (a % 1) + i % 2;/'
        sizes="8191 8192 8193 16384 16385"
    fi
    if [ "$mode" = prefix ]; then
        gen="$gen;s/let n = 3 + xs_mod(r, 12);/let n = 3 + i % 2;/;s/xs_mod(r, 26)/0/"
    elif [ "$mode" = suffix ]; then
        gen="$gen;s/let n = 3 + xs_mod(r, 12);/let n = 14;/;s/xs_mod(r, 26)/(if j == 13 { i % 2 } else { 0 })/"
    fi
    for n in $sizes; do
        sed -e 's/import rng;/import rng; import dictionary;/' -e "$hash" -e "$gen" \
          -e "s/let N = 4000000;/let N = $n;/" \
          -e 's/for padding_index/check_text(text[..], words[..]); for padding_index/' \
          -e 's/var lo = 0;/var lo = 0; var reference = dictionary<u8[:], i32> {}; var weight = 0; var checked = 0; var upper: i64[>..] = []; push_n(upper, 0, nslots);/' \
          -e "/^            idx = (idx + 1)/ { n; r $d/audit.k
          }" \
          -e 's/print(words.len);/assert(lo + 16 == text.len); assert(words.len == N); assert(weight == total); print(words.len);/' \
          "$d/carry.k" >"$tmp/test.k"
        sed "$gen" verification/words-step/reference.k >>"$tmp/test.k"
        k --jit --stdlib stdlib "$tmp/test.k"
    done
done
```
